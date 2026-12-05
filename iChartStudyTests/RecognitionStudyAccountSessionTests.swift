import CryptoKit
import Foundation
import XCTest
@testable import RecognitionStudy

@MainActor
final class RecognitionStudyAccountSessionTests: XCTestCase {
    func testCreateAccountRequestsConfirmationWithoutSigningInOrEnrolling() async throws {
        let stub = AccountHTTPStub(replies: [userReply()])
        let auth = try makeAuth(stub)
        try await auth.createAccount(email: " writer@example.invalid ", password: "private-password")
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNil(auth.userID)
        XCTAssertNil(auth.userEmail)
        do {
            _ = try await auth.accessToken()
            XCTFail("Account creation must not establish a study session")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .signInRequired)
        }
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].request.url?.path, "/auth/v1/signup")
        XCTAssertNil(requests[0].request.url?.query)
        XCTAssertEqual(requests[0].request.httpMethod, "POST")
        XCTAssertEqual(requests[0].request.value(forHTTPHeaderField: "apikey"), "sb_publishable_test")
        XCTAssertNil(requests[0].request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertFalse(requests[0].request.httpShouldHandleCookies)
        XCTAssertEqual(requests[0].limit, 64 * 1024)
        let body = try XCTUnwrap(requests[0].request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(object, ["email": "writer@example.invalid", "password": "private-password"])
    }

    func testCreateAccountIgnoresReturnedSessionAndObfuscatedIdentity() async throws {
        for reply in [
            tokenReply(),
            userReply(id: Self.otherAccount),
            AccountHTTPStub.Reply(body: Data(#"{"user":{"id":"10000000-0000-4000-8000-000000000001"},"session":null}"#.utf8))
        ] {
            let stub = AccountHTTPStub(replies: [reply])
            let auth = try makeAuth(stub)
            try await auth.createAccount(email: "writer@example.invalid", password: "private-password")
            XCTAssertFalse(auth.isSignedIn)
            XCTAssertNil(auth.userID)
            XCTAssertNil(auth.userEmail)
            let requests = await stub.requests()
            XCTAssertEqual(requests.count, 1)
        }
    }

    func testCreateAccountStillRequiresExplicitAuthoritativelyVerifiedSignIn() async throws {
        let stub = AccountHTTPStub(replies: [userReply(), tokenReply(), userReply()])
        let auth = try makeAuth(stub)
        try await auth.createAccount(email: "writer@example.invalid", password: "private-password")
        XCTAssertFalse(auth.isSignedIn)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        XCTAssertTrue(auth.isSignedIn)
        XCTAssertEqual(auth.userID?.uuidString.lowercased(), Self.account)
        let requests = await stub.requests()
        XCTAssertEqual(requests.map { $0.request.url?.path }, ["/auth/v1/signup", "/auth/v1/token", "/auth/v1/user"])
    }

    func testCreateAccountCannotReplaceAnExistingSignedInWriter() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply()])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        do {
            try await auth.createAccount(email: "other@example.invalid", password: "another-private-password")
            XCTFail("Must explicitly sign out before creating another account")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .signOutRequired)
        }
        XCTAssertEqual(auth.userID?.uuidString.lowercased(), Self.account)
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 2)
    }

    func testCreateAccountRejectsInvalidInputBeforeSendingCredentials() async throws {
        for (email, password) in [("", "password"), ("not-an-email", "password"),
                                  ("writer@example.invalid\nother", "password"),
                                  ("writer@example.invalid", ""),
                                  ("writer@example.invalid", String(repeating: "x", count: 1025))] {
            let stub = AccountHTTPStub(replies: [])
            let auth = try makeAuth(stub)
            do {
                try await auth.createAccount(email: email, password: password)
                XCTFail("Expected invalid input")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .invalidInput)
            }
            let requests = await stub.requests()
            XCTAssertTrue(requests.isEmpty)
        }
    }

    func testCreateAccountRefusesRedirectOversizeAndSanitizesServerErrors() async throws {
        let cases: [(AccountHTTPStub.Reply, RecognitionStudyAccountSessionError)] = [
            (.init(body: userReply().body, foreignURL: true), .invalidResponse),
            (.init(body: Data(repeating: 0, count: 64 * 1024 + 1)), .invalidResponse),
            (.init(body: Data(#"{"error":"sensitive-server-detail"}"#.utf8), status: 422), .authenticationFailed),
            (.init(body: Data(#"{"id":"not-a-uuid"}"#.utf8)), .invalidResponse),
            (.init(body: Data(#"{"unexpected":"sensitive-server-detail"}"#.utf8)), .authenticationFailed)
        ]
        for (reply, expected) in cases {
            let auth = try makeAuth(AccountHTTPStub(replies: [reply]))
            do {
                try await auth.createAccount(email: "writer@example.invalid", password: "private-password")
                XCTFail("Expected signup refusal")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, expected)
            }
            XCTAssertFalse(auth.isSignedIn)
        }
    }

    func testCreateAccountSerializesAuthOperations() async throws {
        let stub = AccountHTTPStub(replies: [userReply()], pauseFirst: true)
        let auth = try makeAuth(stub)
        let attempt = Task { try await auth.createAccount(email: "writer@example.invalid", password: "private-password") }
        await stub.waitUntilPaused()
        do {
            try await auth.signIn(email: "writer@example.invalid", password: "private-password")
            XCTFail("Expected operation in progress")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .operationInProgress)
        }
        await stub.resume()
        try await attempt.value
        XCTAssertFalse(auth.isSignedIn)
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 1)
    }

    func testLateCreateAccountResponseIsRejectedAfterExplicitSignOut() async throws {
        let stub = AccountHTTPStub(replies: [userReply()], pauseFirst: true)
        let auth = try makeAuth(stub)
        let attempt = Task { try await auth.createAccount(email: "writer@example.invalid", password: "private-password") }
        await stub.waitUntilPaused()
        await auth.signOut()
        await stub.resume()
        do {
            try await attempt.value
            XCTFail("Expected stale response rejection")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .sessionChanged)
        }
        XCTAssertFalse(auth.isSignedIn)
    }

    func testDeleteAccountReauthenticatesExactShownWriterBeforeAcknowledgedDeletion() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply(),
            tokenReply(access: "access-two", refresh: "refresh-two"), userReply(),
            .init(body: Data(#"{"accepted":true,"account_deleted":true}"#.utf8), status: 202)])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: Self.account)),
                                     password: "current-private-password", confirmation: "DELETE_MY_ICHART_ACCOUNT")
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNil(auth.userID)
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 5)
        XCTAssertEqual(requests[2].request.url?.query, "grant_type=password")
        let reauth = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[2].request.httpBody)) as? [String: String])
        XCTAssertEqual(reauth, ["email": "writer@example.invalid", "password": "current-private-password"])
        XCTAssertEqual(requests[3].request.value(forHTTPHeaderField: "Authorization"), "Bearer access-two")
        XCTAssertEqual(requests[4].request.url?.path, "/functions/v1/account-deletion")
        XCTAssertEqual(requests[4].request.value(forHTTPHeaderField: "Authorization"), "Bearer access-two")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[4].request.httpBody)) as? [String: String])
        XCTAssertEqual(body, ["confirmation": "DELETE_MY_ICHART_ACCOUNT"])
        XCTAssertTrue(requests.allSatisfy { $0.limit == 64 * 1024 && !$0.request.httpShouldHandleCookies })
    }

    func testDeleteAccountRefusesWrongTypedConfirmationOrExpectedWriterWithoutRequests() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply()])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        for (owner, password, confirmation, expected) in [
            (Self.account, "private-password", "delete", RecognitionStudyAccountSessionError.invalidInput),
            (Self.account, "", "DELETE_MY_ICHART_ACCOUNT", .invalidInput),
            (Self.otherAccount, "private-password", "DELETE_MY_ICHART_ACCOUNT", .accountMismatch)
        ] {
            do {
                try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: owner)),
                                             password: password, confirmation: confirmation)
                XCTFail("Expected deletion refusal")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, expected)
            }
        }
        XCTAssertTrue(auth.isSignedIn)
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 2)
    }

    func testDeleteAccountRefusesReauthenticationToAnotherWriterWithoutDeletion() async throws {
        for reauthReplies in [
            [tokenReply(id: Self.otherAccount), userReply(id: Self.otherAccount)],
            [tokenReply(), userReply(id: Self.otherAccount)]
        ] {
            let stub = AccountHTTPStub(replies: [tokenReply(), userReply()] + reauthReplies)
            let auth = try makeAuth(stub)
            try await auth.signIn(email: "writer@example.invalid", password: "private-password")
            do {
                try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: Self.account)),
                                             password: "current-private-password", confirmation: "DELETE_MY_ICHART_ACCOUNT")
                XCTFail("Expected account mismatch")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .accountMismatch)
            }
            XCTAssertEqual(auth.userID?.uuidString.lowercased(), Self.account)
            let requests = await stub.requests()
            XCTAssertFalse(requests.contains { $0.request.url?.path == "/functions/v1/account-deletion" })
        }
    }

    func testDeleteAccountRequiresExactAcknowledgementAndPreservesSessionOnRefusal() async throws {
        let acknowledgements: [(AccountHTTPStub.Reply, RecognitionStudyAccountSessionError)] = [
            (.init(body: Data(#"{"accepted":false,"account_deleted":false}"#.utf8), status: 202), .accountDeletionFailed),
            (.init(body: Data(#"{"accepted":true,"account_deleted":false}"#.utf8), status: 202), .accountDeletionFailed),
            (.init(body: Data(#"{"accepted":true,"account_deleted":true}"#.utf8), status: 200), .authenticationFailed),
            (.init(body: Data(#"{"accepted":true,"account_deleted":true}"#.utf8), status: 202, foreignURL: true), .invalidResponse),
            (.init(body: Data(repeating: 0, count: 64 * 1024 + 1), status: 202), .invalidResponse)
        ]
        for (acknowledgement, expected) in acknowledgements {
            let stub = AccountHTTPStub(replies: [tokenReply(), userReply(), tokenReply(), userReply(), acknowledgement])
            let auth = try makeAuth(stub)
            try await auth.signIn(email: "writer@example.invalid", password: "private-password")
            do {
                try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: Self.account)),
                                             password: "current-private-password", confirmation: "DELETE_MY_ICHART_ACCOUNT")
                XCTFail("Expected deletion refusal")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, expected)
            }
            XCTAssertTrue(auth.isSignedIn)
            XCTAssertEqual(auth.userID?.uuidString.lowercased(), Self.account)
        }
    }

    func testDeleteAccountPasswordFailureNeverSendsDestructiveRequest() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply(),
            .init(body: Data(#"{"error":"private-password-detail"}"#.utf8), status: 401)])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        do {
            try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: Self.account)),
                                         password: "wrong-private-password", confirmation: "DELETE_MY_ICHART_ACCOUNT")
            XCTFail("Expected reauthentication refusal")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .authenticationFailed)
        }
        XCTAssertTrue(auth.isSignedIn)
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 3)
    }

    func testLateDeletionReauthenticationCannotDeleteAfterSignOut() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply(), tokenReply(),
            .init(body: Data("{}".utf8))], pauseAtRequestNumber: 3)
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        let attempt = Task {
            try await auth.deleteAccount(expectedUserID: XCTUnwrap(UUID(uuidString: Self.account)),
                                         password: "current-private-password", confirmation: "DELETE_MY_ICHART_ACCOUNT")
        }
        await stub.waitUntilPaused()
        do {
            _ = try await auth.accessToken()
            XCTFail("Expected serialized authentication operation")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .operationInProgress)
        }
        await auth.signOut()
        await stub.resume()
        do {
            try await attempt.value
            XCTFail("Expected stale reauthentication refusal")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .sessionChanged)
        }
        XCTAssertFalse(auth.isSignedIn)
        let requests = await stub.requests()
        XCTAssertFalse(requests.contains { $0.request.url?.path == "/functions/v1/account-deletion" })
    }

    func testSignInVerifiesAuthoritativeAccountAndKeepsCredentialsInMemory() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply()])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: " writer@example.invalid ", password: "private-password")
        XCTAssertEqual(auth.userID?.uuidString.lowercased(), Self.account)
        XCTAssertEqual(auth.userEmail, "writer@example.invalid")
        XCTAssertTrue(auth.isSignedIn)
        let token = try await auth.accessToken()
        XCTAssertEqual(token, "access-one")
        let requests = await stub.requests()
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].request.url?.query, "grant_type=password")
        XCTAssertEqual(requests[0].request.value(forHTTPHeaderField: "apikey"), "sb_publishable_test")
        XCTAssertEqual(requests[0].request.value(forHTTPHeaderField: "Authorization"), nil)
        XCTAssertEqual(requests[1].request.value(forHTTPHeaderField: "Authorization"), "Bearer access-one")
        XCTAssertTrue(requests.allSatisfy { $0.limit == 64 * 1024 })
        XCTAssertTrue(requests.allSatisfy { !$0.request.httpShouldHandleCookies })
        let body = try XCTUnwrap(requests[0].request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])
        XCTAssertEqual(object, ["email": "writer@example.invalid", "password": "private-password"])
    }

    func testSignInRejectsTokenAndUserAccountMismatch() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply(id: Self.otherAccount)])
        let auth = try makeAuth(stub)
        do {
            try await auth.signIn(email: "writer@example.invalid", password: "private-password")
            XCTFail("Expected account mismatch")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .accountMismatch)
        }
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNil(auth.userID)
    }

    func testRefreshChecksSameAccountBeforeReplacingToken() async throws {
        let stub = AccountHTTPStub(replies: [
            tokenReply(expiresIn: 10), userReply(),
            tokenReply(access: "access-two", refresh: "refresh-two"), userReply()
        ])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        let token = try await auth.accessToken()
        XCTAssertEqual(token, "access-two")
        let requests = await stub.requests()
        XCTAssertEqual(requests[2].request.url?.query, "grant_type=refresh_token")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[2].request.httpBody)) as? [String: String])
        XCTAssertEqual(object, ["refresh_token": "refresh-one"])
    }

    func testRefreshAccountChangeClearsSession() async throws {
        let stub = AccountHTTPStub(replies: [
            tokenReply(expiresIn: 10), userReply(),
            tokenReply(id: Self.otherAccount), userReply(id: Self.otherAccount)
        ])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        do {
            _ = try await auth.accessToken()
            XCTFail("Expected refresh account mismatch")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .accountMismatch)
        }
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNil(auth.userID)
    }

    func testRedirectOrOversizedBodyCannotEstablishSession() async throws {
        for invalid in [
            AccountHTTPStub.Reply(body: tokenReply().body, foreignURL: true),
            AccountHTTPStub.Reply(body: Data(repeating: 0, count: 64 * 1024 + 1))
        ] {
            let auth = try makeAuth(AccountHTTPStub(replies: [invalid]))
            do {
                try await auth.signIn(email: "writer@example.invalid", password: "private-password")
                XCTFail("Expected invalid response")
            } catch {
                XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .invalidResponse)
            }
            XCTAssertFalse(auth.isSignedIn)
        }
    }

    func testSignOutClearsCredentialsEvenWhenServerLogoutFails() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply(), .init(body: Data(), status: 500)])
        let auth = try makeAuth(stub)
        try await auth.signIn(email: "writer@example.invalid", password: "private-password")
        await auth.signOut()
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNil(auth.userID)
        do {
            _ = try await auth.accessToken()
            XCTFail("Expected sign-in required")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .signInRequired)
        }
        let requests = await stub.requests()
        XCTAssertEqual(requests.last?.request.url?.query, "scope=local")
    }

    func testLateSignInResponseCannotRestoreSignedOutAccount() async throws {
        let stub = AccountHTTPStub(replies: [tokenReply(), userReply()], pauseFirst: true)
        let auth = try makeAuth(stub)
        let attempt = Task { try await auth.signIn(email: "writer@example.invalid", password: "private-password") }
        await stub.waitUntilPaused()
        await auth.signOut()
        await stub.resume()
        do {
            try await attempt.value
            XCTFail("Expected stale response rejection")
        } catch {
            XCTAssertEqual(error as? RecognitionStudyAccountSessionError, .sessionChanged)
        }
        XCTAssertFalse(auth.isSignedIn)
    }

    private static let account = "10000000-0000-4000-8000-000000000001"
    private static let otherAccount = "10000000-0000-4000-8000-000000000002"
    private func makeAuth(_ stub: AccountHTTPStub) throws -> RecognitionStudyAccountSession {
        let text = "Optional research contribution."
        let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        let configuration = try RecognitionStudyCollectionConfiguration(
            baseURL: XCTUnwrap(URL(string: "https://pausvvwoazbvmzyrebwl.supabase.co")),
            publishableKey: "sb_publishable_test",
            trustedPublicKeysByID: ["study-key-v1": Data(repeating: 1, count: 32)],
            consentText: text,
            presentationID: "personal-study-v1",
            presentationSHA256: hash
        )
        return RecognitionStudyAccountSession(configuration: configuration, transport: stub)
    }
    private func tokenReply(
        access: String = "access-one", refresh: String = "refresh-one",
        expiresIn: Int = 3600, id: String? = nil
    ) -> AccountHTTPStub.Reply {
        let id = id ?? Self.account
        return .init(body: Data(#"{"access_token":"\#(access)","refresh_token":"\#(refresh)","token_type":"bearer","expires_in":\#(expiresIn),"user":{"id":"\#(id)","email":"writer@example.invalid"}}"#.utf8))
    }
    private func userReply(id: String? = nil) -> AccountHTTPStub.Reply {
        let id = id ?? Self.account
        return .init(body: Data(#"{"id":"\#(id)","email":"writer@example.invalid"}"#.utf8))
    }
}

private actor AccountHTTPStub: RecognitionStudyCaptureHTTPTransport {
    struct Reply: Sendable {
        let body: Data
        var status: Int = 200
        var foreignURL = false
    }
    struct Captured: @unchecked Sendable { let request: URLRequest; let limit: Int }
    private var replies: [Reply]
    private var captured: [Captured] = []
    private let pauseFirst: Bool
    private let pauseAtRequestNumber: Int?
    private var paused: CheckedContinuation<Void, Never>?
    private var pauseObserver: CheckedContinuation<Void, Never>?
    init(replies: [Reply], pauseFirst: Bool = false, pauseAtRequestNumber: Int? = nil) {
        self.replies = replies
        self.pauseFirst = pauseFirst
        self.pauseAtRequestNumber = pauseAtRequestNumber
    }
    func requests() -> [Captured] { captured }
    func waitUntilPaused() async {
        if paused != nil { return }
        await withCheckedContinuation { pauseObserver = $0 }
    }
    func resume() { paused?.resume(); paused = nil }
    func send(_ request: URLRequest, maximumResponseByteCount: Int) async throws -> RecognitionStudyCaptureHTTPResponse {
        captured.append(.init(request: request, limit: maximumResponseByteCount))
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        let reply = replies.removeFirst()
        if (pauseFirst && captured.count == 1) || pauseAtRequestNumber == captured.count {
            await withCheckedContinuation {
                paused = $0
                pauseObserver?.resume()
                pauseObserver = nil
            }
        }
        return .init(
            url: reply.foreignURL ? URL(string: "https://other.invalid") : request.url,
            statusCode: reply.status, contentType: "application/json",
            cacheControl: "no-store", body: reply.body
        )
    }
}
