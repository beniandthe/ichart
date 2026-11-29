#if DEBUG && canImport(UIKit)
import CryptoKit
import Foundation

/// An explicitly launched, development-only first-attempt reader pilot. Input
/// and output live in one fixed QA cache folder, never in app resources or the
/// chart library. Expected labels are used only after the reader has replied.
enum IChartOnlineChordRecognitionBenchmark {
    static let argument = "-iChartOnlineRecognitionBenchmark"
    static let folderName = "iChartOnlineRecognitionBenchmark"
    static let maximumInputBytes = 4 * 1_024 * 1_024
    static let maximumReceiptBytes = 1_024 * 1_024
    private static let lock = NSLock()
    private static var started = false

    struct Input: Codable {
        var formatVersion: Int
        var benchmarkID: UUID
        var authorizedInference: Bool
        var cases: [CaseInput]
    }

    struct CaseInput: Codable {
        var caseID: String
        var sourceSHA256: String
        var expectedLabel: String?
        var strokes: [InkStroke]
    }

    struct CaseReceipt: Codable {
        var ordinal: Int
        var caseID: String
        var sourceSHA256: String
        var preparedSourceSHA256: String
        var expectedLabel: String?
        var status: String
        var primaryText: String?
        var readerPrimaryCandidate: String?
        var onlineEvidencePresent: Bool
        var provider: String?
        var model: String?
        var policyAction: String?
        var policyAcceptedText: String?
        var renderPolicyAccepted: Bool
        var expectedPolicyMatch: Bool?
        var literalMatch: Bool?
        var canonicalMatch: Bool?
        var noPrimaryReturned: Bool
        var elapsedMilliseconds: Double
        var technicalEventLimit: Int
        var technicalEvents: [OnlineChordInkTechnicalEvent]
        var technicalEventsDropped: Int
        var technicalCaptureComplete: Bool
    }

    struct Receipt: Codable {
        var formatVersion = 1
        var comparisonStage = "normal_reader_result_after_response_normalization"
        var benchmarkID: UUID?
        var inputSHA256: String?
        var version: String?
        var build: String?
        var startedUTC: String
        var finishedUTC: String
        var complete: Bool
        var reason: String?
        var caseCount: Int
        var cases: [CaseReceipt]
    }

    enum ValidationFailure: Error, Equatable {
        case invalidArguments, inputUnavailable, invalidInput, readerUnavailable
    }

    static func isRequested(_ arguments: [String]) -> Bool {
        arguments.contains(argument)
    }

    static func validateArguments(_ arguments: [String]) throws {
        guard arguments.filter({ $0 == argument }).count == 1,
              !arguments.contains(where: { $0.hasPrefix("-iChart") && $0 != argument }) else {
            throw ValidationFailure.invalidArguments
        }
    }

