#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Actual captured chord paths go through the ordinary editor and native
/// reader, without a leading bar stroke or an injected recognition answer.
@MainActor
final class PaperOpeningBoundaryWorkflowTests: XCTestCase {
    func testAutomaticChordFirstWritingGetsItsOpeningInBothStylesAndKeepsSource() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try await exercise(style: style, manual: false)
        }
    }

    func testManualChordFirstWritingGetsItsOpeningInBothStylesAndKeepsSource() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            try await exercise(style: style, manual: true)
        }
    }

    private func exercise(style: ChartLayoutStyle, manual: Bool) async throws {
        let host = try await mount(style: style, manual: manual)
        defer { host.close() }
        let initialID = host.model.chart.systems[0].measures[0].id
        let geometry = try firstLane(host)
        let c = try captured("CCaptured01", fraction: 0.12, geometry: geometry, seed: 48_101)
        let g = try captured("GCaptured01", fraction: 0.64, geometry: geometry, seed: 48_201)
        let source = c + [divider(fraction: 0.40, geometry: geometry, seed: 48_110)]
            + g + [divider(fraction: 0.94, geometry: geometry, seed: 48_210)]
        host.view.canvasViewDidBeginUsingTool(host.ink)
        host.ink.drawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(PKDrawing(strokes: source))
        host.view.canvasViewDrawingDidChange(host.ink)
        host.view.canvasViewDidEndUsingTool(host.ink)

        if manual {
            assertTrue(await eventually(timeout: 7) {
                host.view.chordPreviewState.draftChords.compactMap(\.previewText) == ["C", "G"]
                    && host.view.chordPreviewState.draftBarlines.count == 2
                    && ChordInkDraftSourceCoveragePolicy.hasCompleteCoverage(
                        chart: host.model.chart, state: host.view.chordPreviewState)
            }, "The current manual preview must contain both chords and closing bars")
            XCTAssertTrue(host.model.chart.measures.flatMap(\.chordEvents).isEmpty)
            assertSameInk(PKDrawing(strokes: source), host.ink.drawing)
            try await activate(["Render Chords", "Review & Render"], in: host)
            assertTrue(await eventually(timeout: 5) {
                host.model.chart.measures.flatMap(\.chordEvents).count == 2
                    || host.window.rootViewController?.presentedViewController != nil
            })
            if host.window.rootViewController?.presentedViewController != nil {
                try await activate(["Render All"], in: host)
            }
        }

        assertTrue(await eventually(timeout: 8) {
            host.model.chart.measures.flatMap(\.chordEvents).map(\.symbol.displayText) == ["C", "G"]
                && host.ink.drawing.strokes.isEmpty
                && host.window.rootViewController?.presentedViewController == nil
        }, "Chord-first writing must render and clear through the existing action flow: \(style) manual=\(manual)")
        let beforeDone = host.model.chart
        let closed = beforeDone.systems[0].measures.filter { $0.authoringState == .committed }
        XCTAssertEqual(closed.count, 2)
        XCTAssertEqual(closed.first?.id, initialID)
        XCTAssertEqual(closed.first?.paperLayout?.leadingBarline, .single,
            "The first closing bar must create its missing opening without another Pencil stroke")
        for (measure, original) in zip(closed, [c, g]) {
            let event = try XCTUnwrap(measure.chordEvents.first)
            assertSameInk(PKDrawing(strokes: original), try PKDrawing(data: XCTUnwrap(event.sourceInkData)))
            XCTAssertFalse(event.sourceRecognitionPipelineVersion?.contains("+online:") == true)
        }
        XCTAssertNil(beforeDone.pageHandwrittenChordData)
        XCTAssertNil(host.window.rootViewController?.presentedViewController)

        try await activate(["Done"], in: host)
        assertTrue(await eventually(timeout: 4) { host.view.interactionMode == .browse })
        let selected = host.model.chart
        XCTAssertEqual(selected.systems[0].measures.map(\.id), closed.map(\.id),
            "Leaving writing must not create an empty left sliver or retain the unused open tail")
        let data = try ChartPersistenceCoders.encoder.encode(selected)
        let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self, from: data)
        XCTAssertEqual(reopened, selected)
        XCTAssertEqual(reopened.systems[0].measures[0].id, initialID)
        XCTAssertEqual(reopened.systems[0].measures[0].paperLayout?.leadingBarline, .single)
        XCTAssertEqual(reopened.systems[0].measures.flatMap(\.chordEvents), selected.systems[0].measures.flatMap(\.chordEvents))

        let layout = LeadSheetPageLayoutEngine.pageLayout(for: reopened, pageSize: host.view.bounds.size)
        let row = try XCTUnwrap(layout.systems.first)
        let first = try XCTUnwrap(row.measures.first)
        XCTAssertEqual(first.explicitPaperLeadingBarline(after: nil), .single)
        XCTAssertEqual(row.staffLineYPositions.count, style == .rhythmSectionSheet ? 5 : 0)
        let image = canvasImage(reopened, size: host.view.bounds.size)
        let strip = CGRect(x: first.leadingBarlineX - 7, y: first.staffFrame.minY + 4,
            width: 14, height: first.staffFrame.height - 8)
        XCTAssertEqual(try verticalLineClusters(image, region: strip), 1,
            "Select must actually paint the synthesized opening in \(style)")
        let attachment = XCTAttachment(image: image)
        attachment.name = "opening-\(style.rawValue)-\(manual ? "manual" : "automatic")"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private struct Geometry { var lane: CGRect; var frame: CGRect }
    private struct Host {
        var model: OpeningBoundaryChartModel
        var view: LeadSheetCanvasUIKitView
        var ink: PKCanvasView
        var window: UIWindow
        var close: @MainActor () -> Void
    }

    private func mount(style: ChartLayoutStyle, manual: Bool) async throws -> Host {
        let defaults = IChartStorageNamespace.defaults
        let key = ChordInkWorkflowSettings.manualRenderWithPreviewKey
        let previous = defaults.object(forKey: key)
        defaults.set(manual, forKey: key)
        var chart = Chart.draft(title: "Disposable chord-first paper chart", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 1)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
        let model = OpeningBoundaryChartModel(chart)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = NavigationStack {
            EditorView(chart: Binding(get: { model.chart }, set: { model.chart = $0 }),
                chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                initialCanvasMode: .chordEntry)
        }
        .environmentObject(ChartLibraryStore(charts: [chart], selectedChartID: chart.id))
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previousWindow = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        var closed = false
        let close: @MainActor () -> Void = {
            guard !closed else { return }; closed = true
            for view in self.descendants(window).compactMap({ $0 as? LeadSheetCanvasUIKitView }) {
                view.recognizesChordInk = false
                view.onChordInkDraftPreviewChanged = nil
                view.onChordInkDraftBarlinesChanged = nil
                view.onChordInkDraftEndingsChanged = nil
                view.onChordInkAutomaticActivityChanged = nil
            }
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
            if let previous { defaults.set(previous, forKey: key) }
            else { defaults.removeObject(forKey: key) }
            try? FileManager.default.removeItem(at: directory)
        }
        addTeardownBlock { @MainActor in close() }
        for _ in 0..<100 {
            window.layoutIfNeeded()
            if let view = descendants(window).compactMap({ $0 as? LeadSheetCanvasUIKitView }).first,
               let ink = view.subviews.compactMap({ $0 as? PKCanvasView }).last,
               !ink.isHidden, ink.isUserInteractionEnabled, ink.isFirstResponder,
               view.recognizesChordInk, view.manualRenderWithPreview == manual,
               view.chordDraftRenderCoordinator != nil, view.bounds.width > 0 {
                return Host(model: model, view: view, ink: ink, window: window, close: close)
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        close()
        throw NSError(domain: "PaperOpeningBoundaryWorkflowTests", code: 1)
    }

    private func firstLane(_ host: Host) throws -> Geometry {
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: host.model.chart,
            pageSize: host.view.bounds.size, includesChordInkContinuationLanes: true)
        let system = try XCTUnwrap(layout.systems.first)
        return Geometry(lane: try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
            for: system, paperFrame: layout.paperFrame(for: system))),
            frame: LeadSheetActiveInkScope.chordWritingFrame(for: layout))
    }

    private func captured(_ name: String, fraction: CGFloat, geometry: Geometry, seed: UInt32) throws -> [PKStroke] {
        let fixture = try InkFixtureLoader.load(name, file: #filePath)
        let bounds = InkBounds.enclosing(fixture.strokes.map(\.bounds))
        let scale = Double(geometry.lane.height * 0.60) / bounds.height
        let origin = CGPoint(x: geometry.lane.minX + geometry.lane.width * fraction - geometry.frame.minX,
            y: geometry.lane.midY - geometry.lane.height * 0.30 - geometry.frame.minY)
        return fixture.strokes.enumerated().map { index, source in
            stroke(source.points.map {
                CGPoint(x: origin.x + CGFloat(($0.x - bounds.minX) * scale),
                    y: origin.y + CGFloat(($0.y - bounds.minY) * scale))
            }, seed: seed + UInt32(index))
        }
    }

    private func divider(fraction: CGFloat, geometry: Geometry, seed: UInt32) -> PKStroke {
        let x = geometry.lane.minX + geometry.lane.width * fraction - geometry.frame.minX
        return stroke([CGPoint(x: x, y: geometry.lane.minY + 2 - geometry.frame.minY),
                       CGPoint(x: x, y: geometry.lane.maxY - 2 - geometry.frame.minY)], seed: seed)
    }

    private func stroke(_ locations: [CGPoint], seed: UInt32) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: locations.enumerated().map {
                PKStrokePoint(location: $0.element, timeOffset: Double($0.offset) * 0.002,
                    size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }, creationDate: Date()),
            transform: .identity, mask: nil, randomSeed: seed)
    }

    private func activate(_ labels: [String], in host: Host) async throws {
        var action: NativeAccessibilityLookup.Node?
        assertTrue(await eventually(timeout: 5) {
            host.window.layoutIfNeeded()
            let nodes = (try? NativeAccessibilityLookup.nodes(in: host.window)) ?? []
            action = labels.lazy.compactMap { label in
                nodes.first { $0.isButton && $0.isEnabled && $0.element.accessibilityLabel == label }
            }.first
            return action != nil
        }, "The ordinary editor action must remain available: \(labels)")
        guard let action else { throw NSError(domain: "PaperOpeningBoundaryWorkflowTests", code: 2) }
        if let button = action.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(action.element.accessibilityActivate()) }
    }

    private func canvasImage(_ chart: Chart, size: CGSize) -> UIImage {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: size))
        view.recognizesChordInk = false
        view.chart = chart
        view.interactionMode = .browse
        view.overrideUserInterfaceStyle = .light
        view.setNeedsLayout(); view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image {
            UIColor.white.setFill(); $0.fill(CGRect(origin: .zero, size: size)); view.draw(view.bounds)
        }
    }

    private func verticalLineClusters(_ image: UIImage, region: CGRect) throws -> Int {
        let scaled = region.applying(CGAffineTransform(scaleX: image.scale, y: image.scale)).integral
        let cropped = try XCTUnwrap(image.cgImage?.cropping(to: scaled))
        var pixels = [UInt8](repeating: 255, count: cropped.width * cropped.height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cropped.width, height: cropped.height,
                bitsPerComponent: 8, bytesPerRow: cropped.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
            return true
        }
        XCTAssertTrue(drew)
        var count = 0, previous = false
        for x in 0..<cropped.width {
            let dark = (0..<cropped.height).filter { pixels[$0 * cropped.width + x] < 100 }.count
            let line = Double(dark) > Double(cropped.height) * 0.6
            if line && !previous { count += 1 }
            previous = line
        }
        return count
    }

    private func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
    private func assertSameInk(_ expected: PKDrawing, _ current: PKDrawing,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: expected, current: current),
            "Original source paths, ordering, transforms and seeds must survive", file: file, line: line)
    }
    private func assertTrue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(value, message, file: file, line: line)
    }
    private func eventually(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        } while Date() < deadline
        return condition()
    }
}

@MainActor
private final class OpeningBoundaryChartModel: ObservableObject {
    @Published var chart: Chart
    init(_ chart: Chart) { self.chart = chart }
}
#endif
