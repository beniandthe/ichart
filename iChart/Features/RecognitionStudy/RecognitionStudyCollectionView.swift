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
    @State private var passwordConfirmation = ""
    @State private var creatingAccount = false
    @State private var signingIn = false
    @State private var signInError: String?
    @State private var accountMessage: String?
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
    @State private var showAccountDeletion = false
    @State private var accountDeletionID: UUID?
    @State private var accountDeletionEmail = ""
    @State private var accountDeletionPassword = ""
    @State private var accountDeletionConfirmation = ""
    @State private var deletingAccount = false
    @State private var accountDeletionError: String?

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
                                .disabled(deletingAccount)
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
                                .disabled(controller.isBusy || deletingAccount)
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
                        email = ""
                        password = ""
                        passwordConfirmation = ""
                        creatingAccount = false
                        accountMessage = nil
                        signInError = nil
                        explicitAuthorization = false
                        confirmedAsPrompted = false
                        canvasCommand = RecognitionStudyCanvasCommand(.clear)
                        Task { await controller.signOut() }
                    }
                } message: {
                    Text("The current unsent drawing will be cleared. Finish sending your samples before handing this iPad to another writer. Pending samples stay protected for this account; sign in to the same account to retry them. Another account cannot send them.")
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
                .sheet(isPresented: $showAccountDeletion, onDismiss: clearAccountDeletionFields) {
                    accountDeletionSheet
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
            showAccountDeletion = false
            clearAccountDeletionFields()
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
            Text("Sharing this iPad? Each writer uses their own account and makes their own study choice. Finish sending your samples, then Sign Out before the next writer signs in.")
                .font(.footnote)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(creatingAccount ? "Create your own iChart account" : "Sign in with your iChart account")
                .font(.headline)
            Text(creatingAccount
                 ? "Each writer needs their own account. Use your own email and password. If email confirmation is required, follow the link, then return here to Sign In. Creating an account does not enroll you in the study."
                 : "Use an existing account, or choose Create Account if you do not have one. Signing in does not enroll you. Review the study information and make a separate choice before collection begins.")
                .font(.footnote)
            Picker("Account access", selection: $creatingAccount) {
                Text("Sign In").tag(false)
                Text("Create Account").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(signingIn || controller.isBusy)
            .accessibilityIdentifier("study-account-access-mode")
            .onChange(of: creatingAccount) { _, _ in
                password = ""
                passwordConfirmation = ""
                signInError = nil
            }
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .disabled(signingIn || controller.isBusy)
                .accessibilityIdentifier("study-sign-in-email")
            SecureField("Password", text: $password)
                .textContentType(creatingAccount ? .newPassword : .password)
                .textFieldStyle(.roundedBorder)
                .disabled(signingIn || controller.isBusy)
                .accessibilityIdentifier("study-sign-in-password")
            if creatingAccount {
                SecureField("Confirm password", text: $passwordConfirmation)
                    .textContentType(.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .disabled(signingIn || controller.isBusy)
                    .accessibilityIdentifier("study-create-account-password-confirmation")
                if !passwordConfirmation.isEmpty && passwordConfirmation != password {
                    Text("The passwords must match before you can create an account.")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
            Button {
                let submittedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                let submittedPassword = password
                let requestedCreation = creatingAccount
                password = ""
                passwordConfirmation = ""
                signingIn = true
                signInError = nil
                accountMessage = nil
                Task {
                    do {
                        if requestedCreation {
                            try await auth.createAccount(email: submittedEmail, password: submittedPassword)
                            creatingAccount = false
                            accountMessage = "If email confirmation is needed, check your email and follow the link, then return here to Sign In. If you already have an account, use Sign In. Account access does not accept the study consent."
                        } else {
                            try await auth.signIn(email: submittedEmail, password: submittedPassword)
                            await controller.refresh()
                        }
                    } catch {
                        signInError = requestedCreation
                            ? "The account request could not be completed. Check your email, password, and connection, then try again. If you already have an account, use Sign In."
                            : "Sign-in failed. Check your email, password, and connection, then try again."
                    }
                    signingIn = false
                }
            } label: {
                if signingIn { ProgressView(creatingAccount ? "Requesting account…" : "Signing in…") }
                else { Text(creatingAccount ? "Create Account" : "Sign In") }
            }
            .buttonStyle(.borderedProminent)
            .disabled(signingIn || controller.isBusy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty || (creatingAccount && passwordConfirmation != password))
            .accessibilityIdentifier(creatingAccount ? "study-create-account-submit" : "study-sign-in-submit")
            .accessibilityHint(creatingAccount
                ? "Requests your own account. Email confirmation and a separate sign-in may be required. This does not accept study consent."
                : "Signs in to your account. Study consent is a separate choice.")
            if let accountMessage {
                Text(accountMessage).font(.callout)
                    .accessibilityIdentifier("study-account-request-status")
            }
            if let signInError {
                Text(signInError).foregroundStyle(.red).font(.callout)
                    .accessibilityIdentifier("study-account-access-error")
            }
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
        Divider()
        Text("Account deletion is separate from withdrawing from the study. To delete your entire iChart account, first withdraw and wait for confirmation, or Refresh to verify that you never enrolled. Pending study samples must be confirmed empty.")
            .font(.footnote)
        Button("Delete iChart Account…", role: .destructive) {
            Task {
                await controller.refresh()
                guard controller.canRequestAccountDeletion, let owner = auth.userID,
                      let address = auth.userEmail else { return }
                accountDeletionID = owner
                accountDeletionEmail = address
                accountDeletionPassword = ""
                accountDeletionConfirmation = ""
                accountDeletionError = nil
                showAccountDeletion = true
            }
        }
        .disabled(!controller.canRequestAccountDeletion || deletingAccount)
        .accessibilityIdentifier("study-delete-account")
        .accessibilityHint("Deletes the entire iChart account and associated cloud data after a separate typed confirmation and password check. This is not study withdrawal.")
    }

    private var accountDeletionSheet: some View {
        NavigationStack {
            Form {
                Section("Delete your entire iChart account") {
                    Text("This permanently deletes your iChart account and its associated cloud data, not just handwriting study participation. It affects the same account used in the main iChart app. Local charts and files on other devices are separate. Apple subscriptions must be cancelled separately in Apple Settings.")
                    Text("Account: \(accountDeletionEmail)")
                        .font(.headline)
                    if let accountDeletionID {
                        Text("Account ID: \(accountDeletionID.uuidString.lowercased())")
                            .font(.caption.monospaced())
                    }
                }
                Section("Confirm your choice") {
                    SecureField("Current account password", text: $accountDeletionPassword)
                        .textContentType(.password)
                        .accessibilityIdentifier("study-delete-account-password")
                    Text("Type DELETE_MY_ICHART_ACCOUNT to confirm permanent account deletion.")
                        .font(.footnote)
                    TextField("DELETE_MY_ICHART_ACCOUNT", text: $accountDeletionConfirmation)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("study-delete-account-confirmation")
                }
                .disabled(deletingAccount)
                Section {
                    Button("Permanently Delete iChart Account", role: .destructive) {
                        let password = accountDeletionPassword
                        let confirmation = accountDeletionConfirmation
                        let expectedOwner = accountDeletionID
                        accountDeletionPassword = ""
                        deletingAccount = true
                        accountDeletionError = nil
                        Task {
                            await controller.refresh()
                            guard controller.canRequestAccountDeletion,
                                  let expectedOwner, auth.userID == expectedOwner else {
                                accountDeletionError = "Account deletion is not ready. Refresh and confirm the study is withdrawn or was never enrolled, with Pending: 0."
                                deletingAccount = false
                                return
                            }
                            do {
                                try await auth.deleteAccount(expectedUserID: expectedOwner, password: password, confirmation: confirmation)
                                email = ""
                                accountMessage = "Account deletion was confirmed. Apple subscriptions must be cancelled separately in Apple Settings."
                                showAccountDeletion = false
                            } catch {
                                accountDeletionError = "Account deletion was not confirmed. Check the current account password and connection, then try again."
                            }
                            deletingAccount = false
                        }
                    }
                    .disabled(deletingAccount || accountDeletionPassword.isEmpty || accountDeletionConfirmation != "DELETE_MY_ICHART_ACCOUNT")
                    .accessibilityIdentifier("study-delete-account-submit")
                    if deletingAccount { ProgressView("Confirming account deletion…") }
                    if let accountDeletionError {
                        Text(accountDeletionError).foregroundStyle(.red)
                            .accessibilityIdentifier("study-delete-account-error")
                    }
                }
            }
            .navigationTitle("Delete Account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAccountDeletion = false }
                        .disabled(deletingAccount)
                }
            }
            .interactiveDismissDisabled(deletingAccount)
        }
    }

    private func clearAccountDeletionFields() {
        accountDeletionID = nil
        accountDeletionEmail = ""
        accountDeletionPassword = ""
        accountDeletionConfirmation = ""
        accountDeletionError = nil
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
            Text("The project owner reviews and labels the cards you submit for offline development and training. Creating an account or signing in does not enable the study; read the information below and make your own choice.")
                .font(.callout)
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
