import Foundation

extension IChartHelpArticleSection {
    static func operationalSections(presentation: IChartPlanAccessPresentation) -> [Self] {
        let planSection: Self
        if presentation.isAccessChecking {
            planSection = Self(
                id: "account-plan", title: "Check Plan Access", systemImageName: "arrow.clockwise",
                body: presentation.checkingMessage,
                bullets: [
                    "Open Settings → Plan. Reconnect, then tap Retry Access Check.",
                    "Use Restore Purchases for an existing Apple purchase, or Manage Subscription to open Apple's billing controls.",
                    "Keep using your saved charts, PDFs, and local setlists while the check finishes."
                ])
        } else if presentation.isFreeBeta {
            planSection = Self(
                id: "account-plan", title: "Choose Basic or Free Pro", systemImageName: "star.circle",
                body: "Open Settings → Plan to check your access or change your free Pro choice.",
                bullets: [
                    "Sign in to a verified account in Settings → Account to use free Pro.",
                    "To choose Basic, tap Leave Pro — Use Basic, then Use Basic. Choose Keep Free Pro to cancel.",
                    "On Basic, tap Rejoin Pro — Free to return to free Pro. Basic allows creation and duplication up to \(AppEntitlements.recommendedBasicChartLimit) local charts. Saved charts remain editable.",
                    "Use Manage My Subscription for existing Apple billing, or Restore Purchase History to refresh an existing Apple purchase."
                ])
        } else {
            planSection = Self(
                id: "account-plan", title: "Check Pro and Apple Purchases", systemImageName: "star.circle",
                body: "Open Settings → Plan to see your current access and available Pro plans.",
                bullets: [
                    "Choose a displayed plan or offer and review Apple's confirmation before subscribing.",
                    "Tap Restore Purchases to reconnect an existing Apple purchase. Read the resulting status before trying again.",
                    "Tap Manage Subscription to open Apple's subscription controls.",
                    "Basic allows creation and duplication up to \(AppEntitlements.recommendedBasicChartLimit) local charts. You can still open, edit, and export every saved chart, and read saved PDFs and local setlists."
                ])
        }

        let forumAccessInstruction: String
        let cloudAccessInstruction: String
        if presentation.isAccessChecking {
            forumAccessInstruction = "If plan access is being checked, open Settings → Plan and tap Retry Access Check after reconnecting."
            cloudAccessInstruction = "If access is being checked, open Settings → Plan and tap Retry Access Check after reconnecting."
        } else if presentation.isFreeBeta {
            forumAccessInstruction = "Sign in to a verified account. If Forums requires Pro, choose Open Plan Settings, then Rejoin Pro — Free."
            cloudAccessInstruction = "Sign in to a verified account. If cloud backup requires Pro, open Settings → Plan and choose Rejoin Pro — Free."
        } else {
            forumAccessInstruction = "Sign in to a verified account to browse and read. Use View Pro Options for new PDF downloads, publishing, votes, and comments."
            cloudAccessInstruction = "Sign in to a verified account with active Pro. Use Settings → Plan to restore an existing purchase or check Pro options."
        }

        return [
            Self(
                id: "account-sign-in", title: "Sign In or Create an Account", systemImageName: "person.crop.circle",
                body: "Open Settings → Account to sign in, create an account, or check your account status.",
                bullets: [
                    "Choose Sign In, enter your email and password, then tap Sign In.",
                    "For a new account, choose Create Account. Enter your first name, last name, email, and a password with at least 8 characters, then tap Create Account.",
                    "Open the verification email on this iPad. Tap Verify iChart Account, then Return to iChart on the browser page.",
                    "If no email arrives after a few minutes, tap Email Didn't Arrive?, then Send Replacement Email. If you already verified, tap Already Verified? Sign In.",
                    "Choose Keyboard to type. Choose Scribble, then tap the field with Apple Pencil before writing. Password fields use the keyboard."
                ]),
            Self(
                id: "account-recovery", title: "Recover or Refresh an Account", systemImageName: "lock.rotation",
                body: "Use Settings → Account when you need a password reset or an account connection check.",
                bullets: [
                    "To reset a password, choose Sign In, enter the account email, then tap Reset Password. Open the reset email on this iPad and return to iChart.",
                    "In the recovery form, enter a new password with at least 8 characters, then tap Save Password.",
                    "If Account says Offline, reconnect and tap Reconnect. When signed in, use Refresh to check the account again.",
                    "If Complete Account Identity appears, enter your first and last name, then tap Save Account Name. Contact support to change an existing account name or email.",
                    "Sign Out ends the current account session. Delete Account opens a separate confirmation for permanently removing the account and server data. Apple billing is managed through Settings → Plan."
                ]),
            planSection,
            Self(
                id: "account-chart-backup", title: "Back Up and Restore Charts", systemImageName: "icloud.and.arrow.up",
                body: "Open Settings → Cloud Backup to send local charts to your account or bring cloud charts onto this iPad.",
                bullets: [
                    cloudAccessInstruction,
                    "Tap Back Up Now to include this iPad's local charts in cloud backup. Later saved changes to included charts can back up automatically while connected.",
                    "Tap Restore Charts from Cloud when you want this account's cloud charts added here. Read the result and chart count after it finishes.",
                    "If backup fails, read the message and tap Try Again after fixing the connection or account problem. For a failed restore, tap Retry Restore.",
                    "If Restore not applied appears, the local library changed during the download. Finish your edits, then tap Restore Charts from Cloud again."
                ]),
            Self(
                id: "forum-find", title: "Find and Read Forum Charts", systemImageName: "bubble.left.and.bubble.right",
                body: "Open Forums to browse chart PDFs and discussions shared by musicians.",
                bullets: [
                    forumAccessInstruction,
                    "Enter a song, artist, arranger, or tag in the search field, then tap Search. Tap Load More for further matches.",
                    "Edit the search text and tap Search again to submit a different search. Clear the field to return to browsing.",
                    "Open a chart to read its details, discussion, and the explanations beside its author's badges.",
                    "If the list cannot load, reconnect and tap Retry. If search is unavailable, clear the field to browse or retry the search later."
                ]),
            Self(
                id: "forum-publish", title: "Submit a Chart to Forums", systemImageName: "paperplane",
                body: "Start with a local iChart chart and check its instrument view before submitting a PDF snapshot.",
                bullets: [
                    "In Forums, choose Submit To Forum and select a local chart. You can also open a chart's three-dot menu in Charts and choose Share To Forum.",
                    "Enter Song Title, Artist, and Arranger Credit. Add optional tags or notes, then tap Submit. Cancel returns without submitting.",
                    "Check Forum Uploads for progress. If the upload fails, read its message and tap Retry when available.",
                    "During submission or validation, Withdraw cancels the submission when that action is shown. A completed row's X dismisses it from Forum Uploads.",
                    "For your own chart, open its details and choose Withdraw Submission while pending, or Remove From Forums after publication."
                ]),
            Self(
                id: "forum-save", title: "Save and Share a Forum PDF", systemImageName: "arrow.down.doc",
                body: "Open a forum chart to save its PDF for offline reading.",
                bullets: [
                    "Tap Save PDF & Open to save the download in PDFs and open the reading copy. New downloads require Pro and a connection.",
                    "If the copy is already saved, tap Open Saved PDF to read it without downloading again.",
                    "In the PDF preview, use Share to send a copy or Add to Setlist to place it in a setlist.",
                    "The PDF keeps the publisher's instrument view and transposition. Instrument view unknown means the older upload lacks reliable view details.",
                    "If download or storage fails, read the message, fix the connection or storage problem, then tap Save PDF & Open again."
                ]),
            Self(
                id: "forum-discussion", title: "Vote and Join a Discussion", systemImageName: "text.bubble",
                body: "Open a chart's details to read Discussion. Pro adds voting and posting comments.",
                bullets: [
                    "Tap Upvote or Downvote to set your vote. Choose the other button to change your vote.",
                    "Enter a comment in Add a comment, then tap the upward arrow labeled Post comment.",
                    "If posting fails, your draft stays in the discussion. Read the message and tap Post comment to try again.",
                    "Tap Load Earlier Comments to add older messages above those already shown. If loading fails, tap it again.",
                    "A pending, hidden, or removed chart can have its discussion and voting closed. Read the status shown above the actions."
                ]),
            Self(
                id: "forum-safety", title: "Report or Block a Contributor", systemImageName: "flag",
                body: "Use the safety menus beside a chart or comment when you need to report a concern or hide a contributor.",
                bullets: [
                    "On a chart's details, open Safety and choose the reason for your report.",
                    "For a comment, tap its flag, labeled Comment safety options, and choose the report reason.",
                    "Choose Block Contributor from Safety, or Block Commenter from a comment's flag menu. Tap Block in the confirmation to hide that account's posts and comments.",
                    "Reporting and blocking are available while browsing with a verified account. Read the status message to check whether the action completed."
                ])
        ]
    }
}
