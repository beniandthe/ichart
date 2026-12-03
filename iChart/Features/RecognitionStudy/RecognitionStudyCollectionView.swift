#if canImport(PencilKit) && canImport(UIKit)
import PencilKit
import SwiftUI

/// A separate, explicitly enrolled study flow. Saved charts, Free Ink and the
/// retained local engineering sessions are never read by this screen.
struct RecognitionStudyCollectionView: View {
    @StateObject private var controller: RecognitionStudyCollectionController
    @ObservedObject private var auth: RecognitionStudyAccountSession
    @State private var email = ""
    @State private var password = ""
    @State private var signingIn = false
    @State private var signInError: String?
    @State private var explicitAuthorization = false
    @State private var confirmedAsPrompted = false
    @State private var drawing = PKDrawing()
    @State private var canvasSize = CGSize(width: 1, height: 1)
    @State private var viewportSize = CGSize(width: 1, height: 1)
    @State private var canvasCommand: RecognitionStudyCanvasCommand?
    @State private var canUndo = false
    @State private var showWithdrawalConfirmation = false
    @State private var showSignOutConfirmation = false
    @State private var showDeletePendingConfirmation = false
    @State private var showNewPassConfirmation = false

    init(
        configuration: RecognitionStudyCollectionConfiguration,
        auth: RecognitionStudyAccountSession
    ) {
        _auth = ObservedObject(wrappedValue: auth)
        _controller = StateObject(wrappedValue: RecognitionStudyCollectionController(configuration: configuration, auth: auth))
    }

