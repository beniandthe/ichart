import Foundation

extension IChartHelpArticleSection {
    static let settingsAndRecoverySections: [Self] = [
        Self(id: "settings-display", title: "App Display and Writing Settings", systemImageName: "gearshape",
             bullets: [
                "Tap the sun or moon in the library sidebar to switch between Light and Dark in the app and PDF reader.",
                "Basic includes the Chart Pen. With Pro, open Settings → Pen Settings to customize Free Ink.",
                "On the practice staff, try Natural and Small writing under Line presets. Try Long lines for sweeping strokes.",
                "Slide Stabilization right to reduce wiggles and straighten curves.",
                "Tap Done to use the pen for new Free Ink strokes only.",
                "For Write & Render, choose Automatic or Manual in Settings → Chord Recognition → Rendering.",
                "You can also switch beside the pen and eraser in Write & Render. This setting applies to all charts.",
                "Tap a chart’s title to open Chart Settings. Choose the sheet style, fonts, notation size and weight, measure numbers and System Spacing.",
                "In Sheet Style, Basic includes Real Book and White for Simple Chord Sheets, and White for Rhythm Section Sheets.",
                "Tap a locked style to see Pro options.",
                "To include your changes in a PDF, export the chart again.",
                "Chord corrections, searches and passwords use the keyboard.",
                "Header, text cues and other text fields offer Keyboard and Scribble.",
                "To use Scribble, tap the field with Apple Pencil before writing."
             ]),
        Self(id: "settings-help", title: "Find Help or Contact Support", systemImageName: "book",
             bullets: [
                "Open Help → Quick Start to practice on a Simple Chord Sheet.",
                "Tap Continue for the next step, Skip Export to skip making a PDF, or × (End Quick Start) to finish.",
                "In How To, search for a tool or task. Tap a topic to read the steps. Tap Clear Search to see all topics.",
                "Open FAQ for common account and plan questions.",
                "In a chart, tap the book beside the tool instructions to open its Guide. Tap Done to return.",
                "For support, go to Help → Contact Us → Open Support Site.",
                "Include your app version, chart style, what you tried and what happened. Keep passwords and sign-in links private."
             ]),
        Self(id: "settings-privacy", title: "Privacy and Performance Reports", systemImageName: "hand.raised",
             bullets: [
                "In Settings → Privacy, review what iChart collects and turn Share app diagnostics on or off.",
                "Diagnostics include timings and error categories. They exclude charts, drawings, PDFs and chord text.",
                "To send a report yourself, go to Help → Contact Us → Share Performance Report and choose where to send it.",
                "Clear Report deletes the diagnostic history and reports on this iPad."
             ]),
        Self(id: "library-save-recovery", title: "When Saving or Loading Needs Attention", systemImageName: "exclamationmark.arrow.triangle.2.circlepath",
             bullets: [
                "If you see Chart not saved, keep the chart open and tap Retry Save. Wait for the save to finish before closing the chart.",
                "If you see Your Saved Library Couldn’t Be Opened, tap Retry Loading to open the library on this iPad.",
                "Editing and cloud sync pause until the library opens.",
                "If saving or loading still fails, keep iChart installed and contact support."
             ])
    ]
}
