import SwiftUI

@main
struct RecognitionStudyApp: App {
    private let configuration = try? RecognitionStudyCollectionConfiguration.load()

    var body: some Scene {
        WindowGroup {
            if let configuration {
                RecognitionStudyConfiguredRoot(configuration: configuration)
            } else {
                ContentUnavailableView(
                    "Study collection unavailable",
                    systemImage: "lock.shield",
                    description: Text("This build is missing verified study configuration. No handwriting will be uploaded.")
                )
            }
        }
    }
}

private struct RecognitionStudyConfiguredRoot: View {
    let configuration: RecognitionStudyCollectionConfiguration
    @StateObject private var auth: RecognitionStudyAccountSession

    init(configuration: RecognitionStudyCollectionConfiguration) {
        self.configuration = configuration
        _auth = StateObject(wrappedValue: RecognitionStudyAccountSession(configuration: configuration))
    }

    var body: some View {
        TabView {
            RecognitionStudyCollectionView(configuration: configuration, auth: auth)
                .tabItem { Label("Contribute", systemImage: "pencil.and.scribble") }
            RecognitionStudyCaptureView(
                resultProvider: RecognitionStudyResultProviderFactory.make()
            )
            .tabItem { Label("Local engineering", systemImage: "lock.iphone") }
        }
    }
}