    var body: some View {
        GeometryReader { geometry in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        introduction
                        if auth.isSignedIn {
                            signedInContent
                        } else {
                            signInForm
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 900)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .navigationTitle("Handwriting Study")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if auth.isSignedIn {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Sign Out") { showSignOutConfirmation = true }
                                .disabled(controller.isBusy)
                        }
                    }
                }
                .confirmationDialog("Withdraw from the handwriting study?", isPresented: $showWithdrawalConfirmation, titleVisibility: .visible) {
                    Button("Withdraw & Delete Pending Samples", role: .destructive) {
                        explicitAuthorization = false
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.clear)
                        Task { await controller.withdraw() }
                    }
                } message: {
                    Text("This stops collection, deletes pending study samples on this iPad, and requests server withdrawal. The study policy explains retention and previously exported copies or trained models.")
                }
                .confirmationDialog("Sign out of the study?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) {
                        password = ""
                        explicitAuthorization = false
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.clear)
                        Task { await controller.signOut() }
                    }
                } message: {
                    Text("Pending samples stay protected for this account. Sign in to the same account to retry them; another account cannot send them.")
                }
                .confirmationDialog("Delete pending samples from this iPad?", isPresented: $showDeletePendingConfirmation, titleVisibility: .visible) {
                    Button("Delete Pending Samples", role: .destructive) {
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.clear)
                        Task { await controller.deletePendingSamples() }
                    }
                } message: {
                    Text("This permanently removes queued sample bytes from this iPad and ends this writing pass. Some samples may already have reached the server even if their receipt was interrupted. This does not delete server samples or withdraw consent. You can start a fresh pass afterward.")
                }
                .confirmationDialog("Start a new writing pass?", isPresented: $showNewPassConfirmation, titleVisibility: .visible) {
                    Button("Discard Current Drawing & Start New Pass") {
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.reset)
                        Task { await controller.startWritingPass() }
                    }
                } message: {
                    Text("The current unsent drawing will be cleared. Samples already saved in the protected queue are preserved for retry. A new pass requests a fresh signed authorization.")
                }
            }
            .onAppear { viewportSize = geometry.size }
            .onChange(of: geometry.size) { _, value in viewportSize = value }
        }
        .task {
            if auth.isSignedIn { await controller.refresh() }
        }
        .onChange(of: controller.currentTicket?.captureAuthorizationID.rawValue) { _, _ in
            confirmedAsPrompted = false
            canvasCommand = RecognitionStudyCanvasCommand(.reset)
        }
        .onChange(of: auth.userID) { _, _ in
            explicitAuthorization = false
            confirmedAsPrompted = false
            canvasCommand = RecognitionStudyCanvasCommand(.reset)
        }
        .onChange(of: controller.policy?.presentationSHA256.rawValue) { _, _ in
            explicitAuthorization = false
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Help improve handwriting recognition")
                .font(.title2.bold())
            Text("Optional prompted chord cards only. This study sends the stroke trajectories you explicitly submit for recognition research. It does not read your saved charts, Free Ink, or earlier engineering captures.")
                .font(.callout)
            Label("Write one prompted chord, check it, then send it. Clear and rewrite any mistaken or ambiguous writing.", systemImage: "pencil.tip")
                .font(.callout)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sign in with your existing iChart account")
                .font(.headline)
            Text("Signing in does not enroll you. You will review the study information and make a separate choice before collection begins.")
                .font(.footnote)
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("study-sign-in-email")
            SecureField("Password", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("study-sign-in-password")
            Button {
                let submittedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                let submittedPassword = password
                password = ""
                signingIn = true
                signInError = nil
                Task {
                    do {
                        try await auth.signIn(email: submittedEmail, password: submittedPassword)
                        await controller.refresh()
                    } catch {
                        signInError = "Sign-in failed. Check your email, password, and connection, then try again."
                    }
                    signingIn = false
                }
            } label: {
                if signingIn { ProgressView("Signing in…") }
                else { Text("Sign In") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(signingIn || controller.isBusy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            if let signInError { Text(signInError).foregroundStyle(.red).font(.callout) }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var signedInContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let address = auth.userEmail { Text("Signed in as \(address)").font(.footnote) }
            Text(controller.statusMessage).font(.callout)
            if let error = controller.errorMessage {
                Text(error).font(.callout).foregroundStyle(.red).accessibilityIdentifier("study-status-error")
            }
            if controller.isBusy { ProgressView("Updating study…") }
            HStack(spacing: 16) {
                Text("Received this visit: \(controller.receivedCount)")
                Text(controller.pendingCountIsKnown ? "Pending: \(controller.pendingCount)" : "Pending: unavailable")
            }
            .font(.footnote.monospacedDigit())
            .accessibilityElement(children: .combine)
            if let diagnostic = controller.lastCaptureDiagnostic {
                Text("Capture check: \(diagnostic)")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("study-capture-diagnostic")
            }
            ViewThatFits(in: .horizontal) {
                HStack { refreshButton; retryButton }
                VStack(alignment: .leading) { refreshButton; retryButton }
            }
            if controller.pendingCount > 0 {
                Button("Delete Pending Samples", role: .destructive) { showDeletePendingConfirmation = true }
                    .disabled(controller.isBusy)
            }
        }
        if controller.isWithdrawn {
            Text("Participation is stopped for this account on this installation. Refresh completes any outstanding withdrawal request. This screen does not automatically enroll you again.")
                .font(.callout)
            if controller.consent?.status == .active {
                Button("Retry Withdrawal") { Task { await controller.withdraw() } }
                    .buttonStyle(.bordered).disabled(controller.isBusy)
            }
        } else if controller.hasActiveConsent {
            if let ticket = controller.currentTicket {
                TimelineView(.periodic(from: .now, by: 1)) { _ in writingCard(ticket) }
            }
            else {
                Button(controller.verifiedGrant == nil ? "Start writing pass" : "Start another writing pass") {
                    Task { await controller.startWritingPass() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.isBusy)
            }
            Button("Withdraw & Delete Study Data", role: .destructive) { showWithdrawalConfirmation = true }
                .disabled(controller.isBusy)
                .accessibilityHint("Stops capture and requests withdrawal according to the study policy.")
        } else if controller.policy != nil {
            consentCard
        }
        if !controller.isWithdrawn && !controller.hasActiveConsent && controller.consent?.status == .active {
            Button("Withdraw & Delete Study Data", role: .destructive) { showWithdrawalConfirmation = true }
                .disabled(controller.isBusy)
        }
    }

    private var refreshButton: some View {
        Button("Refresh") { Task { await controller.refresh() } }
            .buttonStyle(.bordered).disabled(controller.isBusy)
    }

    private var retryButton: some View {
        Button("Retry pending uploads") { Task { await controller.retryPendingUploads() } }
            .buttonStyle(.bordered)
            .disabled(controller.isBusy || controller.pendingCount == 0 || !controller.hasActiveConsent || controller.isWithdrawn)
    }

    private var consentCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Study information and consent").font(.headline)
            Text(controller.configuration.consentText)
                .font(.body)
                .textSelection(.enabled)
                .accessibilityIdentifier("study-consent-text")
            Toggle("I authorize donating the raw stroke trajectories I submit in this study for the uses described above.", isOn: $explicitAuthorization)
                .accessibilityIdentifier("study-explicit-consent")
            Button("Accept & Enable Study") {
                Task { await controller.acceptConsent(explicitAuthorization: explicitAuthorization) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!explicitAuthorization || controller.isBusy)
            Text("You can decline by signing out. Your normal iChart account and charts are unaffected.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private func writingCard(_ ticket: RecognitionStudyCaptureGrantPromptTicket) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Chord card \(controller.ticketIndex + 1) of \(controller.totalTickets)")
                .font(.headline)
            if let expiresAt = controller.grantExpiresAt {
                Text("This pass expires at \(expiresAt.formatted(date: .omitted, time: .shortened)).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if controller.grantIsExpired {
                Text("This writing pass has expired. Start a new pass to keep writing. Your queued samples remain saved for retry.")
                    .font(.callout).foregroundStyle(.red)
            }
            Button("Start New Writing Pass") { showNewPassConfirmation = true }
                .buttonStyle(.bordered).disabled(controller.isBusy)
            Text(ticket.displayText.rawValue)
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Write chord \(ticket.displayText.rawValue)")
            Text(instruction(for: ticket)).font(.callout)
            Text("Use Apple Pencil. This card requires \(ticket.requestedOrientation.rawValue) orientation before sending. Your drawing stays on the pad when you rotate.")
                .font(.footnote).foregroundStyle(.secondary)
            if observedOrientation.rawValue != ticket.requestedOrientation.rawValue {
                Label("Rotate your iPad to \(ticket.requestedOrientation.rawValue) to send this sample. Your drawing will stay here.", systemImage: "rotate.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("study-required-orientation")
            }
            GeometryReader { geometry in
                ZStack {
                    Color(uiColor: .systemBackground)
                    if ticket.presentedChartStyle.rawValue == "rhythm-section-sheet" {
                        VStack(spacing: 12) {
                            ForEach(0..<5, id: \.self) { _ in Rectangle().fill(Color.secondary.opacity(0.18)).frame(height: 1) }
                        }.padding(.horizontal, 20).allowsHitTesting(false)
                    }
                    RecognitionStudyCanvasView(
                        drawing: $drawing, canUndo: $canUndo,
                        command: canvasCommand, isDrawingEnabled: controller.canCapture
                    )
                }
                .onAppear { canvasSize = geometry.size }
                .onChange(of: geometry.size) { _, value in canvasSize = value }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.4)))
            .accessibilityLabel("Prompted chord writing pad")
            HStack {
                Button("Undo") { confirmedAsPrompted = false; canvasCommand = RecognitionStudyCanvasCommand(.undo) }
                    .disabled(!canUndo || controller.isBusy)
                Button("Clear & Rewrite", role: .destructive) {
                    confirmedAsPrompted = false
                    canvasCommand = RecognitionStudyCanvasCommand(.clear)
                }.disabled(drawing.strokes.isEmpty || controller.isBusy)
            }.buttonStyle(.bordered)
            Toggle("I checked my writing: it matches the prompted chord exactly.", isOn: $confirmedAsPrompted)
                .disabled(drawing.strokes.isEmpty || controller.isBusy)
                .accessibilityIdentifier("study-confirm-prompt")
            Button("Send Sample & Continue") {
                let snapshot = drawing
                let submittedSize = canvasSize
                let confirmed = confirmedAsPrompted
                let orientation = observedOrientation
                Task {
                    if await controller.submit(drawing: snapshot, canvasSize: submittedSize, orientation: orientation, confirmedAsPrompted: confirmed) {
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.reset)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!controller.canSubmit(orientation: observedOrientation) || drawing.strokes.isEmpty || !confirmedAsPrompted)
            Text("Received means the server returned a verified receipt. A pending sample is saved only on this iPad until a retry succeeds. Chord cards are self-reported examples, not independently verified training labels.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: drawing) { _, _ in confirmedAsPrompted = false }
    }

    private func instruction(for ticket: RecognitionStudyCaptureGrantPromptTicket) -> String {
        let pace: String = switch ticket.presentedPace.rawValue {
        case "fast": "quickly, as if charting live"
        case "careful": "carefully"
        default: "at your natural speed"
        }
        let size: String = switch ticket.presentedSize.rawValue {
        case "small": "small"
        case "large": "large"
        default: "at your normal size"
        }
        let construction: String = switch ticket.presentedConstruction.rawValue {
        case "root-first": "Start with the root."
        case "modifier-first": "Start with the modifier."
        default: "Use your natural stroke order; retracing is okay."
        }
        return "Write \(pace), \(size). \(construction)"
    }

    private var observedOrientation: RecognitionStudyObservedOrientation {
        viewportSize.width > viewportSize.height ? .landscape : .portrait
    }
}
#endif
