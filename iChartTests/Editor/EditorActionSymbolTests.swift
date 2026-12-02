#if canImport(UIKit)
import SwiftUI
import UIKit
import XCTest
@testable import iChart

@MainActor
final class EditorActionSymbolTests: XCTestCase {
    func testConfirmationAndDismissalActionsKeepTheirNativeSymbolImages() throws {
        for title in ["Apply", "Done", "Save", "Confirm", "Use Ending", "Cancel", "Close"] {
            let pictograph = try XCTUnwrap(EditorActionPictograph.resolve(title: title))
            let symbolName = try XCTUnwrap(pictograph.compactActionSymbolName)
            XCTAssertEqual(symbolName, ["Cancel", "Close"].contains(title) ? "xmark" : "checkmark")
            let image = pictograph.templateImage
            XCTAssertTrue(image.isSymbolImage, "The image must retain its native symbol rendering")
            XCTAssertEqual(image.renderingMode, .alwaysTemplate)
            XCTAssertLessThanOrEqual(max(image.size.width, image.size.height), 24)
        }
        for name in ["checkmark.circle", "checkmark.circle.fill", "xmark.circle", "xmark.circle.fill"] {
            let pictograph = EditorActionPictograph.systemSymbol(name)
            XCTAssertEqual(pictograph.compactActionSymbolName, name)
            XCTAssertTrue(pictograph.templateImage.isSymbolImage)
        }
        XCTAssertNil(EditorActionPictograph.manualRender.compactActionSymbolName)
        XCTAssertNil(EditorActionPictograph.addMeasureAfter.compactActionSymbolName)
    }

    func testSwiftUISymbolArtworkStaysSmallAndProportionalInsideTheExistingSlot() throws {
        for title in ["Apply", "Cancel"] {
            let source = try XCTUnwrap(EditorActionPictograph.resolve(title: title)).templateImage
            for scale: CGFloat in [1, 3] {
                let renderer = ImageRenderer(content: EditorPictographLabel(title: title)
                    .foregroundStyle(Color.black)
                    .environment(\.colorScheme, .light))
                renderer.scale = scale
                let image = try XCTUnwrap(renderer.uiImage)
                XCTAssertEqual(image.size.width, 52, accuracy: 0.1)
                XCTAssertEqual(image.size.height, 32, accuracy: 0.1)
                let bounds = try paintedBounds(image)
                XCTAssertLessThanOrEqual(max(bounds.width, bounds.height), 22)
                XCTAssertGreaterThan(min(bounds.width, bounds.height), 8)
                XCTAssertEqual(bounds.width / bounds.height, source.size.width / source.size.height, accuracy: 0.2)
            }
        }
    }

    func testPencilButtonsRetainTheFullTargetAndActionAroundSmallSymbols() async throws {
        for title in ["Done", "Cancel"] {
            for style in [PencilOnlyActionButton.Style.plain, .bordered, .borderedProminent] {
                var actionCount = 0
                let host = UIHostingController(rootView: PencilOnlyActionButton(title: title, style: style) {
                    actionCount += 1
                }.frame(width: 44, height: 44))
                let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 160))
                window.rootViewController = host
                window.makeKeyAndVisible()
                defer { window.isHidden = true }
                window.layoutIfNeeded()
                host.view.layoutIfNeeded()
                for _ in 0..<20 where descendants(host.view).compactMap({ $0 as? PencilOnlyUIButton }).first == nil {
                    try await Task.sleep(nanoseconds: 25_000_000)
                    window.layoutIfNeeded()
                    host.view.layoutIfNeeded()
                }
                let button = try XCTUnwrap(descendants(host.view).compactMap { $0 as? PencilOnlyUIButton }.first)
                button.layoutIfNeeded()
                XCTAssertEqual(button.accessibilityLabel, title)
                XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
                XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
                XCTAssertGreaterThanOrEqual(button.intrinsicContentSize.height, 44)
                XCTAssertTrue(try XCTUnwrap(button.configuration?.image).isSymbolImage)
                let expectedSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold, scale: .medium)
                XCTAssertTrue(try XCTUnwrap(button.configuration?.preferredSymbolConfigurationForImage)
                    .isEqual(to: expectedSymbolConfiguration))
                let imageView = try XCTUnwrap(button.imageView)
                let imageFrame = imageView.frame
                XCTAssertLessThanOrEqual(max(imageFrame.width, imageFrame.height), 24)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 3
                format.opaque = false
                let paintedImage = UIGraphicsImageRenderer(size: imageView.bounds.size, format: format).image { context in
                    imageView.layer.render(in: context.cgContext)
                }
                let painted = try paintedBounds(paintedImage)
                XCTAssertLessThanOrEqual(max(painted.width, painted.height), 22)
                XCTAssertGreaterThan(min(painted.width, painted.height), 8)
                for x in [CGFloat(1), button.bounds.width - 1] {
                    for y in [CGFloat(1), button.bounds.height - 1] {
                        XCTAssertTrue(button.point(inside: CGPoint(x: x, y: y), with: nil))
                    }
                }
                button.sendActions(for: .touchUpInside)
                XCTAssertEqual(actionCount, 1)
            }
        }
    }

    func testTextAndAddTextUseTheSamePlainAaArtwork() throws {
        let text = try XCTUnwrap(EditorActionPictograph.text.templateImage.pngData())
        let addText = try XCTUnwrap(EditorActionPictograph.addText.templateImage.pngData())
        let editText = try XCTUnwrap(EditorActionPictograph.editText.templateImage.pngData())
        XCTAssertEqual(text, addText)
        XCTAssertNotEqual(text, editText, "Edit Text retains its pencil badge")
    }

    func testRepeatHybridCaptionsKeepTheActionMeaningConcise() throws {
        for (title, caption) in [
            ("Start Repeat", "Start"), ("End Repeat", "End Repeat"), ("Repeat This Measure", "1 bar"),
            ("Remove Repeat", "Delete"), ("Add Ending", "Add Ending"),
            ("Edit Ending…", "Edit Ending"), ("Delete Ending", "Delete Ending")
        ] {
            XCTAssertEqual(try XCTUnwrap(EditorActionPictograph.resolve(title: title)).hybridCaption, caption)
        }
    }

    private func descendants(_ view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func paintedBounds(_ image: UIImage) throws -> CGRect {
        let cgImage = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        let success = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cgImage.width, height: cgImage.height,
                bitsPerComponent: 8, bytesPerRow: cgImage.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
            return true
        }
        XCTAssertTrue(success)
        let painted = stride(from: 0, to: bytes.count, by: 4).filter { bytes[$0 + 3] > 127 }
        let xs = painted.map { ($0 / 4) % cgImage.width }
        let ys = painted.map { ($0 / 4) / cgImage.width }
        let minX = try XCTUnwrap(xs.min()), maxX = try XCTUnwrap(xs.max())
        let minY = try XCTUnwrap(ys.min()), maxY = try XCTUnwrap(ys.max())
        return CGRect(x: CGFloat(minX) / image.scale, y: CGFloat(minY) / image.scale,
            width: CGFloat(maxX - minX + 1) / image.scale, height: CGFloat(maxY - minY + 1) / image.scale)
    }
}
#endif
