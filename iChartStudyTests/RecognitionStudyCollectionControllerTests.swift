import CryptoKit
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import RecognitionStudy

@MainActor
final class RecognitionStudyCollectionControllerTests: XCTestCase {
    func testAccountDeletionRequiresVerifiedNeverEnrolledStatusAndKnownEmptyQueue() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let server = CollectionFlowHTTPStub(replies: [
            .body(try consentResponse(policyDigest: hash(text), status: "not-accepted").canonicalData()), .offline
        ])
        let (controller, _, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertFalse(controller.canRequestAccountDeletion, "Initial nil consent is not verified never-enrolled status")
        await controller.refresh()
        XCTAssertTrue(controller.canRequestAccountDeletion)
        XCTAssertEqual(controller.pendingCount, 0)
        await controller.refresh()
        XCTAssertFalse(controller.pendingCountIsKnown)
        XCTAssertFalse(controller.canRequestAccountDeletion, "A stale policy cannot bypass an unknown queue/status read")
    }

    func testAccountDeletionCannotReuseAnotherWritersVerifiedStatus() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let configuration = try makeConfiguration(text: text)
        let first = "10000000-0000-4000-8000-000000000001"
        let second = "10000000-0000-4000-8000-000000000002"
        func token(_ id: String) -> Data {
            Data(#"{"access_token":"access-test","refresh_token":"refresh-test","token_type":"bearer","expires_in":3600,"user":{"id":"\#(id)"}}"#.utf8)
        }
        func user(_ id: String) -> Data { Data(#"{"id":"\#(id)","email":"writer@example.invalid"}"#.utf8) }
        let authServer = CollectionFlowHTTPStub(replies: [.body(token(first)), .body(user(first)),
                                                         .body(token(second)), .body(user(second))])
        let auth = RecognitionStudyAccountSession(configuration: configuration, transport: authServer)
        let status = try consentResponse(policyDigest: hash(text), status: "not-accepted").canonicalData()
        let server = CollectionFlowHTTPStub(replies: [.body(status), .body(status)])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("study-delete-account-scope-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = RecognitionStudyCollectionController(configuration: configuration, auth: auth, transport: server,
            rootDirectoryProvider: { directory.appendingPathComponent($0.uuidString, isDirectory: true) },
            diagnosticRootDirectoryProvider: { directory.appendingPathComponent("diagnostics", isDirectory: true) })
        try await auth.signIn(email: "first@example.invalid", password: "fixture-password")
        await controller.refresh()
        XCTAssertTrue(controller.canRequestAccountDeletion)
        try await auth.signIn(email: "second@example.invalid", password: "fixture-password")
        XCTAssertFalse(controller.canRequestAccountDeletion, "Another writer's verified status is not sufficient")
        await controller.refresh()
        XCTAssertTrue(controller.canRequestAccountDeletion)
    }

    func testRefreshQueueOpenFailureRecordsFixedPhaseAndNumericMetadataBeforeAnyHTTP() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let server = CollectionFlowHTTPStub(replies: [])
        let (_, auth, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diagnosticDirectory = directory.appendingPathComponent("isolated-diagnostic", isDirectory: true)
        let fixtureError = NSError(
            domain: NSCocoaErrorDomain, code: 512,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 93),
                       NSLocalizedDescriptionKey: "sensitive fixture text must not be persisted"]
        )
        let controller = RecognitionStudyCollectionController(
            configuration: try makeConfiguration(text: text), auth: auth, transport: server,
            rootDirectoryProvider: { _ in throw fixtureError },
            diagnosticRootDirectoryProvider: { diagnosticDirectory }
        )
        await controller.refresh()
        XCTAssertFalse(controller.pendingCountIsKnown)
        XCTAssertFalse(controller.hasActiveConsent)
        XCTAssertFalse(controller.canRequestAccountDeletion)
        XCTAssertTrue(controller.lastCaptureDiagnostic?.contains("queue-open") == true)
        XCTAssertNotNil(controller.errorMessage)
        let bytes = try Data(contentsOf: diagnosticDirectory.appendingPathComponent("collection-diagnostic.json"))
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(value["phase"] as? String, "queue-open")
        XCTAssertEqual(value["errorDomain"] as? String, NSCocoaErrorDomain)
        XCTAssertEqual(value["errorCode"] as? Int, 512)
        XCTAssertEqual(value["underlyingErrorDomain"] as? String, NSPOSIXErrorDomain)
        XCTAssertEqual(value["underlyingErrorCode"] as? Int, 93)
        XCTAssertEqual(value["pendingCountKnown"] as? Bool, false)
        let serialized = String(decoding: bytes, as: UTF8.self)
        for excluded in ["sensitive fixture", "fixture-password", "access-test", "writer@example", directory.path, auth.userID!.uuidString.lowercased()] {
            XCTAssertFalse(serialized.contains(excluded))
        }
        let paths = await server.paths()
        XCTAssertTrue(paths.isEmpty)
    }

