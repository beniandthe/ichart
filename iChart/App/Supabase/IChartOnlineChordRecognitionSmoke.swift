#if DEBUG && canImport(UIKit)
import CryptoKit
import Foundation
import PencilKit

/// Explicit development-only inference checks. The existing synthetic argument
/// never reads user ink. A separate chart-ID argument replays only the first
/// saved chord's original source through the normal reader, without chart writes.
/// The benchmark argument instead reads an explicitly authorized, bounded QA
/// packet from its fixed cache folder and rejects mixed diagnostic modes.
enum IChartOnlineChordRecognitionSmoke {
    private static let lock = NSLock()
    private static var started = false

    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        if IChartOnlineChordRecognitionBenchmark.isRequested(arguments) {
            IChartOnlineChordRecognitionBenchmark.runIfRequested()
            return
        }
        let probeArgument = "-iChartOnlineRecognitionProbeChartID"
        let probeIndices = arguments.indices.filter { arguments[$0] == probeArgument }
        let syntheticRequested = arguments.contains("-iChartOnlineRecognitionSmoke")
        guard syntheticRequested || !probeIndices.isEmpty,
              !IChartStorageNamespace.isInternalStaging else { return }
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        lock.unlock()
        let began = Date()
        if let probeIndex = probeIndices.first {
            guard !syntheticRequested, probeIndices.count == 1,
                  arguments.indices.contains(probeIndex + 1),
                  let chartID = UUID(uuidString: arguments[probeIndex + 1]) else {
                record(["completed": true, "online": false, "reason": "invalid_probe_argument"], began: began)
                return
            }
            replaySavedSource(chartID: chartID, began: began)
            return
        }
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
            recordRecognition([
                "completed": true,
                "online": result?.onlineEvidence != nil,
                "expectedMatch": result?.match?.symbol == ChordRecognitionCompendium.match("Cmaj7")?.symbol,
                "recognizedSyntheticChord": result?.match?.displayText ?? "",
                "provider": result?.onlineEvidence?.provider ?? "",
                "model": result?.onlineEvidence?.model ?? "",
                "source": "synthetic-C-major7-v1"
            ], result: result, began: began)
        }
    }

    private static func replaySavedSource(chartID: UUID, began: Date) {
        guard let reader = IChartOnlineChordRecognition.recognizer else {
            record(["completed": true, "online": false, "reason": "reader_unavailable"], began: began)
            return
        }
        // FileChartRepository.live() only supplies the existing namespace URL;
        // loadSnapshot() reads/decodes it. Do not construct another live store,
        // select a chart, normalize ink, or call a chart persistence operation.
        Task.detached(priority: .userInitiated) {
            let snapshot: ChartLibrarySnapshot
            do {
                guard let loaded = try FileChartRepository.live().loadSnapshot() else {
                    record(["completed": true, "online": false, "reason": "library_unavailable"], began: began)
                    return
                }
                snapshot = loaded
            } catch {
                record(["completed": true, "online": false, "reason": "library_unavailable"], began: began)
                return
            }
            guard let chart = snapshot.charts.first(where: { $0.id == chartID }) else {
                record(["completed": true, "online": false, "reason": "chart_unavailable"], began: began)
                return
            }
            guard let event = chart.measures.lazy.flatMap(\.chordEvents).first,
                  let data = event.sourceInkData, !data.isEmpty, data.count <= 2 * 1024 * 1024,
                  let drawing = try? PKDrawing(data: data) else {
                record(["completed": true, "online": false, "reason": "saved_source_unavailable"], began: began)
                return
            }
            // The same production adapter preserves masks, transforms and the
            // visible source partition. The expected label is never a request
            // input; it is checked only after independent inference completes.
            let strokes = PencilKitInkAdapter.inkStrokes(from: drawing)
            guard !strokes.isEmpty else {
                record(["completed": true, "online": false, "reason": "empty_visible_source"], began: began)
                return
            }
            let sourceSHA256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            reader.recognize(strokes: strokes) { result in
                recordRecognition([
                    "completed": true,
                    "online": result?.onlineEvidence != nil,
                    "expectedMatch": result?.match?.symbol == ChordRecognitionCompendium.match("Cmaj7")?.symbol,
                    "recognizedProbeChord": result?.match?.displayText ?? "",
                    "provider": result?.onlineEvidence?.provider ?? "",
                    "model": result?.onlineEvidence?.model ?? "",
                    "source": "saved-first-chord-probe-v1",
                    "sourceChartID": chartID.uuidString,
                    "sourceEventID": event.id.uuidString,
                    "sourceInkSHA256": sourceSHA256,
                    "sourceStrokeCount": drawing.strokes.count,
                    "visibleStrokeCount": strokes.count,
                    "visiblePointCount": strokes.reduce(0) { $0 + $1.points.count }
                ], result: result, began: began)
            }
        }
    }

    private static func recordRecognition(_ fields: [String: Any],
                                          result: ChordInkRecognitionResult?, began: Date) {
        var report = fields
        let expected = ChordRecognitionCompendium.match("Cmaj7")?.symbol
        let decision = result.map { ChordInkRecognitionPolicy.decision(for: $0) }
        let accepted = decision?.acceptedText.flatMap { ChordRecognitionCompendium.match($0)?.symbol }
        // An API answer alone is not successful authoring. Observe the actual
        // production policy after inference; never substitute a synthetic score
        // or provider/model allowlist for the renderer's decision.
        let renderPolicyAccepted = decision?.action == .trusted && accepted == expected
        report["policyAction"] = decision?.action.rawValue ?? "unavailable"
        report["renderPolicyAccepted"] = renderPolicyAccepted
        report["probePassed"] = result?.onlineEvidence != nil
            && result?.match?.symbol == expected && renderPolicyAccepted
        record(report, began: began)
    }

    private static func record(_ fields: [String: Any], began: Date) {
        var report = fields
        if report["policyAction"] == nil { report["policyAction"] = "unavailable" }
        if report["renderPolicyAccepted"] == nil { report["renderPolicyAccepted"] = false }
        if report["probePassed"] == nil { report["probePassed"] = false }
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
