import Foundation

enum ChordInkWorkflowSettings {
    static let manualRenderWithPreviewKey = "iChartManualRenderWithPreview"
    static let defaultManualRenderWithPreview = false
    // Preserve the former preference key without allowing it to enable the
    // parked API reader in the application factory.
    static let onlineRecognitionKey = "iChartOnlineChordRecognition"
    static let defaultOnlineRecognition = false
    static let onDeviceRecognitionDescription = "Chord recognition runs on your device in Automatic and Manual. No account or internet connection is required. Your original ink stays saved. Barlines and ending brackets are recognized on-device."

    static let manualRenderWithPreviewTitle = "Manual Render with Preview"
    static let automaticRenderingDescription = "Keep clear gaps between chords and keep writing. Complete chords render between strokes as you move on; pause to finish the last chord."
    static let manualRenderingDescription = "Show chord previews while you write, then tap Render Chords or Review & Render when you are ready."
}