    static func decodeInput(_ data: Data) throws -> Input {
        guard !data.isEmpty, data.count <= maximumInputBytes,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(root.keys) == ["formatVersion", "benchmarkID", "authorizedInference", "cases"],
              let rows = root["cases"] as? [[String: Any]],
              rows.allSatisfy({ Set($0.keys) == ["caseID", "sourceSHA256", "expectedLabel", "strokes"] }),
              let input = try? JSONDecoder().decode(Input.self, from: data),
              input.formatVersion == 1, input.authorizedInference,
              (1...16).contains(input.cases.count) else { throw ValidationFailure.invalidInput }
        var seen = Set<String>()
        var totalPoints = 0
        let identifierCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        for item in input.cases {
            guard !item.caseID.isEmpty, item.caseID.utf8.count <= 80,
                  item.caseID.unicodeScalars.allSatisfy(identifierCharacters.contains),
                  seen.insert(item.caseID).inserted,
                  item.sourceSHA256.count == 64,
                  item.sourceSHA256.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }),
                  (1...128).contains(item.strokes.count) else { throw ValidationFailure.invalidInput }
            if let label = item.expectedLabel {
                guard !label.isEmpty, label.utf8.count <= 80,
                      label == label.trimmingCharacters(in: .whitespacesAndNewlines),
                      !label.contains("\n"), !label.contains("\r"),
                      ChordRecognitionCompendium.match(label) != nil else { throw ValidationFailure.invalidInput }
            }
            var casePoints = 0
            for stroke in item.strokes {
                let bounds = stroke.bounds
                let geometry = [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY]
                guard !stroke.points.isEmpty,
                      geometry.allSatisfy({ $0.isFinite && abs($0) <= 10_000_000 }),
                      bounds.minX <= bounds.maxX, bounds.minY <= bounds.maxY,
                      stroke.creationTimeOffset?.isFinite != false else { throw ValidationFailure.invalidInput }
                for point in stroke.points {
                    guard point.x.isFinite, point.y.isFinite,
                          abs(point.x) <= 10_000_000, abs(point.y) <= 10_000_000,
                          point.timeOffset?.isFinite != false,
                          point.x >= bounds.minX - 0.00001, point.x <= bounds.maxX + 0.00001,
                          point.y >= bounds.minY - 0.00001, point.y <= bounds.maxY + 0.00001 else {
                        throw ValidationFailure.invalidInput
                    }
                }
                casePoints += stroke.points.count
                guard casePoints <= 40_000 else { throw ValidationFailure.invalidInput }
            }
            totalPoints += casePoints
            guard totalPoints <= 120_000 else { throw ValidationFailure.invalidInput }
        }
        return input
    }

    static func runIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard isRequested(arguments), !IChartStorageNamespace.isInternalStaging else { return }
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        lock.unlock()
        guard let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        launch(arguments: arguments, cacheRoot: cacheRoot, reader: IChartOnlineChordRecognition.recognizer)
    }

    /// The injectable entry is used by bounded fake-provider tests. The normal
    /// app entry above supplies only its already configured signed-in reader.
    static func launch(arguments: [String], cacheRoot: URL, reader: (any OnlineChordInkRecognizing)?,
                       deadline: TimeInterval = 7,
                       completion: @escaping (Receipt) -> Void = { _ in }) {
        guard isRequested(arguments) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let began = Date()
            var input: Input?
            var inputHash: String?
            do {
                try validateArguments(arguments)
                let folder = cacheRoot.appendingPathComponent(folderName, isDirectory: true)
                let url = folder.appendingPathComponent("input.json", isDirectory: false)
                guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                      (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                      let handle = try? FileHandle(forReadingFrom: url) else { throw ValidationFailure.inputUnavailable }
                defer { try? handle.close() }
                let data = try handle.read(upToCount: maximumInputBytes + 1) ?? Data()
                inputHash = sha256(data)
                input = try decodeInput(data)
                guard let reader else { throw ValidationFailure.readerUnavailable }
                Run(input: input!, inputHash: inputHash!, reader: reader, cacheRoot: cacheRoot,
                    began: began, deadline: deadline, completion: completion).start()
            } catch {
                let reason: String
                switch error as? ValidationFailure {
                case .invalidArguments: reason = "invalid_arguments"
                case .readerUnavailable: reason = "reader_unavailable"
                case .inputUnavailable: reason = "input_unavailable"
                default: reason = "invalid_input"
                }
                let report = makeReceipt(input: input, hash: inputHash, began: began,
                                         complete: false, reason: reason, cases: [])
                write(report, cacheRoot: cacheRoot)
                completion(report)
            }
        }
    }

    static func preparedSourceSHA256(_ strokes: [InkStroke]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(strokes)).map(sha256) ?? ""
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func makeReceipt(input: Input?, hash: String?, began: Date,
                                    complete: Bool, reason: String?, cases: [CaseReceipt]) -> Receipt {
        Receipt(benchmarkID: input?.benchmarkID, inputSHA256: hash,
                version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                startedUTC: ISO8601DateFormatter().string(from: began),
                finishedUTC: ISO8601DateFormatter().string(from: Date()),
                complete: complete, reason: reason, caseCount: cases.count, cases: cases)
    }

    private static func write(_ receipt: Receipt, cacheRoot: URL) {
        let folder = cacheRoot.appendingPathComponent(folderName, isDirectory: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
              let data = try? encoder.encode(receipt), data.count <= maximumReceiptBytes else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
            let output = folder.appendingPathComponent("result.json", isDirectory: false)
            guard (try? output.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { return }
            try data.write(to: output, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
        } catch { /* Optional QA output must never block app launch or writing. */ }
    }

    private final class Attempt {
        private let lock = NSLock()
        private var current = true
        func isCurrent() -> Bool { lock.lock(); defer { lock.unlock() }; return current }
        func invalidate() { lock.lock(); current = false; lock.unlock() }
    }

    private final class Run {
        let input: Input
        let inputHash: String
        let reader: any OnlineChordInkRecognizing
        let cacheRoot: URL
        let began: Date
        let deadline: TimeInterval
        let completion: (Receipt) -> Void
        let queue = DispatchQueue(label: "com.ichart.online-recognition-benchmark")
        var cases: [CaseReceipt] = []
        var active: Attempt?

        init(input: Input, inputHash: String, reader: any OnlineChordInkRecognizing,
             cacheRoot: URL, began: Date, deadline: TimeInterval, completion: @escaping (Receipt) -> Void) {
            self.input = input; self.inputHash = inputHash; self.reader = reader
            self.cacheRoot = cacheRoot; self.began = began
            self.deadline = max(0.01, min(deadline.isFinite ? deadline : 7, 7))
            self.completion = completion
        }

        func start() { queue.async { self.next() } }

        private func next() {
            guard cases.count < input.cases.count else {
                let report = makeReceipt(input: input, hash: inputHash, began: began,
                                         complete: true, reason: nil, cases: cases)
                write(report, cacheRoot: cacheRoot)
                completion(report)
                return
            }
            let item = input.cases[cases.count]
            let ordinal = cases.count
            let attempt = Attempt()
            active = attempt
            let beganUptime = ProcessInfo.processInfo.systemUptime
            let capture = OnlineChordInkTechnicalDiagnostics.shared.beginCapture(limit: 64)
            queue.asyncAfter(deadline: .now() + deadline) {
                self.accept(nil, status: "deadline", item: item, ordinal: ordinal, attempt: attempt,
                            beganUptime: beganUptime, capture: capture)
            }
            reader.recognize(strokes: item.strokes, isCurrent: { attempt.isCurrent() }) { [weak self] result in
                guard let self else { return }
                self.queue.async {
                    self.accept(result, status: result == nil ? "nil_result" : "returned_result",
                                item: item, ordinal: ordinal, attempt: attempt,
                                beganUptime: beganUptime, capture: capture)
                }
            }
        }

        private func accept(_ result: ChordInkRecognitionResult?, status: String, item: CaseInput,
                            ordinal: Int, attempt: Attempt, beganUptime: TimeInterval, capture: UUID) {
            guard active === attempt, attempt.isCurrent() else { return }
            attempt.invalidate()
            active = nil
            let technical = OnlineChordInkTechnicalDiagnostics.shared.finishCaptureReport(capture)
            let decision = result.map { ChordInkRecognitionPolicy.decision(for: $0) }
            let primary = result?.match?.displayText
            // OnlineChordInkResponse has already normalized provider text.
            // This is the reader's first candidate, not the raw API spelling.
            let readerPrimaryCandidate = result?.rawCandidates.first
            // Labels have not been passed to recognize(), rasterization or any
            // provider request. They enter only these local post-result checks.
            let expected = item.expectedLabel.flatMap { ChordRecognitionCompendium.match($0) }
            let canonical = expected.map { $0.symbol == result?.match?.symbol }
            let literal = item.expectedLabel.map { $0 == (readerPrimaryCandidate ?? primary) }
            let policyAccepted = decision?.action == .trusted && decision?.acceptedText != nil
            let expectedPolicyMatch = expected.map { expected in
                decision?.action == .trusted
                    && decision?.acceptedText.flatMap { ChordRecognitionCompendium.match($0)?.symbol } == expected.symbol
            }
            cases.append(CaseReceipt(
                ordinal: ordinal, caseID: item.caseID, sourceSHA256: item.sourceSHA256,
                preparedSourceSHA256: preparedSourceSHA256(item.strokes), expectedLabel: item.expectedLabel,
                status: status, primaryText: primary, readerPrimaryCandidate: readerPrimaryCandidate,
                onlineEvidencePresent: result?.onlineEvidence != nil,
                provider: result?.onlineEvidence?.provider, model: result?.onlineEvidence?.model,
                policyAction: decision?.action.rawValue, policyAcceptedText: decision?.acceptedText,
                renderPolicyAccepted: policyAccepted, expectedPolicyMatch: expectedPolicyMatch,
                literalMatch: literal, canonicalMatch: canonical,
                noPrimaryReturned: primary == nil,
                elapsedMilliseconds: max(0, ProcessInfo.processInfo.systemUptime - beganUptime) * 1_000,
                technicalEventLimit: 64, technicalEvents: technical.events,
                technicalEventsDropped: technical.droppedEventCount,
                technicalCaptureComplete: technical.isComplete))
            // Persist bounded progress without altering any library data. A
            // crash or user interruption must not turn missing cases into passes.
            write(makeReceipt(input: input, hash: inputHash, began: began,
                              complete: false, reason: "in_progress", cases: cases), cacheRoot: cacheRoot)
            next()
        }
    }
}
#endif
