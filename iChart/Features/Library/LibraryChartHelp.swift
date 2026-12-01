import Foundation

extension IChartHelpArticleSection {
    static func chartLibrarySections(presentation: IChartPlanAccessPresentation) -> [Self] {
        [
            Self(
                id: "library-charts",
                title: "Create And Find Charts",
                systemImageName: "doc.text.magnifyingglass",
                body: "Start a blank chart or return to one you saved.",
                bullets: [
                    "In Charts, tap New Chart. Choose Simple Chord Sheet or Rhythm Section Sheet, complete setup, then tap Create Blank Page. Back changes the layout; Cancel leaves without creating a chart.",
                    "New charts have no barlines. Write & Render shows blue writing lanes; Rhythm Section Sheets also keep the staff visible. Write your chords and barlines in the lanes.",
                    "Search Charts filters titles as you type. Sort: Recent puts recently edited charts first; Sort: Name orders them by title. Clear search to see every chart again.",
                    "Tap a chart to open it. Collapsed, Quick, and Large change the library preview without changing your chart.",
                    "If New Chart is unavailable, read the message below it. Existing charts stay editable and exportable when a Basic creation limit is reached."
                ]
            ),
            Self(
                id: "library-chart-actions",
                title: "Rename, Copy, Or Delete Charts",
                systemImageName: "ellipsis.circle",
                body: "Open the three-dot Chart actions menu beside a saved chart.",
                bullets: [
                    "Choose Rename, enter the title, then tap Save. Cancel keeps the original title.",
                    "Duplicate creates a separate editable copy. It needs an available chart slot; the original chart stays unchanged.",
                    "Delete opens a confirmation before removing the chart. Deletion also removes its Project links and, when sync is available, its cloud backup. Exported PDFs stay in PDFs.",
                    "To delete several charts, tap Select, choose charts, then Delete and confirm. Select All and Delete apply only to the current search results; charts selected outside those results are kept. Done leaves selection mode."
                ]
            ),
            Self(
                id: "library-projects",
                title: "Projects And Variants",
                systemImageName: "folder",
                body: "Keep charts for the same song together without making extra copies.",
                bullets: [
                    "In Charts, choose Projects, then New Project. Enter a name and tap Create. Search Projects and Sort help you find a saved Project.",
                    "Add Existing links a saved chart to the Project. New Chart creates a chart in that Project. Tap any Project chart to edit or export it.",
                    "Open a Project chart's three-dot menu and choose Duplicate Variant to make a separate copy. Set its Variant Title and Instrument Transposition, then tap Create. This changes the copy's instrument view, not the original chart.",
                    "Remove From Project removes only that link. The Project's own three-dot menu contains Rename Project and Delete Project. Deleting a Project keeps its charts in Charts.",
                    presentation.isAccessChecking
                        ? presentation.projectReadOnlyMessage
                        : presentation.isFreeBeta
                            ? "Projects are included in free Pro. If you choose Basic, saved Projects become read-only; their charts stay editable and exportable. Rejoin Pro — Free in Settings to organize them again."
                            : "Project organization requires Pro. After Pro ends, saved Projects remain read-only and their charts stay editable and exportable."
                ]
            )
        ]
    }
}
