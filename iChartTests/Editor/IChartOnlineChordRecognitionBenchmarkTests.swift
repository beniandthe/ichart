#if DEBUG && canImport(UIKit)
import Foundation
import XCTest
@testable import iChart

final class IChartOnlineChordRecognitionBenchmarkTests: XCTestCase {
    private typealias Benchmark = IChartOnlineChordRecognitionBenchmark
    private var cacheRoot: URL!

    override func setUpWithError() throws {
        cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: cacheRoot)
    }

    func testExplicitArgumentIsRequiredAndMixedOrRepeatedDiagnosticsAreRejected() throws {
        XCTAssertFalse(Benchmark.isRequested(["iChart"]))
        XCTAssertNoThrow(try Benchmark.validateArguments(["iChart", Benchmark.argument]))
        for extra in [Benchmark.argument, "-iChartOnlineRecognitionSmoke", "-iChartOnlineRecognitionProbeChartID", "-iChartEditorUIPreview"] {
            XCTAssertThrowsError(try Benchmark.validateArguments(["iChart", Benchmark.argument, extra]))
        }
        let reader = FakeReader { _, _, done in done(Self.answer("F")) }
        Benchmark.launch(arguments: ["iChart"], cacheRoot: cacheRoot, reader: reader)
        XCTAssertEqual(reader.received.count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path))
    }

    func testMixedDiagnosticDoesNotReadInputOrInvokeReader() {
        let reader = FakeReader { _, _, done in done(Self.answer("F")) }
        let finished = expectation(description: "rejected launch")
        Benchmark.launch(arguments: ["iChart", Benchmark.argument, "-iChartOnlineRecognitionSmoke"],
                         cacheRoot: cacheRoot, reader: reader) { report in
            XCTAssertFalse(report.complete)
            XCTAssertEqual(report.reason, "invalid_arguments")
            XCTAssertEqual(report.caseCount, 0)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        XCTAssertTrue(reader.received.isEmpty)
    }

    func testBoundsAndExplicitAuthorizationAreValidatedBeforeInference() throws {
        var sample = input()
        sample.authorizedInference = false
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.formatVersion = 2
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases = []
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases = (0..<17).map { item("case-\($0)") }
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases = [item("same"), item("same")]
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases[0].caseID = "../../library-state.json"
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases[0].sourceSHA256 = "invalid"
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        sample = input(); sample.cases[0].expectedLabel = "Do something else"
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(sample)))
        XCTAssertThrowsError(try Benchmark.decodeInput(Data(repeating: 0, count: Benchmark.maximumInputBytes + 1)))
    }

    func testUnknownFieldsAndMissingNegativeLabelAreRejected() throws {
        let validData = try encode(input())
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: validData) as? [String: Any])
        root["inputPath"] = "/arbitrary/path"
        XCTAssertThrowsError(try Benchmark.decodeInput(JSONSerialization.data(withJSONObject: root)))
        root.removeValue(forKey: "inputPath")
        var cases = try XCTUnwrap(root["cases"] as? [[String: Any]])
        cases[0].removeValue(forKey: "expectedLabel")
        root["cases"] = cases
        XCTAssertThrowsError(try Benchmark.decodeInput(JSONSerialization.data(withJSONObject: root)))
    }

    func testPreparedStrokeGeometryAndPointBoundsAreValidatedWithoutChangingSource() throws {
        let valid = input()
        let decoded = try Benchmark.decodeInput(encode(valid))
        XCTAssertEqual(decoded.cases[0].strokes, valid.cases[0].strokes)
        var invalid = valid
        invalid.cases[0].strokes[0].bounds.maxX = -10
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(invalid)))
        invalid = valid; invalid.cases[0].strokes[0].points[0].x = 100
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(invalid)))
        invalid = valid; invalid.cases[0].strokes[0].points = []
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(invalid)))
        invalid = valid; invalid.cases[0].strokes = Array(repeating: valid.cases[0].strokes[0], count: 129)
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(invalid)))
        invalid = valid
        invalid.cases[0].strokes[0].points = Array(repeating: valid.cases[0].strokes[0].points[0], count: 40_001)
        XCTAssertThrowsError(try Benchmark.decodeInput(encode(invalid)))
    }

    func testAllCasesAreValidatedBeforeFirstReaderCall() throws {
        var packet = input()
        packet.cases.append(item("invalid"))
        packet.cases[1].sourceSHA256 = "not-a-hash"
        try writeInput(packet)
        let reader = FakeReader { _, _, done in done(Self.answer("F")) }
        let finished = expectation(description: "invalid batch")
        launch(reader) { report in
            XCTAssertEqual(report.reason, "invalid_input")
            XCTAssertFalse(report.complete)
            XCTAssertEqual(report.caseCount, 0)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        XCTAssertEqual(reader.received.count, 0)
    }

    func testSequentialFirstAttemptsPreserveSourceAndScoreOnlyReturnedAnswers() throws {
        var packet = input()
        packet.cases = [item("first", expected: "F"), item("second", expected: "G7"), item("negative", expected: nil)]
        packet.cases[1].strokes[0].points[0].timeOffset = 0.125
        let data = try writeInput(packet)
        let sent = expectation(description: "first request")
        var firstReply: ((ChordInkRecognitionResult?) -> Void)?
        let reader = FakeReader { index, _, done in
            if index == 0 { firstReply = done; sent.fulfill() }
            else if index == 1 { done(Self.answer("C")) }
            else { done(nil) }
        }
        let finished = expectation(description: "all first attempts")
        launch(reader) { report in
            XCTAssertTrue(report.complete)
            XCTAssertEqual(report.benchmarkID, packet.benchmarkID)
            XCTAssertEqual(report.caseCount, 3)
            XCTAssertEqual(report.cases.map(\.ordinal), [0, 1, 2])
            XCTAssertEqual(report.cases.map(\.caseID), ["first", "second", "negative"])
            XCTAssertEqual(report.cases.map(\.status), ["returned_result", "returned_result", "nil_result"])
            XCTAssertEqual(report.cases[0].canonicalMatch, true)
            XCTAssertEqual(report.cases[1].canonicalMatch, false, "Wrong primary stays wrong; do not retry to the expected label")
            XCTAssertEqual(report.cases[0].expectedPolicyMatch, true)
            XCTAssertEqual(report.cases[1].expectedPolicyMatch, false)
            XCTAssertTrue(report.cases[1].renderPolicyAccepted, "Trust is a stage observation, not correctness")
            XCTAssertNil(report.cases[2].canonicalMatch, "Nil has no calibrated provider-abstention meaning")
            XCTAssertNil(report.cases[2].expectedPolicyMatch)
            XCTAssertTrue(report.cases[2].noPrimaryReturned)
            XCTAssertEqual(report.cases[0].provider, "openai")
            XCTAssertEqual(report.cases[0].model, "gpt-6.1-terra")
            XCTAssertTrue(report.cases[0].renderPolicyAccepted)
            XCTAssertTrue(report.cases[0].onlineEvidencePresent)
            XCTAssertEqual(report.cases[0].readerPrimaryCandidate, "F")
            XCTAssertEqual(report.comparisonStage, "normal_reader_result_after_response_normalization")
            XCTAssertEqual(report.cases[1].preparedSourceSHA256, Benchmark.preparedSourceSHA256(packet.cases[1].strokes))
            XCTAssertTrue(report.cases.allSatisfy { $0.elapsedMilliseconds >= 0 && $0.technicalCaptureComplete })
            finished.fulfill()
        }
        wait(for: [sent], timeout: 2)
        XCTAssertEqual(reader.received.count, 1, "Do not admit the next case while an earlier reply is held")
        firstReply?(Self.answer("F"))
        wait(for: [finished], timeout: 3)
        XCTAssertEqual(reader.received, packet.cases.map(\.strokes))
        XCTAssertEqual(try Data(contentsOf: inputURL), data)
        XCTAssertEqual(try JSONDecoder().decode(Benchmark.Receipt.self, from: Data(contentsOf: outputURL)).caseCount, 3)
    }

    func testExpectedLabelCannotChangeReaderInputOrItsAnswer() throws {
        let source = item("first", expected: "Cmaj7")
        try writeInput(input(cases: [source]))
        let reader = FakeReader { _, strokes, done in
            XCTAssertEqual(strokes, source.strokes)
            done(Self.answer("F"))
        }
        let finished = expectation(description: "independent answer")
        launch(reader) { report in
            XCTAssertEqual(report.cases.first?.primaryText, "F")
            XCTAssertEqual(report.cases.first?.canonicalMatch, false)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        XCTAssertEqual(reader.received.count, 1)
    }

    func testDeadlineAdvancesOnceAndLateOrDuplicateCallbacksCannotRewriteReceipt() throws {
        try writeInput(input(cases: [item("held"), item("next")]))
        var heldReply: ((ChordInkRecognitionResult?) -> Void)?
        let reader = FakeReader { index, _, done in
            if index == 0 { heldReply = done }
            else { done(Self.answer("F")); done(Self.answer("G7")) }
        }
        let finished = expectation(description: "bounded completion")
        launch(reader, deadline: 0.04) { report in
            XCTAssertTrue(report.complete)
            XCTAssertEqual(report.cases.map(\.status), ["deadline", "returned_result"])
            XCTAssertEqual(report.caseCount, 2)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        let saved = try Data(contentsOf: outputURL)
        heldReply?(Self.answer("G7"))
        let settled = expectation(description: "late delivery settled")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.08) { settled.fulfill() }
        wait(for: [settled], timeout: 1)
        XCTAssertEqual(try Data(contentsOf: outputURL), saved)
        XCTAssertEqual(reader.received.count, 2)
    }

    func testMissingReaderLeavesAllCasesUnattempted() throws {
        try writeInput(input())
        let finished = expectation(description: "no configured reader")
        Benchmark.launch(arguments: ["iChart", Benchmark.argument], cacheRoot: cacheRoot, reader: nil) { report in
            XCTAssertFalse(report.complete)
            XCTAssertEqual(report.reason, "reader_unavailable")
            XCTAssertEqual(report.caseCount, 0)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
    }

    func testCorrectPrimaryRequiringConfirmationIsNotExpectedPolicySuccess() throws {
        try writeInput(input())
        let reader = FakeReader { _, _, done in
            var answer = Self.answer("F")
            answer.requiresEditReview = true
            done(answer)
        }
        let finished = expectation(description: "policy distinction")
        launch(reader) { report in
            XCTAssertEqual(report.cases.first?.canonicalMatch, true)
            XCTAssertEqual(report.cases.first?.policyAction, "confirm")
            XCTAssertEqual(report.cases.first?.renderPolicyAccepted, false)
            XCTAssertEqual(report.cases.first?.expectedPolicyMatch, false)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
    }

    func testSymlinkInputIsNotFollowed() throws {
        try FileManager.default.createDirectory(at: inputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let other = cacheRoot.appendingPathComponent("other.json")
        try encode(input()).write(to: other)
        try FileManager.default.createSymbolicLink(at: inputURL, withDestinationURL: other)
        let reader = FakeReader { _, _, done in done(Self.answer("F")) }
        let finished = expectation(description: "no alternate input")
        launch(reader) { report in
            XCTAssertEqual(report.reason, "input_unavailable")
            XCTAssertFalse(report.complete)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
        XCTAssertTrue(reader.received.isEmpty)
    }

    func testTechnicalCaptureReportsSaturationInsteadOfClaimingCompleteAttemptEvidence() throws {
        try writeInput(input())
        let reader = FakeReader { _, _, done in
            for index in 0..<70 {
                OnlineChordInkTechnicalDiagnostics.shared.record(.init(attemptID: UUID(), phase: .admitted,
                                                                       elapsedMilliseconds: Double(index)))
            }
            done(Self.answer("F"))
        }
        let finished = expectation(description: "bounded diagnostics")
        launch(reader) { report in
            XCTAssertEqual(report.cases.first?.technicalEvents.count, 64)
            XCTAssertEqual(report.cases.first?.technicalEventsDropped, 6)
            XCTAssertEqual(report.cases.first?.technicalCaptureComplete, false)
            finished.fulfill()
        }
        wait(for: [finished], timeout: 2)
    }

    func testPrivatePreparedInputDecodesWithoutInferenceWhenExplicitlySupplied() throws {
        guard let path = ProcessInfo.processInfo.environment["ICHART_ONLINE_BENCHMARK_VALIDATION_INPUT"],
              !path.isEmpty else { throw XCTSkip("Optional private decode-only packet was not supplied") }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let decoded = try Benchmark.decodeInput(data)
        XCTAssertTrue((1...16).contains(decoded.cases.count))
        XCTAssertEqual(Set(decoded.cases.map(\.caseID)).count, decoded.cases.count)
        XCTAssertTrue(decoded.cases.allSatisfy { !Benchmark.preparedSourceSHA256($0.strokes).isEmpty })
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path), "Decode validation must not start the benchmark")
    }

    private var inputURL: URL { cacheRoot.appendingPathComponent(Benchmark.folderName).appendingPathComponent("input.json") }
    private var outputURL: URL { cacheRoot.appendingPathComponent(Benchmark.folderName).appendingPathComponent("result.json") }

    private func item(_ id: String, expected: String? = "F") -> Benchmark.CaseInput {
        Benchmark.CaseInput(caseID: id, sourceSHA256: String(repeating: "a", count: 64), expectedLabel: expected,
                            strokes: [InkStroke(points: [InkPoint(x: 1, y: 1, timeOffset: 0),
                                                        InkPoint(x: 2, y: 4, timeOffset: 0.2)], creationTimeOffset: 0)])
    }

    private func input(cases: [Benchmark.CaseInput]? = nil) -> Benchmark.Input {
        Benchmark.Input(formatVersion: 1, benchmarkID: UUID(), authorizedInference: true, cases: cases ?? [item("first")])
    }

    private func encode(_ input: Benchmark.Input) throws -> Data {
        // JSONEncoder omits nil keys. The external QA schema intentionally
        // requires an explicit null label for negative controls.
        let encoder = JSONEncoder()
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(input)) as? [String: Any])
        var rows = try XCTUnwrap(root["cases"] as? [[String: Any]])
        for index in rows.indices where rows[index]["expectedLabel"] == nil { rows[index]["expectedLabel"] = NSNull() }
        root["cases"] = rows
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    @discardableResult
    private func writeInput(_ input: Benchmark.Input) throws -> Data {
        let data = try encode(input)
        try FileManager.default.createDirectory(at: inputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: inputURL)
        return data
    }

    private func launch(_ reader: FakeReader, deadline: TimeInterval = 7,
                        completion: @escaping (Benchmark.Receipt) -> Void) {
        Benchmark.launch(arguments: ["iChart", Benchmark.argument], cacheRoot: cacheRoot,
                         reader: reader, deadline: deadline, completion: completion)
    }

    private static func answer(_ label: String) -> ChordInkRecognitionResult {
        let match = ChordRecognitionCompendium.match(label)!
        return ChordInkRecognitionResult(rawCandidates: [label], glyphCandidates: [], match: match,
                                         confidence: 0, onlineEvidence: .init(provider: "openai", model: "gpt-6.1-terra"))
    }

    private final class FakeReader: OnlineChordInkRecognizing {
        private let lock = NSLock()
        private var requests: [[InkStroke]] = []
        let callback: (Int, [InkStroke], @escaping (ChordInkRecognitionResult?) -> Void) -> Void
        var received: [[InkStroke]] { lock.lock(); defer { lock.unlock() }; return requests }
        init(_ callback: @escaping (Int, [InkStroke], @escaping (ChordInkRecognitionResult?) -> Void) -> Void) {
            self.callback = callback
        }
        func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void) {
            lock.lock(); let index = requests.count; requests.append(strokes); lock.unlock()
            callback(index, strokes, completion)
        }
    }
}
#endif
