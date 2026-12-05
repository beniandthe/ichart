#if canImport(PencilKit) && canImport(UIKit)
import Combine
import CryptoKit
import Foundation
import PencilKit
import UIKit

enum RecognitionStudyCollectionError: Error, Equatable {
    case signInRequired
    case accountChanged
    case policyUnavailable
    case displayedPolicyMismatch
    case explicitAuthorizationRequired
    case consentRequired
    case grantConsentMismatch
    case unsupportedPromptPlan
    case noCurrentPrompt
    case confirmPromptFirst
    case emptyDrawing
    case withdrawalActive
    case orientationMismatch(required: String)
    case queueReadBackMissing
}

/// The connected study has its own account-scoped queue. It never reads or
/// converts the local engineering store, saved charts, or production settings.
@MainActor
final class RecognitionStudyCollectionController: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var policy: RecognitionStudyConsentPolicy?
    @Published private(set) var consent: RecognitionStudyConsentRecordSummary?
    @Published private(set) var hasActiveConsent = false
    @Published private(set) var isWithdrawn = false
    @Published private(set) var pendingCount = 0
    @Published private(set) var pendingCountIsKnown = true
    @Published private(set) var lastCaptureDiagnostic: String?
    @Published private(set) var receivedCount = 0
    @Published private(set) var submittedCount = 0
    @Published private(set) var ticketIndex = 0
    @Published private(set) var verifiedGrant: RecognitionStudyVerifiedCaptureGrant?
    @Published private(set) var statusMessage = "Sign in to review the optional handwriting study."
    @Published private(set) var errorMessage: String?

    let configuration: RecognitionStudyCollectionConfiguration
    let auth: RecognitionStudyAccountSession
    private let consentClient: RecognitionStudyConsentHTTPClient
    private let captureClient: RecognitionStudyCaptureHTTPClient
    private var accountID: UUID?
    private var pendingStore: RecognitionStudyPendingCaptureUploadStore?
    private var uploader: RecognitionStudyCaptureUploadCoordinator?
    private var withdrawer: RecognitionStudyConsentWithdrawalCoordinator?
    private let rootDirectoryProvider: (UUID) throws -> URL
    private let diagnosticRootDirectoryProvider: () throws -> URL
    private let ioTrace = RecognitionStudyCollectionIOTrace()

    init(
        configuration: RecognitionStudyCollectionConfiguration,
        auth: RecognitionStudyAccountSession,
        transport: any RecognitionStudyCaptureHTTPTransport = RecognitionStudyBoundedURLSessionTransport(),
        rootDirectoryProvider: ((UUID) throws -> URL)? = nil,
        diagnosticRootDirectoryProvider: (() throws -> URL)? = nil
    ) {
        self.configuration = configuration
        self.auth = auth
        consentClient = RecognitionStudyConsentHTTPClient(
            configuration: configuration.httpConfiguration, transport: transport
        )
        captureClient = RecognitionStudyCaptureHTTPClient(
            configuration: configuration.httpConfiguration, transport: transport
        )
        self.rootDirectoryProvider = rootDirectoryProvider ?? { owner in
            try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("RecognitionStudyCollection", isDirectory: true)
                .appendingPathComponent(owner.uuidString.lowercased(), isDirectory: true)
        }
        self.diagnosticRootDirectoryProvider = diagnosticRootDirectoryProvider ?? {
            try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("RecognitionStudyCollection", isDirectory: true)
        }
    }

    private var supportedTickets: [RecognitionStudyCaptureGrantPromptTicket] {
        verifiedGrant.map { Self.isolatedChordTickets(in: $0.payload) } ?? []
    }

    var currentTicket: RecognitionStudyCaptureGrantPromptTicket? {
        guard supportedTickets.indices.contains(ticketIndex) else { return nil }
        return supportedTickets[ticketIndex]
    }

    var totalTickets: Int { supportedTickets.count }
    var grantExpiresAt: Date? {
        verifiedGrant.map { Date(timeIntervalSince1970: TimeInterval($0.payload.expiresAtUnixSeconds)) }
    }
    var grantIsExpired: Bool { grantExpiresAt.map { $0 <= Date() } ?? false }
    var canCapture: Bool { hasActiveConsent && !isWithdrawn && currentTicket != nil && !isBusy && !grantIsExpired }
    /// Account deletion is separate from study withdrawal. A never-enrolled
    /// account may also delete itself after a verified status read; it must not
    /// accept the study merely to gain access to account deletion.
    var canRequestAccountDeletion: Bool {
        guard auth.isSignedIn, let owner = auth.userID, accountID == owner,
              !isBusy, errorMessage == nil, pendingCountIsKnown, pendingCount == 0,
              !hasActiveConsent else { return false }
        return consent?.status == .withdrawn || (policy != nil && consent == nil)
    }

    func canSubmit(orientation: RecognitionStudyObservedOrientation) -> Bool {
        canCapture && currentTicket?.requestedOrientation.rawValue == orientation.rawValue
    }

    static func isolatedChordTickets(in payload: RecognitionStudyCaptureGrantPayload) -> [RecognitionStudyCaptureGrantPromptTicket] {
        // Preserve the service's original ticket objects and signed ordinals;
        // row and negative cards remain unused by this single-chord surface.
        payload.captureTickets.filter { $0.promptKind == .isolatedChord }
    }

    func refresh() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        var refreshStage = "account-state"
        do {
            // A failed token refresh can sign the old account out. A later,
            // independently verified sign-in may select a different account;
            // refresh must open that account's own queue before strict checks.
            guard let owner = auth.userID else { throw RecognitionStudyCollectionError.signInRequired }
            if accountID != owner {
                clearAccountState()
                refreshStage = "queue-open"
                let trace = ioTrace
                let store = try await RecognitionStudyPendingCaptureUploadStore.open(
                    rootDirectory: rootDirectoryProvider(owner),
                    hooks: RecognitionStudyPendingCaptureUploadStoreHooks(
                        classifiesProtectedDataError: { error in
                            trace.observeFailure(error)
                            let value = error as NSError
                            return value.domain == NSCocoaErrorDomain
                                && (value.code == CocoaError.Code.fileReadNoPermission.rawValue
                                    || value.code == CocoaError.Code.fileWriteNoPermission.rawValue)
                        },
                        observePolicyRequest: { trace.observe($0) }
                    )
                )
                try requireCurrentAccount(owner)
                accountID = owner
                pendingStore = store
                uploader = RecognitionStudyCaptureUploadCoordinator(store: store, uploader: captureClient)
                withdrawer = RecognitionStudyConsentWithdrawalCoordinator(store: store, consentWithdrawer: consentClient)
            }
            guard let store = pendingStore else { throw RecognitionStudyCollectionError.signInRequired }
            refreshStage = "withdrawal-state"
            let barrier = try await store.withdrawalBarrierState()
            if case .pending = barrier {
                isWithdrawn = true
                hasActiveConsent = false
                verifiedGrant = nil
                if let withdrawer {
                    refreshStage = "withdrawal-resume"
                    _ = try await withdrawer.resumeWithdrawal(accessTokenProvider: tokenProvider(for: owner))
                }
            }
            if case .acknowledged(_, let response) = try await store.withdrawalBarrierState() {
                isWithdrawn = true
                hasActiveConsent = false
                verifiedGrant = nil
                consent = response.consent
                statusMessage = "Study participation is withdrawn. Pending study samples on this iPad were deleted."
                await updatePendingCount()
                return
            }
            refreshStage = "consent-status"
            let response = try await consentClient.status(accessToken: currentToken(for: owner))
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            try await mirrorServerWithdrawal(response)
            refreshStage = "pending-read"
            await updatePendingCount()
            statusMessage = hasActiveConsent
                ? "Consent is active. Start a prompted writing pass, or retry pending uploads."
                : "Read the study information below. Participation is optional and starts only after your explicit choice."
            if pendingCountIsKnown { recordCaptureDiagnostic(phase: "refresh-verified") }
        } catch {
            pendingCountIsKnown = false
            recordCaptureDiagnostic(phase: refreshStage, error: error)
            if refreshStage == "queue-open" || refreshStage == "withdrawal-state" {
                errorMessage = "The local study queue could not be read. Your pending samples have been preserved. Tap Refresh to try again."
            } else {
                errorMessage = "The study could not refresh its account or consent status. Check your connection and try again."
            }
        }
    }

    func acceptConsent(explicitAuthorization: Bool) async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        do {
            guard explicitAuthorization else { throw RecognitionStudyCollectionError.explicitAuthorizationRequired }
            guard !isWithdrawn else { throw RecognitionStudyCollectionError.withdrawalActive }
            let owner = try requireSignedInAccount()
            guard let policy else { throw RecognitionStudyCollectionError.policyUnavailable }
            try validateDisplayedPolicy(policy)
            let response = try await consentClient.accept(
                policy: policy, clientRequestID: UUID(), accessToken: currentToken(for: owner)
            )
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            statusMessage = "Your study consent is active. Tap Start writing pass when you are ready."
        } catch {
            errorMessage = "Consent was not confirmed. No study capture has started. Refresh and try again."
        }
    }

    func startWritingPass() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        var startStage = "pass-account"
        do {
            let owner = try requireSignedInAccount()
            guard !isWithdrawn else { throw RecognitionStudyCollectionError.withdrawalActive }
            startStage = "pass-consent-status"
            let response = try await consentClient.status(accessToken: currentToken(for: owner))
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            try await mirrorServerWithdrawal(response)
            guard hasActiveConsent, let consent else { throw RecognitionStudyCollectionError.consentRequired }
            startStage = "pass-grant-request"
            let result = try await captureClient.requestGrant(
                clientRequestID: UUID(), accessToken: currentToken(for: owner),
                trustedPublicKeysByID: configuration.trustedPublicKeysByID,
                actualBundleIdentifier: Bundle.main.bundleIdentifier ?? "",
                actualBuildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            )
            try requireCurrentAccount(owner)
            let grant = result.verifiedGrant
            startStage = "pass-grant-consent"
            try Self.validateGrantConsent(grant.payload.consentBinding, consent: consent)
            guard grant.payload.captureTickets.contains(where: { $0.promptKind == .isolatedChord }) else {
                throw RecognitionStudyCollectionError.unsupportedPromptPlan
            }
            verifiedGrant = grant
            ticketIndex = 0
            submittedCount = 0
            statusMessage = "Write only the prompted chord. Confirm that you wrote it correctly before sending each sample."
            recordCaptureDiagnostic(phase: "pass-verified")
        } catch {
            verifiedGrant = nil
            recordCaptureDiagnostic(phase: startStage, error: error)
            if error as? RecognitionStudyCaptureGrantContractError == .authorizationNotYetValid {
                errorMessage = "The writing authorization is not valid yet. Check Settings → General → Date & Time on your iPad, then tap Start writing pass again."
            } else {
                errorMessage = "A verified writing pass could not be started. Tap Refresh, then Start writing pass to try again."
            }
        }
    }

    /// A true result means exact upload bytes were durably queued. Network
    /// failure after that point leaves them for manual retry and advances once.
    func submit(
        drawing: PKDrawing, canvasSize: CGSize,
        orientation: RecognitionStudyObservedOrientation,
        confirmedAsPrompted: Bool
    ) async -> Bool {
        guard beginOperation() else { return false }
        defer { isBusy = false }
        var durablyQueued = false
        var captureStage = "validate-card"
        do {
            guard confirmedAsPrompted else { throw RecognitionStudyCollectionError.confirmPromptFirst }
            let owner = try requireSignedInAccount()
            guard !isWithdrawn, hasActiveConsent else { throw RecognitionStudyCollectionError.consentRequired }
            guard let grant = verifiedGrant, let ticket = currentTicket,
                  let store = pendingStore else { throw RecognitionStudyCollectionError.noCurrentPrompt }
            guard orientation.rawValue == ticket.requestedOrientation.rawValue else {
                throw RecognitionStudyCollectionError.orientationMismatch(required: ticket.requestedOrientation.rawValue)
            }
            // Recheck expiry and the real installed identity before each new capture.
            let currentGrant = try RecognitionStudyVerifiedCaptureGrant.verify(
                grant.signedGrant, trustedPublicKeysByID: configuration.trustedPublicKeysByID,
                validationUnixSeconds: Int64(Date().timeIntervalSince1970),
                actualBundleIdentifier: Bundle.main.bundleIdentifier ?? "",
                actualBuildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            )
            let strokes = PencilKitInkAdapter.inkStrokes(from: drawing)
            guard strokes.contains(where: { !$0.points.isEmpty }) else { throw RecognitionStudyCollectionError.emptyDrawing }
            captureStage = "prepare-packet"
            let packet = try ChordInkCanonicalTrajectoryPacket(strokes: strokes)
            let surface = try Self.surface(for: ticket, canvasSize: canvasSize, orientation: orientation)
            let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
            captureStage = "prepare-envelope"
            let envelope = try RecognitionStudyAuthorizedCaptureEnvelope(
                verifiedGrant: currentGrant, ticket: ticket,
                clientAppContext: Self.clientAppContext(), clientObservedSurface: surface,
                clientCapturedAtUnixMilliseconds: timestamp, packet: packet
            )
            captureStage = "prepare-upload"
            let upload = try RecognitionStudyPreparedCaptureUpload(
                verifiedGrant: currentGrant, ticket: ticket, envelope: envelope, packet: packet
            )
            try requireCurrentAccount(owner)
            captureStage = "queue-commit"
            _ = try await store.enqueue(upload, enqueuedAtUnixMilliseconds: timestamp)
            // A successful enqueue call is insufficient for UI advancement:
            // read the exact protected bytes back through the restoration path.
            captureStage = "queue-readback"
            let committed = try await store.pendingUploads()
            guard committed.contains(upload) else {
                throw RecognitionStudyCollectionError.queueReadBackMissing
            }
            durablyQueued = true
            await updatePendingCount()
            recordCaptureDiagnostic(phase: "queue-validated")
            captureStage = "upload-and-receipt"
            let received = try await flush(for: owner)
            guard received.contains(where: { $0.captureAuthorizationID == upload.captureAuthorizationID }) else {
                // An empty retry snapshot must never be called a successful
                // upload. Preserve the original canvas if neither an exact
                // queued capture nor its bound receipt is observed.
                let remaining = try await store.pendingUploads()
                if !remaining.contains(upload) { durablyQueued = false }
                throw RecognitionStudyCollectionError.queueReadBackMissing
            }
            statusMessage = ticketIndex + 1 >= totalTickets
                ? "Writing pass complete. The received and pending counts below show upload status."
                : "Sample received. Write the next prompted chord."
            recordCaptureDiagnostic(phase: "receipt-validated")
        } catch {
            if durablyQueued {
                errorMessage = "Your sample is saved in this account’s protected queue. Use Retry pending uploads when connected."
            } else if case RecognitionStudyCollectionError.orientationMismatch(let required) = error {
                errorMessage = "Rotate your iPad to \(required), then send this sample again. Your drawing has not been cleared or sent."
            } else if error as? RecognitionStudyCollectionError == .emptyDrawing {
                errorMessage = "Write the prompted chord before sending. No sample was saved or sent."
            } else if error as? RecognitionStudyCollectionError == .confirmPromptFirst {
                errorMessage = "Check that your writing matches the prompted chord, then turn on the confirmation before sending. Your drawing is still here."
            } else if error as? RecognitionStudyCaptureGrantContractError == .authorizationExpired {
                errorMessage = "This writing pass has expired. Start a new writing pass to continue. Your current drawing has not been sent."
            } else if error as? RecognitionStudyCollectionError == .queueReadBackMissing {
                errorMessage = "This sample could not be verified in the saved queue or by a server receipt. Your drawing has not been cleared. Keep it on screen and try again."
            } else {
                errorMessage = "The sample was not saved or sent. Check the prompt, confirm your writing, and try again. Your drawing is still here."
            }
            await updatePendingCount()
            recordCaptureDiagnostic(phase: captureStage, error: error)
        }
        if durablyQueued {
            // Keep the current ticket and canvas stable throughout commit and
            // readback. Only now may the view advance and clear that drawing.
            ticketIndex += 1
            submittedCount += 1
        }
        return durablyQueued
    }

    func retryPendingUploads() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        do {
            let owner = try requireSignedInAccount()
            let response = try await consentClient.status(accessToken: currentToken(for: owner))
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            try await mirrorServerWithdrawal(response)
            guard hasActiveConsent, !isWithdrawn else { throw RecognitionStudyCollectionError.consentRequired }
            _ = try await flush(for: owner)
            statusMessage = "Pending upload attempt finished. Only verified server receipts count as received."
        } catch {
            errorMessage = "Pending samples were not all acknowledged. They remain saved for this account; refresh or retry when connected."
            await updatePendingCount()
        }
    }

    func withdraw() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        isWithdrawn = true
        hasActiveConsent = false
        verifiedGrant = nil
        do {
            let owner = try requireSignedInAccount()
            guard let consent, let withdrawer, let pendingStore else { throw RecognitionStudyCollectionError.consentRequired }
            let response: RecognitionStudyConsentResponse
            switch try await pendingStore.withdrawalBarrierState() {
            case .none:
                response = try await withdrawer.requestWithdrawal(
                    consentRecordID: consent.consentRecordID.uuid, clientRequestID: UUID(),
                    accessTokenProvider: tokenProvider(for: owner)
                )
            case .pending, .acknowledged:
                response = try await withdrawer.resumeWithdrawal(accessTokenProvider: tokenProvider(for: owner))
            }
            self.consent = response.consent
            statusMessage = "Withdrawal confirmed. Pending study samples on this iPad were deleted. Previously exported copies and trained models are covered by the study policy."
        } catch {
            errorMessage = "Collection is stopped on this iPad. Withdrawal needs a connection to finish; sign in to this account and Refresh to retry."
        }
        await updatePendingCount()
    }

    func signOut() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        clearAccountState()
        await auth.signOut()
        statusMessage = "Signed out. Any pending study samples stay protected for their original account and are not sent by another account."
    }

    func deletePendingSamples() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        do {
            _ = try requireSignedInAccount()
            guard let uploader else { throw RecognitionStudyCollectionError.signInRequired }
            try await uploader.purgePendingAndQuarantinedData()
            verifiedGrant = nil
            await updatePendingCount()
            statusMessage = "Pending samples were deleted from this iPad. Previously received server samples are unchanged. Start a fresh writing pass for new samples."
        } catch {
            errorMessage = "Pending samples could not be deleted. They remain protected; try again."
            await updatePendingCount()
        }
    }

    static func validateDisplayedPolicy(
        _ policy: RecognitionStudyConsentPolicy,
        text: String, presentationID: String, presentationSHA256: String
    ) throws {
        try policy.validateContract()
        let displayedHash = SHA256.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }.joined()
        guard displayedHash == presentationSHA256,
              policy.presentationID.rawValue == presentationID,
              policy.presentationSHA256.rawValue == presentationSHA256 else {
            throw RecognitionStudyCollectionError.displayedPolicyMismatch
        }
    }

    static func validateGrantConsent(
        _ binding: RecognitionStudyCaptureGrantConsentBinding,
        consent: RecognitionStudyConsentRecordSummary
    ) throws {
        guard consent.status == .active, consent.rawStrokeDonationAuthorized,
              binding.consentRecordID == consent.consentRecordID,
              binding.consentRecordSHA256 == consent.consentRecordSHA256,
              binding.consentLedgerEpoch == consent.consentLedgerEpoch,
              binding.consentLedgerVersion == consent.consentLedgerVersion,
              binding.consentTextVersion == consent.consentTextVersion,
              binding.privacyNoticeVersion == consent.privacyNoticeVersion,
              binding.dataUsePolicyVersion == consent.dataUsePolicyVersion,
              binding.retentionPolicyVersion == consent.retentionPolicyVersion,
              binding.scope == consent.scope else {
            throw RecognitionStudyCollectionError.grantConsentMismatch
        }
    }

    static func surface(
        for ticket: RecognitionStudyCaptureGrantPromptTicket,
        canvasSize: CGSize, orientation: RecognitionStudyObservedOrientation
    ) throws -> RecognitionStudyPresentedSurface {
        guard ticket.promptKind == .isolatedChord,
              let style = RecognitionStudyPresentedChartStyle(rawValue: ticket.presentedChartStyle.rawValue),
              let pace = RecognitionStudyPresentedPaceInstruction(rawValue: ticket.presentedPace.rawValue),
              let size = RecognitionStudyPresentedSizeInstruction(rawValue: ticket.presentedSize.rawValue),
              let construction = RecognitionStudyPresentedConstructionInstruction(rawValue: ticket.presentedConstruction.rawValue) else {
            throw RecognitionStudyCollectionError.unsupportedPromptPlan
        }
        return try RecognitionStudyPresentedSurface(
            presentedChartStyle: style, clientObservedOrientation: orientation,
            canvasWidth: Double(canvasSize.width), canvasHeight: Double(canvasSize.height),
            presentedPaceInstruction: pace, presentedSizeInstruction: size,
            presentedConstructionInstruction: construction
        )
    }

    private func beginOperation() -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        errorMessage = nil
        ioTrace.reset()
        return true
    }

    private func requireSignedInAccount() throws -> UUID {
        guard let owner = auth.userID else { throw RecognitionStudyCollectionError.signInRequired }
        if let accountID, accountID != owner { throw RecognitionStudyCollectionError.accountChanged }
        return owner
    }

    private func requireCurrentAccount(_ owner: UUID) throws {
        guard auth.userID == owner else { throw RecognitionStudyCollectionError.accountChanged }
    }

    private func currentToken(for owner: UUID) async throws -> String {
        try requireCurrentAccount(owner)
        let token = try await auth.accessToken()
        try requireCurrentAccount(owner)
        return token
    }

    private func tokenProvider(for owner: UUID) -> @Sendable () async throws -> String {
        { @MainActor [weak self] in
            guard let self else { throw RecognitionStudyCollectionError.signInRequired }
            return try await self.currentToken(for: owner)
        }
    }

    private func validateDisplayedPolicy(_ policy: RecognitionStudyConsentPolicy) throws {
        try Self.validateDisplayedPolicy(
            policy, text: configuration.consentText,
            presentationID: configuration.presentationID,
            presentationSHA256: configuration.presentationSHA256
        )
    }

    private func applyConsentResponse(_ response: RecognitionStudyConsentResponse) throws {
        hasActiveConsent = false
        guard let nextPolicy = response.currentPolicy else { throw RecognitionStudyCollectionError.policyUnavailable }
        try validateDisplayedPolicy(nextPolicy)
        policy = nextPolicy
        consent = response.consent
        if response.status == .active {
            try response.validateAcceptance(of: nextPolicy)
            hasActiveConsent = true
        } else {
            verifiedGrant = nil
        }
        if response.status == .withdrawn { isWithdrawn = true }
    }

    private func flush(for owner: UUID) async throws -> [RecognitionStudyCaptureReceipt] {
        guard let uploader, let pendingStore else { throw RecognitionStudyCollectionError.signInRequired }
        let beforeCount = try await pendingStore.pendingUploads().count
        do {
            let result = try await uploader.flushPending(accessTokenProvider: tokenProvider(for: owner))
            try requireCurrentAccount(owner)
            receivedCount += result.acknowledgedReceipts.count
            pendingCount = result.remainingCaptureCount
            pendingCountIsKnown = true
            return result.acknowledgedReceipts
        } catch {
            // An earlier item may have a valid committed receipt even when a
            // later item fails. Removal from this serial queue requires that
            // receipt; keep the visible count truthful for the partial pass.
            let afterCount = try await pendingStore.pendingUploads().count
            receivedCount += max(0, beforeCount - afterCount)
            pendingCount = afterCount
            pendingCountIsKnown = true
            throw error
        }
    }

    private func mirrorServerWithdrawal(_ response: RecognitionStudyConsentResponse) async throws {
        guard response.status == .withdrawn, let consent = response.consent,
              let pendingStore else { return }
        let intent: RecognitionStudyPendingConsentWithdrawal
        switch try await pendingStore.withdrawalBarrierState() {
        case .none:
            intent = try await pendingStore.registerWithdrawalBarrierAndPurge(
                consentRecordID: consent.consentRecordID.uuid, clientRequestID: UUID()
            )
        case .pending(let existing):
            intent = existing
            try await pendingStore.purgeAllPendingAndQuarantinedData()
        case .acknowledged:
            return
        }
        try await pendingStore.markWithdrawalAcknowledged(response, for: intent)
    }

    private func updatePendingCount() async {
        guard let pendingStore else { pendingCount = 0; pendingCountIsKnown = true; return }
        do {
            let barrier = try await pendingStore.withdrawalBarrierState()
            switch barrier {
            case .pending, .acknowledged:
                // Installing either barrier has already purged raw queue data;
                // pendingUploads intentionally refuses reads behind a barrier.
                pendingCount = 0
                pendingCountIsKnown = true
                return
            case .none:
                break
            }
            pendingCount = try await pendingStore.pendingUploads().count
            pendingCountIsKnown = true
        } catch {
            // A failed read is unknown, never an empty queue. Keep the last
            // count but label it unavailable until a verified read succeeds.
            pendingCountIsKnown = false
            if errorMessage == nil {
                errorMessage = "The local study queue could not be read. Your pending samples have been preserved. Tap Refresh to try again."
            }
            recordCaptureDiagnostic(phase: "pending-read", error: error)
        }
    }

    /// Fixed phase labels and numeric OS error codes only. This local receipt
    /// excludes coordinates, packet/envelope bytes, labels, tokens, account
    /// identifiers, file paths and error descriptions. It is safe for a user
    /// to read aloud while debugging without sharing their handwriting.
    private func recordCaptureDiagnostic(phase: String, error: Error? = nil) {
        var record: [String: Any] = [
            "schemaVersion": "recognition-study-capture-status-v1",
            "phase": phase,
            "observedAtUnixMilliseconds": Int64(Date().timeIntervalSince1970 * 1_000),
            "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            "pendingCountKnown": pendingCountIsKnown,
            "pendingCount": pendingCount,
            "receivedCountThisVisit": receivedCount,
            "submittedCountThisPass": submittedCount
        ]
        for (key, value) in ioTrace.snapshot() { record[key] = value }
        if let error {
            let osError = error as NSError
            let domain = String(osError.domain.prefix(120))
            record["errorDomain"] = domain
            record["errorCode"] = osError.code
            if let underlying = osError.userInfo[NSUnderlyingErrorKey] as? NSError {
                record["underlyingErrorDomain"] = String(underlying.domain.prefix(120))
                record["underlyingErrorCode"] = underlying.code
            }
            if let grantError = error as? RecognitionStudyCaptureGrantContractError {
                switch grantError {
                case .authorizationNotYetValid: record["grantFailure"] = "not-yet-valid"
                case .authorizationExpired: record["grantFailure"] = "expired"
                case .signatureVerificationFailed: record["grantFailure"] = "signature-verification"
                default: record["grantFailure"] = "other-fixed-contract-check"
                }
            }
            if case RecognitionStudyPendingCaptureUploadStoreError.corruptArtifact(let reason) = error {
                let allowedReasons: Set<String> = [
                    "enqueuedAtUnixMilliseconds", "commit binding", "prepared upload binding",
                    "capture identity", "invalid pending item", "unexpected bundle contents",
                    "symbolic link", "expected directory", "refusing overwrite", "store byte count overflow",
                    "withdrawal intent schema", "withdrawal acknowledgement binding", "missing withdrawal intent",
                    "withdrawal bundle contents", "commit schema", "commit limits", "acknowledged identity collision"
                ]
                record["queueCorruptReason"] = allowedReasons.contains(reason) ? reason : "other-fixed-contract-check"
            }
            lastCaptureDiagnostic = "\(phase) · \(domain) \(osError.code)"
        } else {
            lastCaptureDiagnostic = phase
        }
        do {
            let directory = try diagnosticRootDirectoryProvider()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let bytes = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            var url = directory.appendingPathComponent("collection-diagnostic.json")
            try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try url.setResourceValues(attributes)
        } catch {
            // Diagnostics must never erase a drawing or change capture state.
        }
    }

    private func clearAccountState() {
        accountID = nil
        pendingStore = nil
        uploader = nil
        withdrawer = nil
        policy = nil
        consent = nil
        hasActiveConsent = false
        isWithdrawn = false
        verifiedGrant = nil
        ticketIndex = 0
        submittedCount = 0
        receivedCount = 0
        pendingCount = 0
        pendingCountIsKnown = true
        lastCaptureDiagnostic = nil
        errorMessage = nil
    }

    private static func clientAppContext() throws -> RecognitionStudyClientAppContext {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return try RecognitionStudyClientAppContext(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
            buildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
            operatingSystemMajorVersion: UInt16(clamping: system.majorVersion),
            operatingSystemMinorVersion: UInt16(clamping: system.minorVersion)
        )
    }
}

