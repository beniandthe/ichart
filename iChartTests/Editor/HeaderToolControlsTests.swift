#if canImport(UIKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class HeaderToolControlsTests: XCTestCase {
    func testTitleAndFullActionTargetsFitRegularAndNarrowLayoutsAtLargerTextSizes() async throws {
        for width in [CGFloat(300), 820] {
            for textSize in [DynamicTypeSize.large, .accessibility3, .accessibility5] {
                let probe = HeaderProbe(style: .simpleChordSheet)
                let mounted = try mount(probe, width: width, textSize: textSize)
                defer { mounted.close() }
                let actions = try await allActions(in: mounted)
                let title = try XCTUnwrap(try NativeAccessibilityLookup.matching("Header", in: mounted.window)
                    .first { !$0.isButton })
                let titleFrame = title.frame(in: mounted.window)
                for action in actions.values {
                    let frame = action.frame(in: mounted.window)
                    XCTAssertTrue(action.isEnabled)
                    XCTAssertGreaterThanOrEqual(frame.width, 44)
                    XCTAssertGreaterThanOrEqual(frame.height, 44)
                    XCTAssertTrue(mounted.window.bounds.contains(frame))
                    XCTAssertLessThanOrEqual(titleFrame.maxY, frame.minY,
                        "The Header title belongs above the controls")
                }
                XCTAssertTrue(try action("Handwritten", in: mounted).element.accessibilityTraits.contains(.selected))
                XCTAssertFalse(try action("Typed", in: mounted).element.accessibilityTraits.contains(.selected))
                XCTAssertTrue(try action("Write", in: mounted).element.accessibilityTraits.contains(.selected))
                XCTAssertEqual(probe.typedRequests, 0)
                XCTAssertEqual(probe.handwrittenRequests, 0)
                attach(mounted.window, name: "Header \(Int(width)) \(textSize)")
            }
        }
    }

    func testModeAndInkActionsKeepBothSavedHeaderVersionsAndRouteEachTapOnce() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let probe = HeaderProbe(style: style)
            let original = probe.chart
            let mounted = try mount(probe, width: 820, textSize: .large)
            defer { mounted.close() }
            _ = try await allActions(in: mounted)

            try await activate("Erase", in: mounted)
            XCTAssertEqual(probe.inkMode, .erase)
            XCTAssertEqual(probe.inkActions, [.erase])
            XCTAssertEqual(probe.chart.headerInputMode, .handwritten)
            XCTAssertTrue(try action("Erase", in: mounted).element.accessibilityTraits.contains(.selected))

            try await activate("Typed", in: mounted)
            XCTAssertEqual(probe.typedRequests, 1)
            XCTAssertEqual(probe.handwrittenRequests, 0)
            XCTAssertEqual(probe.chart.headerInputMode, .typed)
            XCTAssertEqual(probe.inkMode, .erase, "Opening typed entry keeps the existing pen selection")
            XCTAssertTrue(try action("Typed", in: mounted).element.accessibilityTraits.contains(.selected))
            XCTAssertFalse(try action("Handwritten", in: mounted).element.accessibilityTraits.contains(.selected))

            try await activate("Typed", in: mounted)
            XCTAssertEqual(probe.typedRequests, 2, "The already-selected Typed half must reopen typed entry")

            try await activate("Handwritten", in: mounted)
            XCTAssertEqual(probe.handwrittenRequests, 1)
            XCTAssertEqual(probe.typedRequests, 2)
            XCTAssertEqual(probe.chart.headerInputMode, .handwritten)
            XCTAssertEqual(probe.inkMode, .write, "The existing handwriting callback selects Write")
            XCTAssertTrue(try action("Handwritten", in: mounted).element.accessibilityTraits.contains(.selected))
            XCTAssertFalse(try action("Typed", in: mounted).element.accessibilityTraits.contains(.selected))

            try await activate("Write", in: mounted)
            XCTAssertEqual(probe.inkActions, [.erase, .write])
            try await activate("Done", in: mounted)
            XCTAssertEqual(probe.doneRequests, 1)
            XCTAssertEqual(probe.typedRequests, 2)
            XCTAssertEqual(probe.handwrittenRequests, 1)
            XCTAssertEqual(probe.chart.title, original.title)
            XCTAssertEqual(probe.chart.composerCredit, original.composerCredit)
            XCTAssertEqual(probe.chart.styleNote, original.styleNote)
            XCTAssertEqual(probe.chart.pageHandwrittenHeaderData, original.pageHandwrittenHeaderData)
            XCTAssertEqual(probe.chart.pageHandwrittenHeaderCoordinateSpace, original.pageHandwrittenHeaderCoordinateSpace)
            XCTAssertEqual(probe.chart.measures, original.measures)
        }
    }

    private func mount(_ probe: HeaderProbe, width: CGFloat, textSize: DynamicTypeSize) throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 1_180)
        let view = HeaderControlsHarness(probe: probe)
            .font(.custom("FinaleJazzText", size: 30))
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.accessibilityEnabled, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        return Mounted(window: window, previous: previous)
    }

    private func allActions(in mounted: Mounted) async throws -> [String: NativeAccessibilityLookup.Node] {
        for _ in 0..<40 {
            mounted.window.layoutIfNeeded()
            let matches = try ["Typed", "Handwritten", "Write", "Erase", "Done"].compactMap { label in
                try NativeAccessibilityLookup.matching(label, in: mounted.window, buttonsOnly: true)
                    .first.map { (label, $0) }
            }
            if matches.count == 5 { return Dictionary(uniqueKeysWithValues: matches) }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Header actions did not become available")
        throw ControlFailure.didNotSettle
    }

    private func action(_ label: String, in mounted: Mounted) throws -> NativeAccessibilityLookup.Node {
        try XCTUnwrap(try NativeAccessibilityLookup.matching(label, in: mounted.window, buttonsOnly: true).first)
    }

    private func activate(_ label: String, in mounted: Mounted) async throws {
        let node = try action(label, in: mounted)
        if let button = node.element as? UIButton {
            button.sendActions(for: .touchUpInside)
        } else {
            XCTAssertTrue(node.element.accessibilityActivate())
        }
        await Task.yield()
        try await Task.sleep(for: .milliseconds(50))
        mounted.window.layoutIfNeeded()
    }

    private func attach(_ window: UIWindow, name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private struct Mounted {
        let window: UIWindow
        let previous: UIWindow?

        func close() {
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }
    }

    private enum ControlFailure: Error { case didNotSettle }
}

@MainActor
private final class HeaderProbe: ObservableObject {
    @Published var chart: Chart
    @Published var inkMode: EditorInkToolMode = .write
    var inkActions: [EditorInkToolMode] = []
    var typedRequests = 0
    var handwrittenRequests = 0
    var doneRequests = 0

    init(style: ChartLayoutStyle) {
        var chart = Chart.blank(title: "Stored title", layoutStyle: style)
        chart.composerCredit = "Stored credit"
        chart.styleNote = "Stored style"
        let points = [CGPoint(x: 10, y: 20), CGPoint(x: 40, y: 28), CGPoint(x: 70, y: 20)]
            .enumerated().map { index, location in
                PKStrokePoint(location: location, timeOffset: Double(index) * 0.1,
                    size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 10)))])
        XCTAssertTrue(chart.setPageHandwrittenHeaderDrawing(drawing.dataRepresentation()))
        chart.setHeaderInputMode(.handwritten)
        self.chart = chart
    }

    func openTyped() {
        typedRequests += 1
        chart.setHeaderInputMode(.typed)
    }

    func openHandwritten() {
        handwrittenRequests += 1
        chart.setHeaderInputMode(.handwritten)
        inkMode = .write
    }
}

@MainActor
private struct HeaderControlsHarness: View {
    @ObservedObject var probe: HeaderProbe

    var body: some View {
        HeaderToolControls(inkToolMode: Binding(get: { probe.inkMode }, set: {
            probe.inkMode = $0
            probe.inkActions.append($0)
        }), selectedMode: probe.chart.headerInputMode,
            onTyped: probe.openTyped, onHandwritten: probe.openHandwritten) {
                IChartTapFeedbackButton { probe.doneRequests += 1 } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Done")
            }
    }
}
#endif
