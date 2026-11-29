#if canImport(UIKit)
import Foundation

/// The application owns authentication. Canvas sessions receive only the
/// asynchronous reader and never gain access to a provider secret.
enum IChartOnlineChordRecognition {
    private static let lock = NSLock()
    private static var configuredRecognizer: (any OnlineChordInkRecognizing)?

    static var recognizer: (any OnlineChordInkRecognizing)? {
        lock.lock()
        defer { lock.unlock() }
        return configuredRecognizer
    }

    static func configure(clients: IChartSupabaseClients?) {
        let environment = ProcessInfo.processInfo.environment
        let runningTests = ["XCTestBundlePath", "XCTestConfigurationFilePath", "XCInjectBundleInto"]
            .contains { !(environment[$0] ?? "").isEmpty }
        let fixturePreview = ProcessInfo.processInfo.arguments.contains("-iChartEditorUIPreview")
        // Tests inject their own fake reader. Never upload fixture/evaluation
        // source just because a test host inherited an authenticated account.
        guard !runningTests, !fixturePreview, let clients,
              let configuration = IChartSupabaseConfiguration.current() else { return }
        let reader = OnlineChordInkRecognizer(
            backendURL: configuration.url,
            publishableKey: configuration.publishableKey,
            tokenProvider: {
                // Reuse the current account's existing auth/refresh machinery.
                // Signed-out/expired authentication is a quiet local fallback.
                guard let session = try? await clients.authClient.auth.session else { return nil }
                return session.accessToken
            },
            isEnabled: {
                let defaults = IChartStorageNamespace.defaults
                return defaults.object(forKey: ChordInkWorkflowSettings.onlineRecognitionKey) == nil
                    ? ChordInkWorkflowSettings.defaultOnlineRecognition
                    : defaults.bool(forKey: ChordInkWorkflowSettings.onlineRecognitionKey)
            }
        )
        lock.lock()
        configuredRecognizer = reader
        lock.unlock()
    }
}
#endif
