#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Render-only receipts for the shipping review screen. These fixtures do not
/// exercise touch, typing, physical Scribble, saving, or body AX availability.
@MainActor
final class PDFImportedCueRenderingTests: XCTestCase {
    func testRegularReviewRendersSeparatedImportedCues() async throws {
        try await renderReview(narrow: false, dynamicTypeSize: .large)
    }

    func testNarrowLargerTextReviewRendersSeparatedImportedCues() async throws {
        try await renderReview(narrow: true, dynamicTypeSize: .xxxLarge)
    }

    private func renderReview(narrow: Bool, dynamicTypeSize: DynamicTypeSize) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "pdf-cue-render-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Synthetic retained captions.pdf")
        let original = fixturePDF()
        try original.write(to: url)

        // This is a fixture precondition, not an injected draft. The real view
        // below independently reads this same PDF through its normal .task.
        let draft = try await PDFEditableChartReader.read(from: url, title: "Synthetic retained captions")
        XCTAssertEqual(draft.rows, [["Cadd9", "Em7"], ["Fmaj7", "G7"]])
        XCTAssertEqual(draft.importedCues.map(\.text).sorted(), ["4x", "Intro"])
        XCTAssertEqual(draft.importedRepeatRanges, [PDFImportedRepeatRange(
            start: .init(rowIndex: 0, measureIndex: 0),
            end: .init(rowIndex: 1, measureIndex: 1))])
        XCTAssertTrue(draft.rows.flatMap { $0 }.allSatisfy {
            !$0.contains("4x") && !$0.contains("Intro")
        }, "Source captions must not become chord input")

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let sceneBounds = scene.coordinateSpace.bounds
        let width: CGFloat = narrow ? min(390, sceneBounds.width) : min(820, sceneBounds.width)
        let height: CGFloat = min(narrow ? 700 : 1024, sceneBounds.height)
        if !narrow {
            XCTAssertGreaterThanOrEqual(width, 740, "The regular fixture must exercise the split review layout")
        }
        let previousWindow = scene.windows.first(where: \.isKeyWindow)
        let review = PDFEditableChartReviewView(url: url, title: "Synthetic retained captions",
            sourcePDFLibraryItemID: UUID(), onSave: { _ in
                XCTFail("Render-only review must not invoke Save")
                return false
            })
            .environment(\.accessibilityEnabled, true)
            .environment(\.dynamicTypeSize, dynamicTypeSize)
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let host = CueRenderingHostingController(rootView: review)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: sceneBounds.origin, size: CGSize(width: width, height: height))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let mounted = Mounted(window: window, previousWindow: previousWindow)
        defer { mounted.close() }
        addTeardownBlock { @MainActor in mounted.close() }

        try await waitUntil {
            window.layoutIfNeeded()
            return host.hasAppeared && window.isKeyWindow && host.view.window === window
        }
        let save = try await enabledSave(in: window)
        window.layoutIfNeeded()
        XCTAssertEqual(window.bounds.width, width, accuracy: 0.5)
        XCTAssertEqual(window.bounds.height, height, accuracy: 0.5)
        XCTAssertEqual(host.view.bounds.width, width, accuracy: 0.5)
        XCTAssertEqual(host.view.bounds.height, height, accuracy: 0.5)
        let saveFrame = save.frame(in: window)
        XCTAssertFalse(saveFrame.isEmpty)
        XCTAssertTrue(window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(saveFrame),
            "The real enabled Save toolbar control must fit within the tested viewport")
        attach(window, name: narrow ? "Narrow 390 larger text" : "Regular split review",
            details: "window=\(window.bounds); host=\(host.view.bounds); Save=\(saveFrame); dynamicType=\(dynamicTypeSize)")
        XCTAssertEqual(try Data(contentsOf: url), original, "Rendering must preserve the source PDF bytes")
    }

    private func enabledSave(in window: UIWindow) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<80 {
            window.layoutIfNeeded()
            if let save = try NativeAccessibilityLookup.nodes(in: window).first(where: {
                $0.identifier == "pdf.editable-chart.save" && $0.isButton && $0.isEnabled
                    && !$0.frame(in: window).isEmpty
                    && !$0.frame(in: window).intersection(window.bounds).isEmpty
            }) {
                return save
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(window, name: "Missing loaded Save", details: "window=\(window.bounds)")
        XCTFail("The real review did not finish loading with an enabled Save control")
        throw RenderFailure.missingEnabledSave
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<80 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(condition(), "The direct-root host must appear in the key window")
        if !condition() { throw RenderFailure.hostDidNotAppear }
    }

    private func attach(_ window: UIWindow, name: String, details: String) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let screenshot = XCTAttachment(image: image)
        screenshot.name = "PDF retained captions — \(name)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let geometry = XCTAttachment(string: details)
        geometry.name = "PDF retained captions geometry — \(name)"
        geometry.lifetime = .keepAlways
        add(geometry)
    }

    private func fixturePDF() -> Data {
        let spans: [(String, Int, Int)] = [
            ("Intro", 36, 744),
            ("Opening repeat bar line", 36, 720),
            ("Bar 1, c Add 9", 36, 720),
            ("4x", 75, 700),
            ("Bar 2, e Minor 7", 322, 720),
            ("Bar Line", 455, 720),
            ("Bar 3, f Major 7", 36, 600),
            ("Bar Line", 145, 600),
            ("Bar 4, g 7", 322, 600),
            ("Closing repeat bar line", 455, 600)
        ]
        var commands = spans.map {
            "BT /F1 10 Tf 3 Tr 1 0 0 1 \($0.1) \($0.2) Tm (\(escaped($0.0))) Tj ET"
        }
        // Visible reference text is deliberately separate from the mode-3
        // descriptions. The Original PDF pane therefore has a readable source.
        for (text, x, y) in [("Intro", 50, 744), ("Cadd9", 50, 715),
                              ("4x", 250, 695), ("Em7", 336, 715),
                              ("Fmaj7", 50, 595), ("G7", 336, 595)] {
            commands.append("BT /F1 15 Tf 0 Tr 1 0 0 1 \(x) \(y) Tm (\(escaped(text))) Tj ET")
        }
        for y in [690, 570] {
            for x in [36, 314, 574] {
                commands.append("0.8 w \(x) \(y) m \(x) \(y + 48) l S")
            }
        }
        commands.append("2 w 40 690 m 40 738 l S 570 570 m 570 618 l S")
        for (x, y) in [(46, 709), (46, 719), (562, 589), (562, 599)] {
            commands.append("\(x) \(y) 2 2 re f")
        }
        commands.append("BT /F1 10 Tf 0 Tr 1 0 0 1 36 768 Tm (Synthetic retained captions) Tj ET")
        commands.append("BT /F1 10 Tf 0 Tr 1 0 0 1 36 28 Tm (Made with iReal Pro) Tj ET")
        let stream = commands.joined(separator: "\n")
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream"
        ]
        var bytes = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(bytes.count)
            bytes.append(Data("\(index + 1) 0 obj\n\(object)\nendobj\n".utf8))
        }
        let xref = bytes.count
        bytes.append(Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n".utf8))
        for offset in offsets {
            bytes.append(Data(String(format: "%010llu 00000 n \n", UInt64(offset)).utf8))
        }
        bytes.append(Data("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n".utf8))
        return bytes
    }

    private func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
    }

    private enum RenderFailure: Error { case missingEnabledSave, hostDidNotAppear }

    private final class Mounted {
        let window: UIWindow
        let previousWindow: UIWindow?
        private var isClosed = false

        init(window: UIWindow, previousWindow: UIWindow?) {
            self.window = window
            self.previousWindow = previousWindow
        }

        func close() {
            guard !isClosed else { return }
            isClosed = true
            window.endEditing(true)
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKeyAndVisible()
        }
    }
}

@MainActor
private final class CueRenderingHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
#endif
