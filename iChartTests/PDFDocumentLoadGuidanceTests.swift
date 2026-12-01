#if canImport(UIKit) && canImport(PDFKit)
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class PDFDocumentLoadGuidanceTests: XCTestCase {
    func testMissingUnreadableAndLockedPDFsShowGuidanceAndRecoverWhenURLChanges() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let validURL = try fixturePDF(in: root)
        let validBytes = try Data(contentsOf: validURL)
        let corruptURL = root.appendingPathComponent("Unreadable.pdf")
        let corruptBytes = Data("Disposable non-PDF fixture".utf8)
        try corruptBytes.write(to: corruptURL)
        let lockedURL = root.appendingPathComponent("Locked.pdf")
        let document = try XCTUnwrap(PDFDocument(url: validURL))
        let lockedBytes = try XCTUnwrap(document.dataRepresentation(options: [
            PDFDocumentWriteOption.userPasswordOption: "fixture-password",
            PDFDocumentWriteOption.ownerPasswordOption: "fixture-owner"
        ]))
        try lockedBytes.write(to: lockedURL)
        XCTAssertTrue(try XCTUnwrap(PDFDocument(url: lockedURL)).isLocked)

        for unavailableURL in [root.appendingPathComponent("Missing.pdf"), corruptURL, lockedURL] {
            let model = PDFLoadModel(url: unavailableURL,
                pageRequest: .init(number: 2, selectionID: 1))
            let host = UIHostingController(rootView: PDFLoadHarness(model: model))
            let window = try mount(host)
            defer { close(window) }
            let pdfView = try await waitForPDFView(in: window)
            let label = try unavailableLabel(in: pdfView)
            if unavailableURL == lockedURL {
                XCTAssertTrue(pdfView.document?.isLocked == true,
                    "Guidance must not discard PDFKit's existing locked document")
            } else {
                XCTAssertNil(pdfView.document)
            }
            XCTAssertFalse(label.isHidden)
            XCTAssertFalse(label.isUserInteractionEnabled, "The inline message must not intercept the surrounding controls")
            XCTAssertEqual(label.text, "This PDF couldn’t be opened. Return to PDFs and import a readable, unlocked copy.")
            XCTAssertFalse(label.frame.isEmpty)
            XCTAssertTrue(pdfView.bounds.contains(label.frame))

            model.url = validURL
            try await settle(window) {
                pdfView.document?.pageCount == 2 && label.isHidden
                    && pdfView.currentPage === pdfView.document?.page(at: 1)
            }
            let loaded = try XCTUnwrap(pdfView.document)
            XCTAssertEqual(loaded.pageCount, 2)
            XCTAssertTrue(label.isHidden, "A valid replacement must clear stale unavailable guidance")
            XCTAssertTrue(pdfView.currentPage === loaded.page(at: 1),
                "A URL change must still apply the existing source-page request")
            XCTAssertEqual(try Data(contentsOf: validURL), validBytes)
        }
        XCTAssertEqual(try Data(contentsOf: corruptURL), corruptBytes)
        XCTAssertEqual(try Data(contentsOf: lockedURL), lockedBytes)
    }

    func testValidPDFKeepsItsDocumentAndHonorsChangedPageRequestsWithoutShowingGuidance() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try fixturePDF(in: root)
        let originalBytes = try Data(contentsOf: url)
        let model = PDFLoadModel(url: url, pageRequest: nil)
        let host = UIHostingController(rootView: PDFLoadHarness(model: model))
        let window = try mount(host)
        defer { close(window) }
        let pdfView = try await waitForPDFView(in: window)
        let document = try XCTUnwrap(pdfView.document)
        let label = try unavailableLabel(in: pdfView)
        // Let PDFKit lay out its initially loaded pages before requesting a
        // destination; an immediate update can precede its first autoscale.
        try await Task.sleep(nanoseconds: 200_000_000)
        window.layoutIfNeeded()
        model.pageRequest = .init(number: 2, selectionID: 1)
        try await settle(window) { pdfView.currentPage === document.page(at: 1) }
        XCTAssertTrue(label.isHidden)

        model.refresh += 1
        try await Task.sleep(nanoseconds: 100_000_000)
        window.layoutIfNeeded()
        XCTAssertTrue(pdfView.document === document, "Unrelated view updates must not reopen a valid PDF")
        XCTAssertTrue(pdfView.currentPage === document.page(at: 1))

        model.pageRequest = .init(number: 1, selectionID: 2)
        try await settle(window) { pdfView.currentPage === document.page(at: 0) }
        for (number, selectionID) in [(0, 3), (99, 4)] {
            model.pageRequest = .init(number: number, selectionID: selectionID)
            model.refresh += 1
            try await Task.sleep(nanoseconds: 100_000_000)
            window.layoutIfNeeded()
            XCTAssertTrue(pdfView.document === document)
            XCTAssertTrue(pdfView.currentPage === document.page(at: 0))
            XCTAssertTrue(label.isHidden, "An invalid page request does not make a readable PDF unavailable")
        }
        XCTAssertEqual(try Data(contentsOf: url), originalBytes)
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func fixturePDF(in root: URL) throws -> URL {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            for page in 1...2 {
                context.beginPage()
                NSString(string: "Disposable PDF guidance fixture, page \(page)")
                    .draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            }
        }
        let url = root.appendingPathComponent("Readable.pdf")
        try data.write(to: url)
        return url
    }

    private func mount<Content: View>(_ host: UIHostingController<Content>) throws -> PDFLoadTestWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let window = PDFLoadTestWindow(windowScene: scene)
        window.previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        window.frame = scene.coordinateSpace.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    private func close(_ window: PDFLoadTestWindow) {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
        window.previousKeyWindow?.makeKeyAndVisible()
    }

    private func waitForPDFView(in window: UIWindow) async throws -> PDFView {
        try await settle(window) { self.descendants(window).contains { $0 is PDFView } }
        return try XCTUnwrap(descendants(window).compactMap { $0 as? PDFView }.first)
    }

    private func unavailableLabel(in view: UIView) throws -> UILabel {
        try XCTUnwrap(descendants(view).compactMap { $0 as? UILabel }.first {
            $0.accessibilityIdentifier == "pdf.document.unavailable"
        })
    }

    private func settle(_ window: UIWindow, until ready: () -> Bool) async throws {
        for _ in 0..<60 {
            window.layoutIfNeeded()
            if ready() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("The mounted PDF view did not reach the expected state")
    }

    private func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(descendants)
    }
}

@MainActor
private final class PDFLoadModel: ObservableObject {
    @Published var url: URL
    @Published var pageRequest: PDFDocumentView.PageRequest?
    @Published var refresh = 0

    init(url: URL, pageRequest: PDFDocumentView.PageRequest?) {
        self.url = url
        self.pageRequest = pageRequest
    }
}

private struct PDFLoadHarness: View {
    @ObservedObject var model: PDFLoadModel
    var body: some View {
        VStack {
            Text("Refresh \(model.refresh)")
            PDFDocumentView(url: model.url, pageRequest: model.pageRequest)
                .frame(width: 320, height: 480)
        }
    }
}

@MainActor
private final class PDFLoadTestWindow: UIWindow {
    weak var previousKeyWindow: UIWindow?
}
#endif
