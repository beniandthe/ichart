#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Real hosted button/layout coverage. A 1,160pt component surface is useful
/// even in a smaller test scene; it is not physical-screen reachability proof.
@MainActor
final class EditorToolActionGridTests: XCTestCase {
    func testMeasureActionsAndDoneHaveUniformFacesAndCompleteCaptionsAtEachWidth() async throws {
        for width in [CGFloat(1_160), 800, 340] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                for resetsBarline in [false, true] {
                    let probe = ActionGridProbe(kind: .measures, resetsBarline: resetsBarline)
                    let mounted = try await mount(probe, width: width, textSize: textSize)
                    defer { mounted.close() }
                    let frames = try await assertGrid(probe, in: mounted)
                    XCTAssertEqual(frames.count, 8, "The repeat-end insertion choices, deletion actions and Done all participate")
                    try assertCaptions(probe.labels, in: mounted)
                    attach(mounted, name: "Measures \(resetsBarline ? "reset" : "delete") \(Int(width)) \(textSize)")
                }
            }
        }
    }

    func testMeasureRangeAlternateLabelsKeepTheWholeGridAndDoneSteady() async throws {
        for width in [CGFloat(1_160), 800, 340] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                for resetsBarline in [false, true] {
                    let probe = ActionGridProbe(kind: .measures, resetsBarline: resetsBarline)
                    let mounted = try await mount(probe, width: width, textSize: textSize)
                    defer { mounted.close() }
                    let before = try await assertGrid(probe, in: mounted)
                    let originalHeight = probe.gridHeight

                    try await activate("Delete Range…", in: mounted)
                    XCTAssertEqual(probe.actions, ["Delete Range…"])
                    XCTAssertTrue(probe.choosingEnd)
                    let pending = try await assertGrid(probe, in: mounted)
                    XCTAssertEqual(pending.count, 3, "Insertion choices stay in their slots but are hidden during a pending range")
                    assertSameFrame(before["Delete Range…"], pending["Delete To"])
                    assertSameFrame(before[probe.singleDeleteTitle], pending["Cancel"])
                    assertSameFrame(before["Done"], pending["Done"])
                    XCTAssertEqual(probe.gridHeight, originalHeight, accuracy: 0.5)
                    XCTAssertTrue(try action("Delete To", in: mounted).element.accessibilityTraits.contains(.selected))
                    try assertCaptions(probe.labels, in: mounted)
                    attach(mounted, name: "Pending measure range \(Int(width)) \(textSize)")

                    try await activate("Cancel", in: mounted)
                    XCTAssertEqual(probe.actions, ["Delete Range…", "Cancel"])
                    XCTAssertFalse(probe.choosingEnd)
                    let restored = try await assertGrid(probe, in: mounted)
                    for label in probe.labels { assertSameFrame(before[label], restored[label]) }
                    XCTAssertEqual(probe.gridHeight, originalHeight, accuracy: 0.5)
                    try await activate("Done", in: mounted)
                    XCTAssertEqual(probe.actions, ["Delete Range…", "Cancel", "Done"])
                }
            }
        }
    }

    func testRepeatStartEndAndCancelKeepUniformFacesAndStableSlots() async throws {
        for width in [CGFloat(1_160), 800, 340] {
            for textSize in [DynamicTypeSize.large, .accessibility3] {
                let probe = ActionGridProbe(kind: .repeats)
                let mounted = try await mount(probe, width: width, textSize: textSize)
                defer { mounted.close() }
                let before = try await assertGrid(probe, in: mounted)
                XCTAssertEqual(before.count, 7)
                let originalHeight = probe.gridHeight
                try assertCaptions(probe.labels, in: mounted)
                attach(mounted, name: "Repeat start \(Int(width)) \(textSize)")

                try await activate("Start Repeat", in: mounted)
                XCTAssertEqual(probe.actions, ["Start Repeat"])
                let pending = try await assertGrid(probe, in: mounted)
                XCTAssertEqual(pending.count, 3)
                assertSameFrame(before["Start Repeat"], pending["End Repeat"])
                assertSameFrame(before["Repeat This Measure"], pending["Cancel"])
                assertSameFrame(before["Done"], pending["Done"])
                XCTAssertEqual(probe.gridHeight, originalHeight, accuracy: 0.5)
                XCTAssertTrue(try action("End Repeat", in: mounted).element.accessibilityTraits.contains(.selected))
                try assertCaptions(probe.labels, in: mounted)
                attach(mounted, name: "Repeat end \(Int(width)) \(textSize)")

                try await activate("End Repeat", in: mounted)
                XCTAssertFalse(probe.choosingEnd)
                let completed = try await assertGrid(probe, in: mounted)
                for label in probe.labels { assertSameFrame(before[label], completed[label]) }
                try await activate("Start Repeat", in: mounted)
                try await activate("Cancel", in: mounted)
                XCTAssertFalse(probe.choosingEnd)
                try await activate("Done", in: mounted)
                XCTAssertEqual(probe.actions, ["Start Repeat", "End Repeat", "Start Repeat", "Cancel", "Done"])
            }
        }
    }

    func testUniformityOracleRejectsThePreviousMixedSizingContainer() async throws {
        let probe = ActionGridProbe(kind: .measures)
        let mounted = try await mount(probe, width: 1_160, textSize: .large, legacy: true)
        defer { mounted.close() }
        let frames = try await settledFrames(probe.labels, in: mounted)
        // The former fixed-width insertion row and flexible deletion/Done row
        // use the same production controls. This is an executable negative
        // fixture for the geometry oracle, not an intentionally failing test.
        XCTAssertFalse(uniformityProblems(frames).isEmpty,
            "The oracle must reject the historical mixture of fixed insertion faces and expanding deletion/Done faces")
        attach(mounted, name: "Historical mixed-sizing negative fixture")
    }

    private func assertGrid(_ probe: ActionGridProbe, in mounted: Mounted,
        file: StaticString = #filePath, line: UInt = #line) async throws -> [String: CGRect] {
        let frames = try await settledFrames(probe.labels, in: mounted)
        XCTAssertTrue(uniformityProblems(frames).isEmpty,
            uniformityProblems(frames).joined(separator: "\n"), file: file, line: line)
        let bounds = mounted.host.view.bounds
        let cell = try XCTUnwrap(frames["Done"], file: file, line: line)
        XCTAssertEqual(cell.width, 110, accuracy: 0.5, file: file, line: line)
        XCTAssertGreaterThanOrEqual(cell.height, 62 - 0.5, file: file, line: line)
        for label in probe.labels {
            let node = try action(label, in: mounted)
            let frame = try XCTUnwrap(frames[label], file: file, line: line)
            XCTAssertTrue(node.isEnabled, label, file: file, line: line)
            XCTAssertTrue(bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame),
                "\(label) must fit inside the actual hosted component surface: \(frame), \(bounds)", file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.width, 44, label, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.height, 44, label, file: file, line: line)
        }
        let ordered = frames.values.sorted { a, b in
            abs(a.minY - b.minY) < 0.5 ? a.minX < b.minX : a.minY < b.minY
        }
        for (index, frame) in ordered.enumerated() {
            for other in ordered.dropFirst(index + 1) {
                XCTAssertTrue(frame.insetBy(dx: 0.5, dy: 0.5).intersection(other).isEmpty,
                    "Action faces must not overlap: \(frame), \(other)", file: file, line: line)
            }
        }
        let rows = Dictionary(grouping: frames.map { (label: $0.key, frame: $0.value) }) {
            Int(($0.frame.minY * 2).rounded())
        }
        for row in rows.values {
            let row = row.sorted { $0.frame.minX < $1.frame.minX }
            for index in row.indices.dropFirst() {
                let previous = row[index - 1]
                let current = row[index]
                let slotDistance = probe.slotIndex(for: current.label) - probe.slotIndex(for: previous.label)
                XCTAssertGreaterThan(slotDistance, 0, file: file, line: line)
                let expectedGap = CGFloat(slotDistance - 1) * (110 + 8) + 8
                XCTAssertEqual(current.frame.minX - previous.frame.maxX, expectedGap, accuracy: 0.5,
                    "Consecutive slots keep an 8pt gap; hidden actions retain their full reserved slots", file: file, line: line)
            }
        }
        if !probe.choosingEnd {
            for row in rows.values {
                let minX = try XCTUnwrap(row.map { $0.frame.minX }.min())
                let maxX = try XCTUnwrap(row.map { $0.frame.maxX }.max())
                XCTAssertEqual((minX + maxX) / 2, bounds.midX, accuracy: 0.5,
                    "Each wrapped row is centered without stretching its cells", file: file, line: line)
            }
        }
        return frames
    }

    private func uniformityProblems(_ frames: [String: CGRect]) -> [String] {
        guard let reference = frames["Done"] else { return ["Missing actual Done button"] }
        return frames.sorted { $0.key < $1.key }.compactMap { label, frame in
            guard abs(frame.width - reference.width) > 0.5 || abs(frame.height - reference.height) > 0.5 else { return nil }
            return "\(label) \(frame.size) differs from Done \(reference.size)"
        }
    }

    private func assertSameFrame(_ before: CGRect?, _ after: CGRect?,
        file: StaticString = #filePath, line: UInt = #line) {
        guard let before, let after else {
            XCTFail("Both real action frames are required", file: file, line: line); return
        }
        XCTAssertEqual(after.minX, before.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(after.minY, before.minY, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(after.width, before.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(after.height, before.height, accuracy: 0.5, file: file, line: line)
    }

    private func assertCaptions(_ labels: [String], in mounted: Mounted,
        file: StaticString = #filePath, line: UInt = #line) throws {
        let image = screenshot(mounted.window)
        for label in labels {
            guard let caption = EditorActionPictograph.resolve(title: label)?.hybridCaption else { continue }
            let frame = try action(label, in: mounted).frame(in: mounted.window)
            let textWidth = frame.width - 16
            // Independent, unclipped full-text measurement uses the production
            // caption's explicit system font, not the fixture's inherited font.
            let reference = UIHostingController(rootView: Text(caption)
                .font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                .frame(width: textWidth).environment(\.dynamicTypeSize, mounted.textSize))
            let size = reference.sizeThatFits(in: CGSize(width: textWidth, height: 10_000))
            XCTAssertGreaterThan(size.height, 0, file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.height + 0.5, 26 + 2 + size.height + 8,
                "\(caption)'s full wrapped caption must fit with its picture and padding", file: file, line: line)
            let band = CGRect(x: frame.minX + 8, y: frame.midY + 14 - size.height / 2,
                width: textWidth, height: size.height)
            XCTAssertTrue(frame.insetBy(dx: 7.5, dy: 3.5).contains(band),
                "The caption must stay inside the clipped action face", file: file, line: line)
            let background = CGRect(x: frame.minX + 3, y: band.minY, width: 3, height: band.height)
            let foreground = try contrastPixelCount(image, band: band, background: background)
            XCTAssertGreaterThan(foreground, 20,
                "The real \(label) caption must paint below its picture, rather than existing only as an AX label", file: file, line: line)
        }
    }

    private func contrastPixelCount(_ image: UIImage, band: CGRect, background: CGRect) throws -> Int {
        func rgba(_ rect: CGRect) throws -> [UInt8] {
            let cg = try XCTUnwrap(image.cgImage?.cropping(to: rect.integral))
            var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: cg.width, height: cg.height,
                    bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                return true
            }
            XCTAssertTrue(drawn)
            return bytes
        }
        let blank = try rgba(background)
        let median = (0..<3).map { channel -> Int in
            let values = stride(from: channel, to: blank.count, by: 4).map { Int(blank[$0]) }.sorted()
            return values[values.count / 2]
        }
        let text = try rgba(band)
        return stride(from: 0, to: text.count, by: 4).filter { index in
            text[index + 3] > 40 && (0..<3).map { abs(Int(text[index + $0]) - median[$0]) }.max()! > 45
        }.count
    }

    private func mount(_ probe: ActionGridProbe, width: CGFloat, textSize: DynamicTypeSize,
        legacy: Bool = false) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first { $0.isKeyWindow }
        let host = AppearingHost(rootView: ActionGridHarness(probe: probe, legacy: legacy)
            .font(.custom("FinaleJazzText", size: 30))
            .environment(\.dynamicTypeSize, textSize)
            .environment(\.accessibilityEnabled, true)
            .environment(\.colorScheme, .light)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 1_400)
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, host: host, previous: previous, textSize: textSize)
        addTeardownBlock { @MainActor in mounted.close() }
        try await wait(mounted) { host.hasAppeared && window.isKeyWindow }
        XCTAssertEqual(window.bounds.width, width, accuracy: 0.5)
        XCTAssertEqual(host.view.bounds.width, width, accuracy: 0.5,
            "Layout assertions must use the width actually assigned to the native host")
        return mounted
    }

    private func settledFrames(_ labels: [String], in mounted: Mounted) async throws -> [String: CGRect] {
        var previous: [String: CGRect] = [:]
        try await wait(mounted) {
            var current: [String: CGRect] = [:]
            for label in labels {
                guard let node = try NativeAccessibilityLookup.matching(label, in: mounted.window, buttonsOnly: true).first else { return false }
                current[label] = node.frame(in: mounted.window)
            }
            let stable = current == previous && current.values.allSatisfy { !$0.isEmpty }
            previous = current
            return stable
        }
        // Press acknowledgement lasts 140ms; do not sample its transient face.
        try await Task.sleep(for: .milliseconds(180))
        mounted.window.layoutIfNeeded()
        mounted.window.layer.displayIfNeeded()
        return try Dictionary(uniqueKeysWithValues: labels.map {
            ($0, try action($0, in: mounted).frame(in: mounted.window))
        })
    }

    private func action(_ label: String, in mounted: Mounted) throws -> NativeAccessibilityLookup.Node {
        try XCTUnwrap(try NativeAccessibilityLookup.matching(label, in: mounted.window, buttonsOnly: true).first,
            "Missing actual \(label) button")
    }

    private func activate(_ label: String, in mounted: Mounted) async throws {
        let node = try action(label, in: mounted)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate(), "Activate actual \(label) button") }
        await Task.yield()
        mounted.window.layoutIfNeeded()
    }

    private func wait(_ mounted: Mounted, condition: () throws -> Bool) async throws {
        for _ in 0..<40 {
            mounted.window.layoutIfNeeded()
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Hosted action controls did not settle")
        throw GridFailure.didNotSettle
    }

    private func screenshot(_ window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func attach(_ mounted: Mounted, name: String) {
        let image = XCTAttachment(image: screenshot(mounted.window))
        image.name = name; image.lifetime = .keepAlways; add(image)
        let scene = mounted.window.windowScene?.coordinateSpace.bounds ?? .zero
        let details = XCTAttachment(string: "Hosted component bounds: \(mounted.host.view.bounds). Foreground scene: \(scene). Dynamic type: \(mounted.textSize). This verifies component layout at the assigned width, not physical screen reachability beyond the scene.")
        details.name = "\(name) surface qualification"; details.lifetime = .keepAlways; add(details)
    }

    private struct Mounted {
        let window: UIWindow
        let host: UIViewController
        let previous: UIWindow?
        let textSize: DynamicTypeSize
        func close() {
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }
    }
    private final class AppearingHost<Content: View>: UIHostingController<Content> {
        var hasAppeared = false
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
    }
    private enum GridFailure: Error { case didNotSettle }
}

@MainActor
private final class ActionGridProbe: ObservableObject {
    enum Kind { case measures, repeats }
    let kind: Kind
    let resetsBarline: Bool
    @Published var choosingEnd = false
    var actions: [String] = []
    var gridHeight: CGFloat = 0

    init(kind: Kind, resetsBarline: Bool = false) {
        self.kind = kind; self.resetsBarline = resetsBarline
    }
    var singleDeleteTitle: String { resetsBarline ? "Reset Barline…" : "Delete Measure…" }
    var insertionLabels: [String] {
        ["Add Inside Repeat", "Add After Repeat", "Add bar stack", "Add opening bar", "Add double bar"]
    }
    var labels: [String] {
        if choosingEnd { return [kind == .measures ? "Delete To" : "End Repeat", "Cancel", "Done"] }
        if kind == .measures { return insertionLabels + ["Delete Range…", singleDeleteTitle, "Done"] }
        return ["Start Repeat", "Repeat This Measure", "Remove Repeat", "Add Ending", "Edit Ending…", "Remove Ending", "Done"]
    }
    func slotIndex(for title: String) -> Int {
        if kind == .measures {
            if let insertion = insertionLabels.firstIndex(of: title) { return insertion }
            if title == "Delete Range…" || title == "Delete To" { return 5 }
            if title == singleDeleteTitle || title == "Cancel" { return 6 }
            return 7
        }
        switch title {
        case "Start Repeat", "End Repeat": return 0
        case "Repeat This Measure", "Cancel": return 1
        case "Remove Repeat": return 2
        case "Add Ending": return 3
        case "Edit Ending…": return 4
        case "Remove Ending": return 5
        default: return 6
        }
    }
    func perform(_ title: String) {
        actions.append(title)
        if title == "Delete Range…" || title == "Start Repeat" { choosingEnd = true }
        else if title == "Cancel" || title == "End Repeat" { choosingEnd = false }
    }
}

@MainActor
private struct ActionGridHarness: View {
    @ObservedObject var probe: ActionGridProbe
    let legacy: Bool

    var body: some View {
        Group {
            if legacy {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(probe.insertionLabels, id: \.self) { title in
                            action(title).frame(width: 110)
                        }
                    }
                    HStack(spacing: 8) { deletionActions; done.fixedSize() }
                }
                .frame(maxWidth: .infinity)
            } else {
                EditorToolActionGrid(preferredWidth: 110, minimumHeight: 62, spacing: 8) {
                    if probe.kind == .measures {
                        ForEach(probe.insertionLabels, id: \.self) { title in
                            action(title).opacity(probe.choosingEnd ? 0 : 1)
                                .accessibilityHidden(probe.choosingEnd)
                        }
                        deletionActions
                    } else {
                        repeatActions
                    }
                    done
                }
            }
        }
        .background(GeometryReader { geometry in
            Color.clear.preference(key: GridHeightPreference.self, value: geometry.size.height)
        })
        .onPreferenceChange(GridHeightPreference.self) { probe.gridHeight = $0 }
        .padding(.top, 20)
    }

    private var deletionActions: some View {
        Group {
            action(probe.choosingEnd ? "Delete To" : "Delete Range…",
                alternate: probe.choosingEnd ? "Delete Range…" : "Delete To",
                selected: probe.choosingEnd, destructive: true)
            action(probe.choosingEnd ? "Cancel" : probe.singleDeleteTitle,
                alternate: probe.choosingEnd ? probe.singleDeleteTitle : "Cancel",
                destructive: !probe.choosingEnd)
        }
    }

    private var repeatActions: some View {
        Group {
            action(probe.choosingEnd ? "End Repeat" : "Start Repeat",
                alternate: probe.choosingEnd ? "Start Repeat" : "End Repeat", selected: probe.choosingEnd)
            action(probe.choosingEnd ? "Cancel" : "Repeat This Measure",
                alternate: probe.choosingEnd ? "Repeat This Measure" : "Cancel")
            ForEach(["Remove Repeat", "Add Ending", "Edit Ending…", "Remove Ending"], id: \.self) { title in
                action(title).opacity(probe.choosingEnd ? 0 : 1)
                    .accessibilityHidden(probe.choosingEnd)
            }
        }
    }

    private func action(_ title: String, alternate: String? = nil,
        selected: Bool = false, destructive: Bool = false) -> some View {
        EditorToolActionButton(title: title, systemImage: nil, isSelected: selected,
            isDestructive: destructive, isTourHighlighted: false, isDisabled: false,
            sizingLabel: alternate.map { (title: $0, systemImage: nil) }, fillsAvailableWidth: true,
            action: { probe.perform(title) })
    }

    private var done: some View {
        Button { probe.perform("Done") } label: {
            EditorPictographLabel(title: "Done", systemImage: "checkmark")
        }
        .buttonStyle(ActiveToolDoneButtonStyle())
        .accessibilityLabel("Done")
    }
}

private struct GridHeightPreference: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
#endif
