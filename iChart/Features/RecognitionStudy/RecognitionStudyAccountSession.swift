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
}

/// A separate study sign-in. Passwords, JWTs and refresh tokens remain in memory;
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

    private func validate(_ response: RecognitionStudyCaptureHTTPResponse, url: URL) throws {
        guard response.url == url,
              response.body.count <= Self.responseLimit,
              response.contentType?.split(separator: ";").first?
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                == "application/json" else {
            throw RecognitionStudyAccountSessionError.invalidResponse
        }
        guard response.statusCode == 200 else {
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
    private struct VerifiedUser { let id: UUID; let email: String? }
}
