import Foundation

enum ChordInkWorkflowSettings {
    static let manualRenderWithPreviewKey = "iChartManualRenderWithPreview"
    static let defaultManualRenderWithPreview = false
    static let onlineRecognitionKey = "iChartOnlineChordRecognition"
    static let defaultOnlineRecognition = true
    static let onlineRecognitionTitle = "Online chord recognition"
    static let onlineRecognitionDescription = "When signed in and online, iChart sends only the current chord’s handwriting crop to OpenAI. Your original ink stays saved. Offline or without a usable online answer, recognition continues on your device. Turn this off to use only on-device recognition."

    static let manualRenderWithPreviewTitle = "Manual Render with Preview"
    static let automaticRenderingDescription = "Keep clear gaps between chords and keep writing. Complete chords render between strokes as you move on; pause to finish the last chord."
    static let manualRenderingDescription = "Show chord previews while you write, then tap Render Chords or Review & Render when you are ready."
}