/// A small RAM-only bridge for existing store hooks. Only fixed operation and
/// bucket names plus numeric native error metadata cross the actor boundary.
/// It never retains the supplied URL or an Error/userInfo object.
private final class RecognitionStudyCollectionIOTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var fields: [String: Any] = [:]

    func reset() {
        lock.lock()
        fields.removeAll()
        lock.unlock()
    }

    func observe(_ request: RecognitionStudyPendingCaptureUploadStorePolicyRequest) {
        let operation: String
        let url: URL
        switch request {
        case .completeFileProtection(let value): operation = "set-file-protection"; url = value
        case .excludeFromBackup(let value): operation = "exclude-from-backup"; url = value
        case .synchronize(let value): operation = "synchronize"; url = value
        }
        let allowedBuckets: Set<String> = [
            "recognition-study-pending-capture-uploads-v1", "pending", "staging",
            "acknowledged", "quarantine", "withdrawal", "commit.json", "envelope.json",
            "trajectory.json", "upload-request.json", "intent.json", "acknowledgement.json"
        ]
        let bucket = allowedBuckets.contains(url.lastPathComponent)
            ? url.lastPathComponent : "account-or-capture-directory"
        lock.lock()
        fields["lastPolicyOperation"] = operation
        fields["lastPolicyBucket"] = bucket
        lock.unlock()
    }

    func observeFailure(_ error: Error) {
        let value = error as NSError
        lock.lock()
        fields["lastIOErrorDomain"] = String(value.domain.prefix(120))
        fields["lastIOErrorCode"] = value.code
        if let underlying = value.userInfo[NSUnderlyingErrorKey] as? NSError {
            fields["lastIOUnderlyingErrorDomain"] = String(underlying.domain.prefix(120))
            fields["lastIOUnderlyingErrorCode"] = underlying.code
        }
        lock.unlock()
    }

    func snapshot() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return fields
    }
}
#endif
