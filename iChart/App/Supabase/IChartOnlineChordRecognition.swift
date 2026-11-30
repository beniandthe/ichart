#if canImport(UIKit)
/// Cloud recognition is parked. Both app configurations supply no online
/// reader, so canvas sessions use the existing on-device pipeline immediately.
enum IChartOnlineChordRecognition {
    static var recognizer: (any OnlineChordInkRecognizing)? { nil }

    static func configure(clients: IChartSupabaseClients?) {
        // Intentionally do not inspect authentication, connectivity, saved
        // online preferences or diagnostic arguments. A previous opt-in must
        // not reactivate the parked provider in either Debug or Release.
    }
}
#endif
