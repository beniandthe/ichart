import Foundation

extension IChartHelpArticleSection {
    static func operationalSections(presentation: IChartPlanAccessPresentation) -> [Self] {
        let planSection: Self
        if presentation.isAccessChecking {
            planSection = Self(
                id: "account-plan", title: "Check Plan Access", systemImageName: "arrow.clockwise",
                body: presentation.checkingMessage,
                bullets: [
                    "Reconnect to the internet, then open Settings → Plan and tap Retry Access Check.",
                    "Tap Restore Purchases for a previous Apple purchase, or Manage Subscription to manage billing with Apple."
                ])
        } else if presentation.isFreeBeta {
            planSection = Self(
                id: "account-plan", title: "Choose Basic or Free Pro", systemImageName: "star.circle",
                bullets: [
                    "To use free Pro, sign in with a verified account in Settings → Account.",
                    "Open Settings → Plan to check access or change your plan.",
                    "To choose Basic, tap Leave Pro — Use Basic, then Use Basic. Choose Keep Free Pro to cancel.",
                    "On Basic, tap Rejoin Pro — Free to return to free Pro.",
                    "On Basic, you can create or duplicate up to \(AppEntitlements.recommendedBasicChartLimit) local charts. Saved charts remain editable.",
                    "Tap Manage My Subscription for Apple billing or Restore Purchase History to find a previous purchase."
                ])
        } else {
            planSection = Self(
                id: "account-plan", title: "Check Pro and Apple Purchases", systemImageName: "star.circle",
                bullets: [
                    "Open Settings → Plan to see your plan and Pro options.",
                    "Choose a plan or offer and review Apple’s confirmation before subscribing.",
                    "If you’ve already subscribed through Apple, tap Restore Purchases.",
                    "Tap Manage Subscription to manage billing with Apple.",
                    "On Basic, you can create or duplicate up to \(AppEntitlements.recommendedBasicChartLimit) local charts.",
                    "You can open, edit, and export every saved chart and read saved PDFs and setlists."
                ])
        }

        let forumAccessInstruction: String
        let cloudAccessInstruction: String
        if presentation.isAccessChecking {
            forumAccessInstruction = "Reconnect to the internet, then open Settings → Plan and tap Retry Access Check."
            cloudAccessInstruction = "Reconnect to the internet, then open Settings → Plan and tap Retry Access Check."
        } else if presentation.isFreeBeta {
            forumAccessInstruction = "Sign in with a verified account. To rejoin free Pro, tap Open Plan Settings → Rejoin Pro — Free."
            cloudAccessInstruction = "Sign in with a verified account. To rejoin free Pro, open Settings → Plan and choose Rejoin Pro — Free."
        } else {
            forumAccessInstruction = "Sign in with a verified account to browse. Tap View Pro Options to download PDFs, publish charts, vote or comment."
            cloudAccessInstruction = "Cloud backup requires Pro. Sign in with a verified account. To restore a purchase, open Settings → Plan."
        }

        return [
            Self(
                id: "account-sign-in", title: "Sign In or Create an Account", systemImageName: "person.crop.circle",
                bullets: [
                    "Open Settings → Account. Choose Sign In, enter your email and password, then tap Sign In.",
                    "For a new account, choose Create Account and enter your first name, last name and email.",
                    "Choose a password with at least 8 characters, then tap Create Account.",
                    "Open the verification email on this iPad. Tap Verify iChart Account, then Return to iChart.",
                    "If the email hasn’t arrived after a few minutes, tap Email Didn't Arrive?, then Send Replacement Email.",
                    "If you’ve verified your email, tap Already Verified? Sign In."
                ]),
            Self(
                id: "account-recovery", title: "Recover or Refresh an Account", systemImageName: "lock.rotation",
                bullets: [
                    "In Settings → Account, choose Sign In, enter your email, then tap Reset Password.",
                    "Open the link in the reset email on this iPad and return to iChart.",
                    "Enter a new password with at least 8 characters, then tap Save Password.",
                    "If Account says Offline, connect to the internet and tap Reconnect. Once signed in, tap Refresh to check your account.",
                    "If you see Complete Account Identity, enter your first and last name, then tap Save Account Name.",
                    "To change your name or email, contact support.",
                    "To switch accounts, tap Sign Out.",
                    "Confirming Delete Account permanently removes your account and its data from iChart’s servers.",
                    "Deleting your account does not cancel an Apple subscription. Manage it in Settings → Plan."
                ]),
            planSection,
            Self(
                id: "account-chart-backup", title: "Back Up and Restore Charts", systemImageName: "icloud.and.arrow.up",
                bullets: [
                    cloudAccessInstruction,
                    "Open Settings → Cloud Backup and tap Back Up Now to back up charts on this iPad.",
                    "After the first backup, iChart can back up saved edits automatically while you’re online.",
                    "Tap Restore Charts from Cloud to add the charts from your account to this iPad.",
                    "If a backup fails, check your connection and account, then tap Try Again. For a failed restore, tap Retry Restore.",
                    "If you see Restore not applied, finish your edits and tap Restore Charts from Cloud again."
                ]),
            Self(
                id: "forum-find", title: "Find and Read Forum Charts", systemImageName: "bubble.left.and.bubble.right",
                bullets: [
                    forumAccessInstruction,
                    "In Forums, enter a song, artist, arranger or tag and tap Search. Tap Load More to see other matches.",
                    "Clear the search to browse all charts.",
                    "Tap a chart for details, comments and the author’s badges.",
                    "If the list won’t load, reconnect and tap Retry. If search is unavailable, clear the field to browse."
                ]),
            Self(
                id: "forum-publish", title: "Submit a Chart to Forums", systemImageName: "paperplane",
                bullets: [
                    "Check your chart’s instrument view before sharing its PDF.",
                    "In Forums, tap Submit To Forum and choose a chart.",
                    "You can also tap the three dots beside a chart in Charts and choose Share To Forum.",
                    "Enter Song Title, Artist and Arranger Credit. Add optional tags or notes, then tap Submit.",
                    "Open Forum Uploads to check progress. If an upload fails, tap Retry when available.",
                    "Tap Withdraw to stop a pending upload. Tap X to dismiss a completed upload.",
                    "In your chart’s details, choose Withdraw Submission for a pending chart or Remove From Forums for a published chart."
                ]),
            Self(
                id: "forum-save", title: "Save and Share a Forum PDF", systemImageName: "arrow.down.doc",
                bullets: [
                    "Open a forum chart and tap Save PDF & Open to save a copy in PDFs for offline reading.",
                    "New downloads require Pro and an internet connection.",
                    "To read a copy you’ve downloaded, tap Open Saved PDF.",
                    "In the PDF preview, tap Share to send a copy or Add to Setlist to add the song to a setlist.",
                    "The PDF uses the publisher’s transposition. If you see Instrument view unknown, check the key before playing.",
                    "If a download fails, check your connection and available storage, then tap Save PDF & Open again."
                ]),
            Self(
                id: "forum-discussion", title: "Vote and Join a Discussion", systemImageName: "text.bubble",
                bullets: [
                    "Open a chart’s details to read Discussion. Pro lets you vote and comment.",
                    "Tap Upvote or Downvote. To change your vote, tap the other button.",
                    "Write in Add a comment, then tap the up arrow (Post comment).",
                    "If posting fails, tap Post comment to try again.",
                    "Tap Load Earlier Comments to read older messages.",
                    "Voting and comments may be closed for pending, hidden or removed charts."
                ]),
            Self(
                id: "forum-safety", title: "Report or Block a Contributor", systemImageName: "flag",
                bullets: [
                    "Sign in with a verified account to report a concern or block someone.",
                    "To report a chart, open Safety in the chart’s details and choose a reason.",
                    "To report a comment, tap its flag (Comment safety options) and choose a reason.",
                    "Choose Block Contributor from Safety or Block Commenter from a comment’s flag menu.",
                    "Tap Block to hide that account’s posts and comments."
                ])
        ]
    }
}
