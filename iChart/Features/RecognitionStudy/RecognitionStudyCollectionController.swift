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

    init(
        configuration: RecognitionStudyCollectionConfiguration,
        auth: RecognitionStudyAccountSession,
        transport: any RecognitionStudyCaptureHTTPTransport = RecognitionStudyBoundedURLSessionTransport(),
        rootDirectoryProvider: ((UUID) throws -> URL)? = nil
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

    static func isolatedChordTickets(in payload: RecognitionStudyCaptureGrantPayload) -> [RecognitionStudyCaptureGrantPromptTicket] {
        // Preserve the service's original ticket objects and signed ordinals;
        // row and negative cards remain unused by this single-chord surface.
        payload.captureTickets.filter { $0.promptKind == .isolatedChord }
    }

    func refresh() async {
        guard beginOperation() else { return }
        defer { isBusy = false }
        do {
            // A failed token refresh can sign the old account out. A later,
            // independently verified sign-in may select a different account;
            // refresh must open that account's own queue before strict checks.
            guard let owner = auth.userID else { throw RecognitionStudyCollectionError.signInRequired }
            if accountID != owner {
                clearAccountState()
                let store = try await RecognitionStudyPendingCaptureUploadStore.open(
                    rootDirectory: rootDirectoryProvider(owner)
                )
                try requireCurrentAccount(owner)
                accountID = owner
                pendingStore = store
                uploader = RecognitionStudyCaptureUploadCoordinator(store: store, uploader: captureClient)
                withdrawer = RecognitionStudyConsentWithdrawalCoordinator(store: store, consentWithdrawer: consentClient)
            }
            guard let store = pendingStore else { throw RecognitionStudyCollectionError.signInRequired }
            let barrier = try await store.withdrawalBarrierState()
            if case .pending = barrier {
                isWithdrawn = true
                hasActiveConsent = false
                verifiedGrant = nil
                if let withdrawer {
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
            let response = try await consentClient.status(accessToken: currentToken(for: owner))
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            try await mirrorServerWithdrawal(response)
            await updatePendingCount()
            statusMessage = hasActiveConsent
                ? "Consent is active. Start a prompted writing pass, or retry pending uploads."
                : "Read the study information below. Participation is optional and starts only after your explicit choice."
        } catch {
            errorMessage = "The study could not refresh its account or consent status. Check your connection and try again."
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
        do {
            let owner = try requireSignedInAccount()
            guard !isWithdrawn else { throw RecognitionStudyCollectionError.withdrawalActive }
            let response = try await consentClient.status(accessToken: currentToken(for: owner))
            try requireCurrentAccount(owner)
            try applyConsentResponse(response)
            try await mirrorServerWithdrawal(response)
            guard hasActiveConsent, let consent else { throw RecognitionStudyCollectionError.consentRequired }
            let result = try await captureClient.requestGrant(
                clientRequestID: UUID(), accessToken: currentToken(for: owner),
                trustedPublicKeysByID: configuration.trustedPublicKeysByID,
                validationUnixSeconds: Int64(Date().timeIntervalSince1970),
                actualBundleIdentifier: Bundle.main.bundleIdentifier ?? "",
                actualBuildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            )
            try requireCurrentAccount(owner)
            let grant = result.verifiedGrant
            try Self.validateGrantConsent(grant.payload.consentBinding, consent: consent)
            guard grant.payload.captureTickets.contains(where: { $0.promptKind == .isolatedChord }) else {
                throw RecognitionStudyCollectionError.unsupportedPromptPlan
            }
            verifiedGrant = grant
            ticketIndex = 0
            submittedCount = 0
            statusMessage = "Write only the prompted chord. Confirm that you wrote it correctly before sending each sample."
        } catch {
            verifiedGrant = nil
            errorMessage = "A verified writing pass could not be started. Refresh your consent and connection, then try again."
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
        do {
            guard confirmedAsPrompted else { throw RecognitionStudyCollectionError.confirmPromptFirst }
            let owner = try requireSignedInAccount()
            guard !isWithdrawn, hasActiveConsent else { throw RecognitionStudyCollectionError.consentRequired }
            guard let grant = verifiedGrant, let ticket = currentTicket,
                  let store = pendingStore else { throw RecognitionStudyCollectionError.noCurrentPrompt }
            // Recheck expiry and the real installed identity before each new capture.
            let currentGrant = try RecognitionStudyVerifiedCaptureGrant.verify(
                grant.signedGrant, trustedPublicKeysByID: configuration.trustedPublicKeysByID,
                validationUnixSeconds: Int64(Date().timeIntervalSince1970),
                actualBundleIdentifier: Bundle.main.bundleIdentifier ?? "",
                actualBuildNumber: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            )
            let strokes = PencilKitInkAdapter.inkStrokes(from: drawing)
            guard strokes.contains(where: { !$0.points.isEmpty }) else { throw RecognitionStudyCollectionError.emptyDrawing }
            let packet = try ChordInkCanonicalTrajectoryPacket(strokes: strokes)
            let surface = try Self.surface(for: ticket, canvasSize: canvasSize, orientation: orientation)
            let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
            let envelope = try RecognitionStudyAuthorizedCaptureEnvelope(
                verifiedGrant: currentGrant, ticket: ticket,
                clientAppContext: Self.clientAppContext(), clientObservedSurface: surface,
                clientCapturedAtUnixMilliseconds: timestamp, packet: packet
            )
            let upload = try RecognitionStudyPreparedCaptureUpload(
                verifiedGrant: currentGrant, ticket: ticket, envelope: envelope, packet: packet
            )
            try requireCurrentAccount(owner)
            _ = try await store.enqueue(upload, enqueuedAtUnixMilliseconds: timestamp)
            durablyQueued = true
            // No UI advance or ink clearing happens before the protected commit.
            ticketIndex += 1
            submittedCount += 1
            await updatePendingCount()
            try await flush(for: owner)
            statusMessage = currentTicket == nil
                ? "Writing pass complete. The received and pending counts below show upload status."
                : "Sample received. Write the next prompted chord."
        } catch {
            errorMessage = durablyQueued
                ? "Your sample is saved in this account’s protected queue. Use Retry pending uploads when connected."
                : "The sample was not saved or sent. Check the prompt, confirm your writing, and try again."
            await updatePendingCount()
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
            try await flush(for: owner)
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

    private func flush(for owner: UUID) async throws {
        guard let uploader, let pendingStore else { throw RecognitionStudyCollectionError.signInRequired }
        let beforeCount = try await pendingStore.pendingUploads().count
        do {
            let result = try await uploader.flushPending(accessTokenProvider: tokenProvider(for: owner))
            try requireCurrentAccount(owner)
            receivedCount += result.acknowledgedReceipts.count
            pendingCount = result.remainingCaptureCount
        } catch {
            // An earlier item may have a valid committed receipt even when a
            // later item fails. Removal from this serial queue requires that
            // receipt; keep the visible count truthful for the partial pass.
            let afterCount = try await pendingStore.pendingUploads().count
            receivedCount += max(0, beforeCount - afterCount)
            pendingCount = afterCount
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
        guard let pendingStore else { pendingCount = 0; return }
        if let barrier = try? await pendingStore.withdrawalBarrierState() {
            switch barrier {
            case .pending, .acknowledged:
                // Installing either barrier has already purged raw queue data;
                // pendingUploads intentionally refuses reads behind a barrier.
                pendingCount = 0
                return
            case .none:
                break
            }
        }
        if let count = try? await pendingStore.pendingUploads().count { pendingCount = count }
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
#endif
