import Foundation
#if canImport(UIKit) && canImport(PencilKit) && canImport(Vision)
import CoreGraphics
import PencilKit
import UIKit
import Vision
#endif

enum HeaderHandwritingRecognitionError: Error, Equatable {
    case invalidDrawing, emptyDrawing, tooLarge, busy, unavailable

    var userMessage: String {
        switch self {
        case .invalidDrawing: return "This header's handwriting could not be opened. Your original header is unchanged."
        case .emptyDrawing: return "Write a header first, then choose Convert to Text."
        case .tooLarge: return "This header is too large to convert in one request. The original handwriting is unchanged."
        case .busy: return "The previous header conversion is finishing. Try again in a moment."
        case .unavailable: return "On-device header recognition is unavailable here. The original handwriting is unchanged."
        }
    }
}

/// A separate on-device general-text recognizer. No chord recognizer, network
/// client, logging of handwriting/text, or automatic writing callback is used.
actor HeaderHandwritingRecognizer {
    static let shared = HeaderHandwritingRecognizer()
    private var isRunning = false
    static let maximumArchiveBytes = 8 * 1_024 * 1_024
    static let maximumStrokes = 2_000
    static let maximumPoints = 200_000
    static let maximumLines = 80

    func recognize(drawingData: Data) async throws -> HeaderTextRecognitionOutput {
        guard !isRunning else { throw HeaderHandwritingRecognitionError.busy }
        isRunning = true
        defer { isRunning = false }
        try Task.checkCancellation()
        guard drawingData.count <= Self.maximumArchiveBytes else { throw HeaderHandwritingRecognitionError.tooLarge }
        #if canImport(UIKit) && canImport(PencilKit) && canImport(Vision)
        let drawing = try Self.decodedDrawing(drawingData)
        // PKStrokeRecognizer is public in the installed iOS27 SDK. Older
        // systems use Vision's accurate image request, also entirely on device.
        // The module-version floor is verified from this SDK's public
        // swiftinterface. Runtime availability alone cannot compile against
        // an older SDK (the repository also supports Xcode26.6 CI).
        #if canImport(PencilKit, _version: "622.1.2")
        if #available(iOS 27.0, *) {
            let recognizer = PKStrokeRecognizer()
            await recognizer.updateDrawing(drawing)
            try Task.checkCancellation()
            let text = await recognizer.recognizedText()
            try Task.checkCancellation()
            let lines = HeaderTextConversionDraft.normalizedLines([text ?? ""])
            if !lines.isEmpty {
                guard lines.count <= Self.maximumLines else { throw HeaderHandwritingRecognitionError.tooLarge }
                return HeaderTextRecognitionOutput(lines: lines, engine: .pencilKit)
            }
        }
        #endif
        return try recognizeWithVision(drawing)
        #else
        throw HeaderHandwritingRecognitionError.unavailable
        #endif
    }

    #if canImport(UIKit) && canImport(PencilKit) && canImport(Vision)
    /// Decoding never normalizes or writes the original persistent archive.
    static func decodedDrawing(_ data: Data) throws -> PKDrawing {
        guard data.count <= maximumArchiveBytes else { throw HeaderHandwritingRecognitionError.tooLarge }
        guard !data.isEmpty, let drawing = try? PKDrawing(data: data) else {
            throw HeaderHandwritingRecognitionError.invalidDrawing
        }
        guard !drawing.strokes.isEmpty else { throw HeaderHandwritingRecognitionError.emptyDrawing }
        guard drawing.strokes.count <= maximumStrokes else { throw HeaderHandwritingRecognitionError.tooLarge }
        var pointCount = 0
        for stroke in drawing.strokes {
            pointCount += stroke.path.count
            guard pointCount <= maximumPoints else { throw HeaderHandwritingRecognitionError.tooLarge }
        }
        let box = drawing.bounds
        guard !box.isNull, !box.isInfinite, box.width > 0, box.height > 0,
              [box.minX, box.minY, box.maxX, box.maxY].allSatisfy(\.isFinite) else {
            throw HeaderHandwritingRecognitionError.invalidDrawing
        }
        guard box.width <= 16_000, box.height <= 16_000 else { throw HeaderHandwritingRecognitionError.tooLarge }
        return drawing
    }

    private func recognizeWithVision(_ drawing: PKDrawing) throws -> HeaderTextRecognitionOutput {
        try Task.checkCancellation()
        // Rasterize only a private copy, with bounded pixel dimensions and an
        // opaque white background. Source PKDrawing bytes remain untouched.
        let rasterDrawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(drawing)
        let bounds = rasterDrawing.bounds.insetBy(dx: -12, dy: -12)
        let scale = min(CGFloat(3), 2_400 / max(bounds.width, bounds.height))
        guard let ink = rasterDrawing.image(from: bounds, scale: scale).cgImage,
              let context = CGContext(data: nil, width: ink.width, height: ink.height,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw HeaderHandwritingRecognitionError.invalidDrawing
        }
        let frame = CGRect(x: 0, y: 0, width: CGFloat(ink.width), height: CGFloat(ink.height))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(frame)
        context.draw(ink, in: frame)
        guard let image = context.makeImage() else { throw HeaderHandwritingRecognitionError.invalidDrawing }
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        // Names and chart-specific titles should remain suggestions rather
        // than being rewritten to dictionary words before the user reviews.
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try handler.perform([request])
        try Task.checkCancellation()
        let observations = (request.results ?? []).sorted {
            if $0.boundingBox.midY != $1.boundingBox.midY { return $0.boundingBox.midY > $1.boundingBox.midY }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }
        let lines = HeaderTextConversionDraft.normalizedLines(observations.compactMap {
            $0.topCandidates(1).first?.string
        })
        guard lines.count <= Self.maximumLines else { throw HeaderHandwritingRecognitionError.tooLarge }
        return HeaderTextRecognitionOutput(lines: lines, engine: .vision)
    }
    #endif
}
