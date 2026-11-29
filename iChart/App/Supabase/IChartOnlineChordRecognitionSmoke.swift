#if DEBUG && canImport(UIKit)
import Foundation

/// Explicit development-only inference smoke test. It never reads a chart or
/// user ink. The normal signed-in reader transcribes a fixed synthetic C△7.
enum IChartOnlineChordRecognitionSmoke {
    private static let lock = NSLock()
    private static var started = false

    static func runIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-iChartOnlineRecognitionSmoke"),
              !IChartStorageNamespace.isInternalStaging else { return }
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        lock.unlock()
        let began = Date()
        guard let reader = IChartOnlineChordRecognition.recognizer else {
            record(["completed": true, "online": false, "reason": "reader_unavailable"], began: began)
            return
        }
        let paths: [[(Double, Double)]] = [
            [(89, 31), (78, 25), (58, 25), (43, 33), (33, 48), (29, 65),
             (33, 83), (45, 96), (61, 101), (79, 97), (91, 88)],
            [(116, 57), (136, 25), (156, 57), (116, 57)],
            [(171, 27), (201, 27), (185, 59)]
        ]
        let strokes = paths.enumerated().map { index, path in
            let points = path.enumerated().map { offset, point in
                InkPoint(x: point.0, y: point.1, timeOffset: Double(offset) * 0.02)
            }
            return InkStroke(points: points, bounds: InkBounds.enclosing(points), creationTimeOffset: Double(index))
        }
        reader.recognize(strokes: strokes) { result in
            record([
                "completed": true,
                "online": result?.onlineEvidence != nil,
                "expectedMatch": result?.match?.symbol == ChordRecognitionCompendium.match("Cmaj7")?.symbol,
                "recognizedSyntheticChord": result?.match?.displayText ?? "",
                "provider": result?.onlineEvidence?.provider ?? "",
                "model": result?.onlineEvidence?.model ?? "",
                "source": "synthetic-C-major7-v1"
            ], began: began)
        }
    }

    private static func record(_ fields: [String: Any], began: Date) {
        var report = fields
        report["finishedUTC"] = ISO8601DateFormatter().string(from: Date())
        report["durationMilliseconds"] = Date().timeIntervalSince(began) * 1000
        report["version"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        report["build"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return }
        let folder = root.appendingPathComponent("iChartOnlineRecognitionSmoke", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("result.json"), options: .atomic)
        } catch { /* Optional test receipt must never block launch or writing. */ }
    }
}
#endif
