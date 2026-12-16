import Foundation

extension IChartHelpArticleSection {
    static func chartLibrarySections(presentation: IChartPlanAccessPresentation) -> [Self] {
        [
            Self(
                id: "library-charts",
                title: "Create And Find Charts",
                systemImageName: "doc.text.magnifyingglass",
                bullets: [
                    "In Charts, tap New Chart. Choose Simple Chord Sheet for a chord chart or Rhythm Section Sheet to include a staff.",
                    "Choose your settings, then tap Create Blank Page. Tap Back to choose a different sheet.",
                    "In Write & Render, write chords and draw barlines in the blue lanes.",
                    "Type a title in Search Charts. Tap a chart to open it.",
                    "Sort by Recent to see your latest edits first, or by Name for alphabetical order.",
                    "Choose Collapsed, Quick, or Large to change the size of the chart previews.",
                    "If you reach the Basic chart limit, you can still edit and export your charts."
                ]
            ),
            Self(
                id: "library-chart-actions",
                title: "Rename, Copy, Or Delete Charts",
                systemImageName: "ellipsis.circle",
                bullets: [
                    "In Charts, tap the three dots beside a chart.",
                    "Choose Rename, enter a title, then tap Save.",
                    "Choose Duplicate to make an editable copy. Each copy counts toward your chart limit.",
                    "Choose Delete and confirm to remove the chart from Charts and its Projects.",
                    "When you sync, the cloud backup is deleted too. Exported PDFs stay in PDFs.",
                    "To delete several charts, tap Select, choose the charts, then tap Delete and confirm.",
                    "During a search, Select All and Delete apply only to the results you see.",
                    "Tap Done to finish selecting charts."
                ]
            ),
            Self(
                id: "library-projects",
                title: "Projects And Variants",
                systemImageName: "folder",
                bullets: [
                    "In Charts, tap Projects → New Project. Enter a name and tap Create.",
                    "Use Search Projects or Sort to find a Project.",
                    "Open a Project and tap Add Existing to link a chart, or New Chart to start one.",
                    "To make a part for another instrument, tap the three dots beside a chart in the Project and choose Duplicate Variant.",
                    "Enter a Variant Title, choose the Instrument Transposition, then tap Create.",
                    "Choose Remove From Project to unlink a chart.",
                    "Tap the three dots beside a Project to choose Rename Project or Delete Project. Deleting a Project keeps its charts in Charts.",
                    presentation.isAccessChecking
                        ? presentation.projectReadOnlyMessage
                        : presentation.isFreeBeta
                            ? "On Basic, you can view Projects and edit or export their charts. To organize Projects, choose Rejoin Pro — Free in Settings → Plan."
                            : "Use Pro to organize Projects. On Basic, you can view saved Projects and edit or export their charts."
                ]
            )
        ]
    }
}