    func testDiagnosticWriteFailureDoesNotMaskRefreshErrorOrTouchQueueLocation() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let server = CollectionFlowHTTPStub(replies: [])
        let (_, auth, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        let controller = RecognitionStudyCollectionController(
            configuration: try makeConfiguration(text: text), auth: auth, transport: server,
            rootDirectoryProvider: { _ in throw NSError(domain: "FixtureQueueOpen", code: 741) },
            diagnosticRootDirectoryProvider: { throw NSError(domain: "FixtureDiagnosticWrite", code: 742) }
        )
        await controller.refresh()
        XCTAssertFalse(controller.pendingCountIsKnown)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertTrue(controller.lastCaptureDiagnostic?.contains("queue-open · FixtureQueueOpen 741") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        let paths = await server.paths()
        XCTAssertTrue(paths.isEmpty)
    }

    func testStartPassFailureRecordsCurrentPhaseWithoutPrivateData() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let server = CollectionFlowHTTPStub(replies: [
            .body(try consentResponse(policyDigest: hash(text)).canonicalData()),
            .body(try consentResponse(policyDigest: hash(text)).canonicalData()), .offline
        ])
        let (controller, auth, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        await controller.startWritingPass()
        XCTAssertFalse(controller.canRequestAccountDeletion, "Active participation must be withdrawn first")
        XCTAssertNil(controller.verifiedGrant)
        XCTAssertEqual(controller.pendingCount, 0)
        XCTAssertTrue(controller.lastCaptureDiagnostic?.contains("pass-grant-request") == true)
        XCTAssertTrue(controller.errorMessage?.contains("Start writing pass") == true)
        let url = directory.appendingPathComponent("diagnostics/collection-diagnostic.json")
        let bytes = try Data(contentsOf: url)
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(value["phase"] as? String, "pass-grant-request")
        XCTAssertEqual(value["errorDomain"] as? String, NSURLErrorDomain)
        let serialized = String(decoding: bytes, as: UTF8.self)
        for excluded in ["fixture-password", "access-test", "writer@example", directory.path, auth.userID!.uuidString.lowercased()] {
            XCTAssertFalse(serialized.contains(excluded))
        }
    }

    func testActualSubmitPreservesWrongOrientationDrawingThenQueuesAndAcknowledgesItAfterRotation() async throws {
        let (controller, server, directory) = try await makeWritingController(uploadReplies: [.automaticReceipt])
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        await controller.startWritingPass()
        XCTAssertNotNil(controller.verifiedGrant)
        XCTAssertEqual(controller.currentTicket?.ordinal, 1)
        XCTAssertFalse(controller.canSubmit(orientation: .landscape))
        XCTAssertTrue(controller.canSubmit(orientation: .portrait))
        let drawing = syntheticDrawing()
        let originalArchive = drawing.dataRepresentation()
        let canvas = CGSize(width: 543.3333333333334, height: 300.1234567890123)
        let refused = await controller.submit(drawing: drawing, canvasSize: canvas, orientation: .landscape, confirmedAsPrompted: true)
        XCTAssertFalse(refused)
        XCTAssertEqual(controller.ticketIndex, 0)
        XCTAssertEqual(controller.submittedCount, 0)
        XCTAssertEqual(controller.receivedCount, 0)
        XCTAssertEqual(controller.pendingCount, 0)
        XCTAssertTrue(controller.errorMessage?.contains("Rotate your iPad to portrait") == true)
        XCTAssertEqual(drawing.dataRepresentation(), originalArchive)
        let beforeSend = await server.paths()
        XCTAssertFalse(beforeSend.contains("/functions/v1/recognition-study-capture-upload"))

        // Resubmit the identical PencilKit drawing with the required observed
        // orientation. The full packet/envelope/queue/HTTP/receipt path runs.
        let submitted = await controller.submit(drawing: drawing, canvasSize: canvas, orientation: .portrait, confirmedAsPrompted: true)
        XCTAssertTrue(submitted, controller.errorMessage ?? "Expected saved sample")
        XCTAssertEqual(controller.ticketIndex, 1)
        XCTAssertEqual(controller.submittedCount, 1)
        XCTAssertEqual(controller.receivedCount, 1)
        XCTAssertEqual(controller.pendingCount, 0)
        XCTAssertNil(controller.errorMessage)
        let paths = await server.paths()
        XCTAssertEqual(paths.filter { $0 == "/functions/v1/recognition-study-capture-upload" }.count, 1)
        let store = try await RecognitionStudyPendingCaptureUploadStore.open(rootDirectory: directory)
        let pending = try await store.pendingUploads()
        XCTAssertTrue(pending.isEmpty)
    }

    func testActualSubmitKeepsExactDurableCaptureOnOfflineFailureThenRetriesBoundReceipt() async throws {
        let (controller, server, directory) = try await makeWritingController(uploadReplies: [.offline])
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        await controller.startWritingPass()
        let submitted = await controller.submit(
            drawing: syntheticDrawing(), canvasSize: CGSize(width: 643.3333333333334, height: 300),
            orientation: .portrait, confirmedAsPrompted: true
        )
        XCTAssertTrue(submitted, controller.errorMessage ?? "Expected protected pending capture")
        XCTAssertEqual(controller.receivedCount, 0)
        XCTAssertEqual(controller.pendingCount, 1)
        XCTAssertEqual(controller.ticketIndex, 1)
        let store = try await RecognitionStudyPendingCaptureUploadStore.open(rootDirectory: directory)
        let pending = try await store.pendingUploads()
        let original = try XCTUnwrap(pending.first)
        let policyDigest = hash("Optional personal chord handwriting research.\n")
        await server.append([
            .body(try consentResponse(policyDigest: policyDigest).canonicalData()), .automaticReceipt
        ])
        await controller.retryPendingUploads()
        XCTAssertEqual(controller.receivedCount, 1)
        XCTAssertEqual(controller.pendingCount, 0)
        let sent = await server.uploadBodies()
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0], original.canonicalRequestBody)
        XCTAssertEqual(sent[1], original.canonicalRequestBody, "Retry must use the exact durable signed bytes")
    }

    func testRealControllerRefreshDoesNotEnrollWithoutExplicitAuthorization() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let digest = hash(text)
        let server = CollectionFlowHTTPStub(replies: [.body(try consentResponse(policyDigest: digest, status: "not-accepted").canonicalData())])
        let (controller, _, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        XCTAssertNotNil(controller.policy)
        XCTAssertFalse(controller.hasActiveConsent)
        XCTAssertNil(controller.verifiedGrant)
        await controller.acceptConsent(explicitAuthorization: false)
        XCTAssertFalse(controller.hasActiveConsent)
        let paths = await server.paths()
        XCTAssertEqual(paths, ["/functions/v1/recognition-study-consent"])
        XCTAssertNotNil(controller.errorMessage)
    }

    func testRealControllerRejectsChangedServerPolicyBeforeGrantOrCapture() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let wrong = try consentResponse(policyDigest: String(repeating: "c", count: 64)).canonicalData()
        let server = CollectionFlowHTTPStub(replies: [.body(wrong), .body(wrong)])
        let (controller, _, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        await controller.startWritingPass()
        XCTAssertNil(controller.policy)
        XCTAssertFalse(controller.hasActiveConsent)
        XCTAssertNil(controller.verifiedGrant)
        let paths = await server.paths()
        XCTAssertEqual(paths, Array(repeating: "/functions/v1/recognition-study-consent", count: 2))
    }

    func testOfflineWithdrawalPersistsBarrierAndRefreshResumesTheSameIntent() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let digest = hash(text)
        let server = CollectionFlowHTTPStub(replies: [
            .body(try consentResponse(policyDigest: digest).canonicalData()), .offline,
            .body(try consentResponse(policyDigest: digest, status: "withdrawn").canonicalData())
        ])
        let (controller, _, directory) = try await makeController(text: text, transport: server)
        defer { try? FileManager.default.removeItem(at: directory) }
        await controller.refresh()
        XCTAssertTrue(controller.hasActiveConsent)
        XCTAssertFalse(controller.canRequestAccountDeletion)
        await controller.withdraw()
        XCTAssertTrue(controller.isWithdrawn)
        XCTAssertFalse(controller.hasActiveConsent)
        XCTAssertFalse(controller.canRequestAccountDeletion, "Local withdrawal intent is not server acknowledgement")
        let store = try await RecognitionStudyPendingCaptureUploadStore.open(rootDirectory: directory)
        let first = try await store.withdrawalBarrierState()
        guard case .pending(let intent) = first else { return XCTFail("Withdrawal must be durable before a network attempt") }
        await controller.refresh()
        let second = try await store.withdrawalBarrierState()
        guard case .acknowledged(let acknowledged, _) = second else { return XCTFail("Refresh must resume the pending withdrawal") }
        XCTAssertEqual(acknowledged, intent)
        XCTAssertTrue(controller.isWithdrawn)
        XCTAssertFalse(controller.hasActiveConsent)
        XCTAssertTrue(controller.canRequestAccountDeletion, "Server-acknowledged withdrawal and an empty queue satisfy the study gate")
        let bodies = await server.requestBodies()
        XCTAssertEqual(bodies[1], bodies[2], "Withdrawal retry must reuse the exact idempotency identity")
    }

    func testExpiredAccountSessionCanSelectAnotherAccountsQueueWithoutReadingTheOldQueue() async throws {
        let text = "Optional personal chord handwriting research.\n"
        let configuration = try makeConfiguration(text: text)
        let first = "10000000-0000-4000-8000-000000000001"
        let second = "10000000-0000-4000-8000-000000000002"
        func token(_ id: String, expiry: Int) -> Data {
            Data(#"{"access_token":"access-test","refresh_token":"refresh-test","token_type":"bearer","expires_in":\#(expiry),"user":{"id":"\#(id)"}}"#.utf8)
        }
        func user(_ id: String) -> Data { Data(#"{"id":"\#(id)"}"#.utf8) }
        let authServer = CollectionFlowHTTPStub(replies: [
            .body(token(first, expiry: 10)), .body(user(first)), .offline,
            .body(token(second, expiry: 3600)), .body(user(second))
        ])
        let server = CollectionFlowHTTPStub(replies: [
            .body(try consentResponse(policyDigest: hash(text), status: "not-accepted").canonicalData())
        ])
        let auth = RecognitionStudyAccountSession(configuration: configuration, transport: authServer)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("study-account-switch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var openedAccounts: [String] = []
        let controller = RecognitionStudyCollectionController(
            configuration: configuration, auth: auth, transport: server,
            rootDirectoryProvider: { owner in
                openedAccounts.append(owner.uuidString.lowercased())
                return directory.appendingPathComponent(owner.uuidString.lowercased(), isDirectory: true)
            }, diagnosticRootDirectoryProvider: { directory.appendingPathComponent("diagnostics", isDirectory: true) }
        )
        try await auth.signIn(email: "first@example.invalid", password: "fixture-password")
        await controller.refresh() // Refresh-token failure clears only A's RAM session.
        XCTAssertFalse(auth.isSignedIn)
        XCTAssertNotNil(controller.errorMessage)
        try await auth.signIn(email: "second@example.invalid", password: "fixture-password")
        await controller.refresh()
        XCTAssertEqual(openedAccounts, [first, second])
        XCTAssertEqual(auth.userID?.uuidString.lowercased(), second)
        XCTAssertNotNil(controller.policy)
        XCTAssertNil(controller.errorMessage)
        XCTAssertEqual(controller.pendingCount, 0)
        let paths = await server.paths()
        XCTAssertEqual(paths, ["/functions/v1/recognition-study-consent"], "A's failed status attempt and B's refresh must not upload either queue")
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent(first).path))
    }

    func testConsentMustMatchTheExactDisplayedTextAndServerPresentation() throws {
        let text = "Optional personal chord handwriting research.\n"
        let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        let policy = try XCTUnwrap(consentResponse(policyDigest: digest).currentPolicy)
        XCTAssertNoThrow(try RecognitionStudyCollectionController.validateDisplayedPolicy(
            policy, text: text, presentationID: "personal-study-v1", presentationSHA256: digest
        ))
        for (displayedText, id, hash) in [
            (text + "Changed purpose.", "personal-study-v1", digest),
            (text, "other-policy-v1", digest),
            (text, "personal-study-v1", String(repeating: "a", count: 64))
        ] {
            XCTAssertThrowsError(try RecognitionStudyCollectionController.validateDisplayedPolicy(
                policy, text: displayedText, presentationID: id, presentationSHA256: hash
            )) { error in
                XCTAssertEqual(error as? RecognitionStudyCollectionError, .displayedPolicyMismatch)
            }
        }
    }

    func testGrantMustBindTheCurrentAccountConsentRecordAndEpoch() throws {
        let payload = try grantPayload()
        let consent = try XCTUnwrap(consentResponse(epoch: 7).consent)
        XCTAssertNoThrow(try RecognitionStudyCollectionController.validateGrantConsent(payload.consentBinding, consent: consent))
        for other in [
            try XCTUnwrap(consentResponse(epoch: 8).consent),
            try XCTUnwrap(consentResponse(recordID: "99999999-9999-4999-8999-999999999999").consent),
            try XCTUnwrap(consentResponse(status: "withdrawn").consent)
        ] {
            XCTAssertThrowsError(try RecognitionStudyCollectionController.validateGrantConsent(payload.consentBinding, consent: other)) { error in
                XCTAssertEqual(error as? RecognitionStudyCollectionError, .grantConsentMismatch)
            }
        }
    }

    func testMixedPlanFiltersUnsupportedCardsWithoutRenumberingSignedTickets() throws {
        let payload = try grantPayload()
        let selected = RecognitionStudyCollectionController.isolatedChordTickets(in: payload)
        XCTAssertEqual(selected.map(\.ordinal), [1, 3])
        XCTAssertEqual(selected, [payload.captureTickets[1], payload.captureTickets[3]])
        XCTAssertEqual(selected.map { $0.displayText.rawValue }, ["C7", "Db7"])
    }

    func testSurfaceUsesSignedInstructionsAndActualObservedOrientation() throws {
        let payload = try grantPayload()
        let ticket = payload.captureTickets[1]
        let surface = try RecognitionStudyCollectionController.surface(
            for: ticket, canvasSize: CGSize(width: 800, height: 300), orientation: .landscape
        )
        XCTAssertEqual(surface.presentedChartStyle, .rhythmSectionSheet)
        XCTAssertEqual(surface.presentedPaceInstruction, .careful)
        XCTAssertEqual(surface.presentedSizeInstruction, .large)
        XCTAssertEqual(surface.presentedConstructionInstruction, .mixedOrRetraced)
        XCTAssertEqual(surface.clientObservedOrientation, .landscape)
        XCTAssertThrowsError(try RecognitionStudyCollectionController.surface(
            for: payload.captureTickets[0], canvasSize: CGSize(width: 800, height: 300), orientation: .landscape
        )) { error in
            XCTAssertEqual(error as? RecognitionStudyCollectionError, .unsupportedPromptPlan)
        }
    }

    private func consentResponse(
        policyDigest: String = String(repeating: "a", count: 64),
        epoch: Int = 7,
        recordID: String = "33333333-3333-4333-8333-333333333333",
        status: String = "active"
    ) throws -> RecognitionStudyConsentResponse {
        let policy: [String: Any] = [
            "schemaVersion": "recognition-study-consent-policy-v1",
            "presentationID": "personal-study-v1", "presentationSHA256": policyDigest,
            "consentDocumentURL": "https://study.invalid/policy",
            "consentLedgerVersion": "consent-ledger-v1", "consentTextVersion": "consent-text-v1",
            "privacyNoticeVersion": "privacy-notice-v1", "dataUsePolicyVersion": "raw-stroke-research-v1",
            "retentionPolicyVersion": "retention-12-months-v1", "scope": "chord-recognition-research-v1",
            "rawStrokeDonationRequired": true
        ]
        var consent: [String: Any] = [
            "schemaVersion": "recognition-study-consent-record-summary-v1",
            "consentRecordID": recordID, "consentRecordSHA256": String(repeating: "b", count: 64),
            "consentLedgerEpoch": epoch, "consentLedgerVersion": "consent-ledger-v1",
            "consentTextVersion": "consent-text-v1", "privacyNoticeVersion": "privacy-notice-v1",
            "dataUsePolicyVersion": "raw-stroke-research-v1", "retentionPolicyVersion": "retention-12-months-v1",
            "scope": "chord-recognition-research-v1", "rawStrokeDonationAuthorized": true,
            "status": status, "acceptedAtUnixMilliseconds": 1_800_000_000_000,
            "withdrawnAtUnixMilliseconds": NSNull()
        ]
        if status == "withdrawn" { consent["withdrawnAtUnixMilliseconds"] = 1_800_000_001_000 }
        let object: [String: Any] = [
            "schemaVersion": "recognition-study-consent-response-v1", "status": status,
            "replayed": false, "currentPolicy": policy, "consent": status == "not-accepted" ? NSNull() : consent
        ]
        return try RecognitionStudyConsentResponse.decodeCanonicalData(canonical(object))
    }

    private func grantPayload(now: Int64 = 1_800_000_000) throws -> RecognitionStudyCaptureGrantPayload {
        let consent = try XCTUnwrap(consentResponse().consent)
        var binding = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(consent)) as? [String: Any])
        binding["schemaVersion"] = "recognition-study-consent-binding-v1"
        binding.removeValue(forKey: "status")
        binding.removeValue(forKey: "acceptedAtUnixMilliseconds")
        binding.removeValue(forKey: "withdrawnAtUnixMilliseconds")
        let ids = ["44444444-4444-4444-8444-444444444444", "55555555-5555-4555-8555-555555555555", "66666666-6666-4666-8666-666666666666", "77777777-7777-4777-8777-777777777777"]
        let kinds = ["realistic-row", "isolated-chord", "open-set-negative", "isolated-chord"]
        let display = ["C | G", "C7", "a word", "Db7"]
        let tickets: [[String: Any]] = (0..<4).map { index in [
            "captureAuthorizationID": ids[index], "ordinal": index,
            "promptID": "prompt-\(index)", "promptKind": kinds[index], "displayText": display[index],
            "presentedChartStyle": "rhythm-section-sheet", "requestedOrientation": "portrait",
            "presentedPace": "careful", "presentedSize": "large", "presentedConstruction": "mixed-or-retraced"
        ] }
        let payload: [String: Any] = [
            "schemaVersion": "recognition-study-capture-grant-v1", "artifactKind": "externally-authorized-session-grant-v1",
            "authorizationID": "11111111-1111-4111-8111-111111111111",
            "serviceSessionID": "22222222-2222-4222-8222-222222222222",
            "datasetVersion": "writer-pilot-2026-01", "collectionProtocolVersion": "writer-independent-capture-v2",
            "promptPlanVersion": "pilot-prompts-v1", "expectedCaptureCount": 4,
            "consentBinding": binding,
            "clientRequirements": ["expectedBundleIdentifier": "com.ichart.recognitionstudy", "minimumBuildNumber": 1, "captureContractVersion": "recognition-study-authorized-capture-v1"],
            "captureTickets": tickets, "issuedAtUnixSeconds": now - 1,
            "notBeforeUnixSeconds": now - 1, "expiresAtUnixSeconds": now + 3_600, "authorizationEpoch": 1
        ]
        return try RecognitionStudyCaptureGrantPayload.decodeCanonicalData(canonical(payload))
    }

    private func canonical(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func makeController(
        text: String, transport: CollectionFlowHTTPStub
    ) async throws -> (RecognitionStudyCollectionController, RecognitionStudyAccountSession, URL) {
        let configuration = try makeConfiguration(text: text)
        let authServer = CollectionFlowHTTPStub(replies: [
            .body(Data(#"{"access_token":"access-test","refresh_token":"refresh-test","token_type":"bearer","expires_in":3600,"user":{"id":"10000000-0000-4000-8000-000000000001"}}"#.utf8)),
            .body(Data(#"{"id":"10000000-0000-4000-8000-000000000001","email":"writer@example.invalid"}"#.utf8))
        ])
        let auth = RecognitionStudyAccountSession(configuration: configuration, transport: authServer)
        try await auth.signIn(email: "writer@example.invalid", password: "fixture-password")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("study-controller-test-\(UUID().uuidString)", isDirectory: true)
        let controller = RecognitionStudyCollectionController(
            configuration: configuration, auth: auth, transport: transport,
            rootDirectoryProvider: { _ in directory },
            diagnosticRootDirectoryProvider: { directory.appendingPathComponent("diagnostics", isDirectory: true) }
        )
        return (controller, auth, directory)
    }

    private func makeConfiguration(text: String) throws -> RecognitionStudyCollectionConfiguration {
        try RecognitionStudyCollectionConfiguration(
            baseURL: XCTUnwrap(URL(string: "https://pausvvwoazbvmzyrebwl.supabase.co")),
            publishableKey: "sb_publishable_test",
            trustedPublicKeysByID: ["study-test-v1": Data(repeating: 1, count: 32)],
            consentText: text, presentationID: "personal-study-v1", presentationSHA256: hash(text)
        )
    }

    private func makeWritingController(
        uploadReplies: [CollectionFlowHTTPStub.Reply]
    ) async throws -> (RecognitionStudyCollectionController, CollectionFlowHTTPStub, URL) {
        let text = "Optional personal chord handwriting research.\n"
        let key = Curve25519.Signing.PrivateKey()
        let payload = try grantPayload(now: Int64(Date().timeIntervalSince1970))
        let payloadData = try payload.canonicalData()
        let artifact = try canonical([
            "schemaVersion": "recognition-study-signed-capture-grant-v1",
            "payload": JSONSerialization.jsonObject(with: payloadData),
            "signingKeyID": "study-test-v1",
            "signatureBase64": key.signature(for: payloadData).base64EncodedString()
        ])
        let configuration = try RecognitionStudyCollectionConfiguration(
            baseURL: XCTUnwrap(URL(string: "https://pausvvwoazbvmzyrebwl.supabase.co")),
            publishableKey: "sb_publishable_test", trustedPublicKeysByID: ["study-test-v1": key.publicKey.rawRepresentation],
            consentText: text, presentationID: "personal-study-v1", presentationSHA256: hash(text)
        )
        let authServer = CollectionFlowHTTPStub(replies: [
            .body(Data(#"{"access_token":"access-test","refresh_token":"refresh-test","token_type":"bearer","expires_in":3600,"user":{"id":"10000000-0000-4000-8000-000000000001"}}"#.utf8)),
            .body(Data(#"{"id":"10000000-0000-4000-8000-000000000001","email":"writer@example.invalid"}"#.utf8))
        ])
        let auth = RecognitionStudyAccountSession(configuration: configuration, transport: authServer)
        try await auth.signIn(email: "writer@example.invalid", password: "fixture-password")
        let status = try consentResponse(policyDigest: hash(text)).canonicalData()
        let server = CollectionFlowHTTPStub(replies: [.body(status), .body(status), .grant(artifact)] + uploadReplies)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("study-full-capture-\(UUID().uuidString)", isDirectory: true)
        return (
            RecognitionStudyCollectionController(configuration: configuration, auth: auth, transport: server, rootDirectoryProvider: { _ in directory }, diagnosticRootDirectoryProvider: { directory.appendingPathComponent("diagnostics", isDirectory: true) }),
            server, directory
        )
    }

    private func syntheticDrawing() -> PKDrawing {
        let points = [
            CGPoint(x: 30.1234567890123, y: 28.9876543210123),
            CGPoint(x: 43.3333333333333, y: 45.1111111111111),
            CGPoint(x: 57.7777777777778, y: 30.2222222222222)
        ].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1234567890123,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
    }
}

private actor CollectionFlowHTTPStub: RecognitionStudyCaptureHTTPTransport {
    enum Reply: Sendable { case body(Data); case offline; case grant(Data); case automaticReceipt }
    private var replies: [Reply]
    private var requests: [URLRequest] = []
    init(replies: [Reply]) { self.replies = replies }
    func paths() -> [String] { requests.compactMap { $0.url?.path } }
    func requestBodies() -> [Data?] { requests.map(\.httpBody) }
    func uploadBodies() -> [Data] { requests.filter { $0.url?.path == "/functions/v1/recognition-study-capture-upload" }.compactMap(\.httpBody) }
    func append(_ next: [Reply]) { replies.append(contentsOf: next) }
    func send(_ request: URLRequest, maximumResponseByteCount: Int) async throws -> RecognitionStudyCaptureHTTPResponse {
        requests.append(request)
        guard !replies.isEmpty else { throw URLError(.badServerResponse) }
        switch replies.removeFirst() {
        case .offline: throw URLError(.notConnectedToInternet)
        case .grant(let bytes):
            return RecognitionStudyCaptureHTTPResponse(
                url: request.url, statusCode: 201, contentType: RecognitionStudyCaptureHTTPClient.grantMediaType,
                cacheControl: "private, no-store", authorityArtifactSHA256: RecognitionStudySHA256(digesting: bytes).rawValue,
                body: bytes
            )
        case .automaticReceipt:
            guard let body = request.httpBody,
                  let object = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let envelope = object["envelope"] as? [String: Any],
                  let packetBase64 = object["canonicalPacketBase64"] as? String,
                  let packet = Data(base64Encoded: packetBase64),
                  let capture = envelope["captureAuthorizationID"] as? String else { throw URLError(.badServerResponse) }
            let envelopeData = try JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes])
            let receipt: [String: Any] = [
                "schemaVersion": "recognition-study-capture-receipt-v1", "accepted": true,
                "receiptID": "99999999-9999-4999-8999-999999999999", "captureAuthorizationID": capture,
                "envelopeSHA256": RecognitionStudySHA256(digesting: envelopeData).rawValue,
                "canonicalPacketSHA256": RecognitionStudySHA256(digesting: packet).rawValue,
                "canonicalPacketByteCount": packet.count, "receivedAtUnixMilliseconds": Int64(Date().timeIntervalSince1970 * 1_000),
                "replayed": false, "grantCompleted": false
            ]
            let bytes = try JSONSerialization.data(withJSONObject: receipt, options: [.sortedKeys, .withoutEscapingSlashes])
            return RecognitionStudyCaptureHTTPResponse(
                url: request.url, statusCode: 201, contentType: RecognitionStudyCaptureHTTPClient.receiptMediaType,
                cacheControl: "private, no-store", captureReceiptID: "99999999-9999-4999-8999-999999999999", body: bytes
            )
        case .body(let bytes):
            return RecognitionStudyCaptureHTTPResponse(
                url: request.url, statusCode: 200,
                contentType: request.url?.path.hasPrefix("/functions/") == true
                    ? RecognitionStudyConsentHTTPClient.mediaType : "application/json",
                cacheControl: "private, no-store", body: bytes
            )
        }
    }
}
