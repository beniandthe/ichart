import Foundation

extension IChartHelpArticleSection {
    static let settingsAndRecoverySections: [Self] = [
        Self(id: "settings-display", title: "App Display and Writing Settings", systemImageName: "gearshape",
             body: "App settings and chart appearance have separate controls.", bullets: [
                "Use the sun and moon buttons in the library sidebar for Light or Dark display. This changes the app and PDF reader display, not the contents of saved PDFs.",
                "Basic includes the Chart Pen. With Pro, open Settings → Pen Settings. Write a chord on the practice staff, then compare Natural and Small writing under Line presets. Try Long lines for quick sweeps. Slide Stabilization right to reduce wiggles and straighten curves. Tap Done to use that pen for new Free Ink strokes only.",
                "Open Settings → Chord Recognition → Rendering for Automatic or Manual. You can also change the mode beside the pen and eraser in Write & Render. The choice applies when you open other charts.",
                "For a chart's page style, fonts, notation size and weight, measure numbers or System Spacing, open that chart and tap its title to open Chart Settings. Export PDF again to include those changes.",
                "In Sheet Style, Basic includes Real Book and White for Simple Chord Sheets, and White for Rhythm Section Sheets. Tap a locked style to see Pro options. Saved charts keep their backgrounds.",
                "Chord corrections, searches and passwords use the keyboard. Header, text cues and other text fields offer Keyboard and Scribble. For Scribble, tap the field with Apple Pencil before writing."
             ]),
        Self(id: "settings-help", title: "Find Help or Contact Support", systemImageName: "book",
             body: "Help stays available in the library. The book button in each editor tool opens its Guide.", bullets: [
                "Use Quick Start for an optional practice Simple Chord Sheet. Continue advances the guide; × (End Quick Start) ends it. Skip Export bypasses exporting. Rhythm Section Sheets use the same core writing tools and keep their staff visible.",
                "In How To, search for a tool or task, or open a topic to read its steps. Clear Search returns to all topics. FAQ answers common account and plan questions.",
                "In a chart, tap the book beside the tool instructions. The Guide explains that tool and shows the pictures used by its controls. Tap Done to return to the tool.",
                "Open Help → Contact Us → Open Support Site for support. Include the app version, chart style, steps and expected result. Do not send passwords or sign-in links."
             ]),
        Self(id: "settings-privacy", title: "Privacy and Performance Reports", systemImageName: "hand.raised",
             body: "Optional diagnostic sharing and a report you choose to send are separate controls.", bullets: [
                "In Settings → Privacy, Share app diagnostics turns optional sharing on or off. Reading Help does not change this choice, app features or plan access.",
                "The Privacy panel explains the basic timings and error categories shared. Chart documents, drawings, PDFs and raw chord text are excluded.",
                "In Help → Contact Us, Share Performance Report opens a share sheet for a local report. Choose the destination yourself; opening the page does not send it.",
                "Clear Report removes local diagnostic history and prepared reports. It does not delete your charts, ink, PDFs or setlists."
             ]),
        Self(id: "library-save-recovery", title: "When Saving or Loading Needs Attention", systemImageName: "exclamationmark.arrow.triangle.2.circlepath",
             body: "Read the error before leaving the chart or retrying a library change.", bullets: [
                "If the editor says Chart not saved, keep it open and tap Retry Save. Until that succeeds, the latest edit is still awaiting a saved copy.",
                "Read the save error before retrying a library action. Keep this installation and contact support if the error continues.",
                "If startup says Your Saved Library Couldn’t Be Opened, tap Retry Loading. Editing and cloud sync pause while the saved file is protected.",
                "If loading still fails, keep this installation and contact support. Restoring a cloud library and retrying a local load are different actions."
             ])
    ]
}
