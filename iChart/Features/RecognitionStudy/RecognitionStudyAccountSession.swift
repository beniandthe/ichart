import Combine
import Foundation

enum RecognitionStudyAccountSessionError: Error, Equatable {
    case invalidInput
    case operationInProgress
    case signInRequired
    case sessionChanged
    case authenticationFailed
    case invalidResponse
    case accountMismatch
    case signOutRequired
    case accountDeletionFailed
}

/// Separate study account access. Passwords, JWTs and refresh tokens remain in memory;
/// it does not use the shipping app's credentials or write to disk/UserDefaults.
@MainActor
final class RecognitionStudyAccountSession: ObservableObject {
    @Published private(set) var userID: UUID?
    @Published private(set) var userEmail: String?
    var isSignedIn: Bool { userID != nil && session != nil }

    private let configuration: RecognitionStudyCollectionConfiguration
    private let transport: any RecognitionStudyCaptureHTTPTransport
    private let now: @Sendable () -> Date
    private var session: Session?
    private var generation: UInt64 = 0
    private var operationInProgress = false
    private static let responseLimit = 64 * 1024

    init(
        configuration: RecognitionStudyCollectionConfiguration,
        transport: any RecognitionStudyCaptureHTTPTransport =
            RecognitionStudyBoundedURLSessionTransport(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.transport = transport
        self.now = now
    }

    func signIn(email: String, password: String) async throws {
        guard !operationInProgress else {
            throw RecognitionStudyAccountSessionError.operationInProgress
        }
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, email.utf8.count <= 320,
              email.contains("@"), !email.contains(where: \.isNewline),
              !password.isEmpty, password.utf8.count <= 1024 else {
            throw RecognitionStudyAccountSessionError.invalidInput
        }
        operationInProgress = true
        generation &+= 1
        let operationGeneration = generation
        clearSession()
        defer { operationInProgress = false }
        do {
            let next = try await requestToken(
                grantType: "password",
                body: ["email": email, "password": password]
            )
            let user = try await verifiedUser(accessToken: next.accessToken)
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            guard user.id == next.userID else {
                throw RecognitionStudyAccountSessionError.accountMismatch
            }
            session = next
            userID = user.id
            userEmail = user.email
        } catch {
            // Never expose server response text, URLs, credentials or decoder
            // contexts through a UI error description.
            if operationGeneration == generation { clearSession() }
            throw sanitized(error)
        }
    }

    /// Requests an account using the public Auth endpoint. Even when the server
    /// returns a session, this deliberately leaves the study signed out: the
    /// participant confirms their email when required, then explicitly signs in.
    /// A successful response is not proof of a new account or study consent.
    func createAccount(email: String, password: String) async throws {
        guard !operationInProgress else {
            throw RecognitionStudyAccountSessionError.operationInProgress
        }
        guard !isSignedIn else {
            throw RecognitionStudyAccountSessionError.signOutRequired
        }
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, email.utf8.count <= 320,
              email.contains("@"), !email.contains(where: \.isNewline),
              !password.isEmpty, password.utf8.count <= 1024 else {
            throw RecognitionStudyAccountSessionError.invalidInput
        }
        operationInProgress = true
        generation &+= 1
        let operationGeneration = generation
        defer { operationInProgress = false }
        do {
            let url = try endpoint("signup")
            var signup = request(url: url, method: "POST")
            signup.httpBody = try JSONEncoder().encode(["email": email, "password": password])
            let response = try await transport.send(
                signup, maximumResponseByteCount: Self.responseLimit
            )
            try validate(response, url: url)
            _ = try JSONDecoder().decode(SignUpResponse.self, from: response.body)
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            // Supabase may return an obfuscated user for an existing account.
            // Never report whether the address exists or adopt returned tokens.
        } catch {
            throw sanitized(error)
        }
    }

    /// Deletes the entire iChart account, not just study participation. The UI
    /// separately requires verified withdrawal or never-enrolled status and an empty queue.
    /// Reauthenticate and bind both authoritative user responses to the exact
    /// account shown in the destructive confirmation before sending the request.
    func deleteAccount(expectedUserID: UUID, password: String, confirmation: String) async throws {
        guard !operationInProgress else {
            throw RecognitionStudyAccountSessionError.operationInProgress
        }
        guard let userID, let userEmail, isSignedIn else {
            throw RecognitionStudyAccountSessionError.signInRequired
        }
        guard userID == expectedUserID else {
            throw RecognitionStudyAccountSessionError.accountMismatch
        }
        guard confirmation == "DELETE_MY_ICHART_ACCOUNT",
              !password.isEmpty, password.utf8.count <= 1024 else {
            throw RecognitionStudyAccountSessionError.invalidInput
        }
        operationInProgress = true
        let operationGeneration = generation
        defer { operationInProgress = false }
        do {
            let reauthenticated = try await requestToken(
                grantType: "password", body: ["email": userEmail, "password": password]
            )
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            let verified = try await verifiedUser(accessToken: reauthenticated.accessToken)
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            guard reauthenticated.userID == expectedUserID, verified.id == expectedUserID else {
                throw RecognitionStudyAccountSessionError.accountMismatch
            }
            let url = configuration.baseURL.appendingPathComponent("functions/v1/account-deletion")
            var deletion = request(url: url, method: "POST", token: reauthenticated.accessToken)
            deletion.httpBody = try JSONEncoder().encode(["confirmation": confirmation])
            let response = try await transport.send(
                deletion, maximumResponseByteCount: Self.responseLimit
            )
            try validate(response, url: url, expectedStatus: 202)
            let acknowledgement = try JSONDecoder().decode(AccountDeletionResponse.self, from: response.body)
            guard acknowledgement.accepted, acknowledgement.account_deleted else {
                throw RecognitionStudyAccountSessionError.accountDeletionFailed
            }
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            generation &+= 1
            clearSession()
        } catch {
            throw sanitized(error)
        }
    }

    /// Invalidates this in-memory sign-in immediately. Revoke this session on the
    /// server when reachable; no unrelated app/device sessions are signed out.
    func signOut() async {
        generation &+= 1
        let token = session?.accessToken
        clearSession()
        guard let token else { return }
        do {
            let url = try endpoint("logout", query: [
                URLQueryItem(name: "scope", value: "local")
            ])
            let request = request(url: url, method: "POST", token: token)
            _ = try await transport.send(
                request, maximumResponseByteCount: Self.responseLimit
            )
        } catch {
            // Local credentials are already gone. A network failure must not
            // reinstate a signed-out account or expose sensitive diagnostics.
        }
    }

    func accessToken() async throws -> String {
        guard !operationInProgress else {
            throw RecognitionStudyAccountSessionError.operationInProgress
        }
        guard let current = session, let userID else {
            throw RecognitionStudyAccountSessionError.signInRequired
        }
        if current.expiresAt.timeIntervalSince(now()) > 60 {
            return current.accessToken
        }
        operationInProgress = true
        let operationGeneration = generation
        defer { operationInProgress = false }
        do {
            let next = try await requestToken(
                grantType: "refresh_token",
                body: ["refresh_token": current.refreshToken]
            )
            let user = try await verifiedUser(accessToken: next.accessToken)
            guard operationGeneration == generation else {
                throw RecognitionStudyAccountSessionError.sessionChanged
            }
            guard next.userID == userID, user.id == userID else {
                throw RecognitionStudyAccountSessionError.accountMismatch
            }
            session = next
            userEmail = user.email
            return next.accessToken
        } catch {
            if operationGeneration == generation { clearSession() }
            throw sanitized(error)
        }
    }

    private func requestToken(
        grantType: String, body: [String: String]
    ) async throws -> Session {
        let url = try endpoint("token", query: [
            URLQueryItem(name: "grant_type", value: grantType)
        ])
        var request = request(url: url, method: "POST")
        request.httpBody = try JSONEncoder().encode(body)
        let response = try await transport.send(
            request, maximumResponseByteCount: Self.responseLimit
        )
        try validate(response, url: url)
        let wire = try JSONDecoder().decode(TokenResponse.self, from: response.body)
        guard wire.token_type.lowercased() == "bearer",
              wire.expires_in.isFinite, wire.expires_in > 0,
              wire.expires_in <= 31 * 24 * 60 * 60,
              let id = UUID(uuidString: wire.user.id) else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        try RecognitionStudyCaptureHTTPConfiguration.validateAccessToken(wire.access_token)
        try RecognitionStudyCaptureHTTPConfiguration.validateAccessToken(wire.refresh_token)
        return Session(
            accessToken: wire.access_token,
            refreshToken: wire.refresh_token,
            expiresAt: now().addingTimeInterval(wire.expires_in),
            userID: id
        )
    }

    private func verifiedUser(accessToken: String) async throws -> VerifiedUser {
        let url = try endpoint("user")
        let response = try await transport.send(
            request(url: url, method: "GET", token: accessToken),
            maximumResponseByteCount: Self.responseLimit
        )
        try validate(response, url: url)
        let wire = try JSONDecoder().decode(UserResponse.self, from: response.body)
        guard let id = UUID(uuidString: wire.id) else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        return VerifiedUser(id: id, email: wire.email)
    }

    private func endpoint(_ name: String, query: [URLQueryItem] = []) throws -> URL {
        let url = configuration.baseURL
            .appendingPathComponent("auth/v1")
            .appendingPathComponent(name)
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        components.queryItems = query.isEmpty ? nil : query
        guard let endpoint = components.url else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        return endpoint
    }

    private func request(url: URL, method: String, token: String? = nil) -> URLRequest {
        var request = URLRequest(
            url: url, cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: configuration.httpConfiguration.timeoutInterval
        )
        request.httpMethod = method
        request.setValue(configuration.httpConfiguration.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.httpShouldHandleCookies = false
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private func validate(
        _ response: RecognitionStudyCaptureHTTPResponse, url: URL, expectedStatus: Int = 200
    ) throws {
        guard response.url == url,
              response.body.count <= Self.responseLimit,
              response.contentType?.split(separator: ";").first?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                == "application/json" else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        guard response.statusCode == expectedStatus else {
            throw RecognitionStudyAccountSessionError.authenticationFailed
        }
    }

    private func clearSession() {
        session = nil
        userID = nil
        userEmail = nil
    }

    private func sanitized(_ error: Error) -> RecognitionStudyAccountSessionError {
        (error as? RecognitionStudyAccountSessionError) ?? .authenticationFailed
    }

    private struct Session {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Date
        let userID: UUID
    }
    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String
        let token_type: String
        let expires_in: TimeInterval
        let user: UserResponse
    }
    private struct UserResponse: Decodable { let id: String; let email: String? }
    private struct AccountDeletionResponse: Decodable { let accepted: Bool; let account_deleted: Bool }
    private struct SignUpResponse: Decodable {
        private enum CodingKeys: String, CodingKey { case id, user }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let id: String
            if let user = try container.decodeIfPresent(UserResponse.self, forKey: .user) {
                id = user.id
            } else {
                id = try container.decode(String.self, forKey: .id)
            }
            guard UUID(uuidString: id) != nil else {
                throw RecognitionStudyAccountSessionError.invalidResponse
            }
        }
    }
    private struct VerifiedUser { let id: UUID; let email: String? }
}
