import CryptoKit
import Foundation
import XCTest
@testable import RecognitionStudy

@MainActor
final class RecognitionStudyAccountSessionTests: XCTestCase {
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
    private var paused: CheckedContinuation<Void, Never>?
    private var pauseObserver: CheckedContinuation<Void, Never>?
    init(replies: [Reply], pauseFirst: Bool = false) {
        self.replies = replies
        self.pauseFirst = pauseFirst
    }
    func requests() -> [Captured] { captured }
    func waitUntilPaused() async {
        if paused != nil { return }
        await withCheckedContinuation { pauseObserver = $0 }
    }
    func resume() { paused?.resume(); paused = nil }
    func send(_ request: URLRequest, maximumResponseByteCount: Int) async throws -> RecognitionStudyCaptureHTTPResponse {
        captured.append(.init(request: request, limit: maximumResponseByteCount))
        if pauseFirst && captured.count == 1 {
            await withCheckedContinuation {
                paused = $0
                pauseObserver?.resume()
                pauseObserver = nil
            }
        }
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        let reply = replies.removeFirst()
        return .init(
            url: reply.foreignURL ? URL(string: "https://other.invalid") : request.url,
            statusCode: reply.status, contentType: "application/json",
            cacheControl: "no-store", body: reply.body
        )
    }
}
