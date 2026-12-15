import Foundation

enum ChordInkWorkflowSettings {
    static let manualRenderWithPreviewKey = "iChartManualRenderWithPreview"
    static let defaultManualRenderWithPreview = false
    // Preserve the former preference key without allowing it to enable the
    // parked API reader in the application factory.
    static let onlineRecognitionKey = "iChartOnlineChordRecognition"
    static let defaultOnlineRecognition = false
    static let onDeviceRecognitionDescription = "Automatic and Manual read chords, barlines and ending brackets on your iPad without an account or internet connection. Your original ink stays saved."

    static let manualRenderWithPreviewTitle = "Manual Render with Preview"
    static let automaticRenderingDescription = "Leave space between chords. Each chord renders as you move on. Pause to finish the last chord."
    static let manualRenderingDescription = "Check the previews, then tap Render or Review & Render."
}
