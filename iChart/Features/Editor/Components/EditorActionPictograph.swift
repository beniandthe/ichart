#if canImport(UIKit)
import SwiftUI
import UIKit
import CoreText

/// Action meanings shared by toolbar, menu, sidebar and object controls.
/// Musical values are supplied separately; an unknown action remains readable.
enum EditorActionPictograph: Hashable {
    case select, writeAndRender, freeInk, measures, repeats
    case chord, barline, text, ending
    case startRepeat, endRepeat, repeatMeasure, removeRepeat
    case addEnding, editEnding, removeEnding, firstEnding, secondEnding, customEnding
    case startFirstEnding, startSecondEnding, endFirstEnding, endSecondEnding
    case addMeasureAfter, addInsideRepeat, addAfterRepeat, addMultipleMeasures, addMeasureAtBeginning
    case addDoubleBarline, deleteMeasure, deleteMeasureRange, confirmDeleteRange, resetBarline
    case startNewRow, joinRowAbove, moveToRowBelow, evenSystemMeasures, fillRow, mergeMeasures
    case addText, textAbove, textBelow, editText, larger, smaller, resetWidth, resetPosition
    case formMarkers, formMarker(RoadmapType)
    case timeSignature(numerator: Int, denominator: Int), customTimeSignature
    case keySignature, transpose, staffSpacing, header, typography, appearance, engraving
    case automaticRender, manualRender
    case applyMeasureCount, applyToNextTimeSignature, applyToEnd
    case manipulation(EditorManipulationPictograph)
    case systemSymbol(String)

    static let compactActionSymbolPointSize: CGFloat = 18

    var compactActionSymbolName: String? {
        guard case let .systemSymbol(name) = self else { return nil }
        switch name {
        case "checkmark", "checkmark.circle", "checkmark.circle.fill", "xmark", "xmark.circle", "xmark.circle.fill":
            return name
        default:
            return nil
        }
    }

    /// Concise captions for commands that benefit from a word and picture.
    /// The full action title remains the accessibility name.
    var hybridCaption: String? {
        switch self {
        case .measures: return "Measures"
        case .startRepeat: return "Start"
        case .endRepeat: return "End Repeat"
        case .repeatMeasure: return "1 bar"
        case .removeRepeat: return "Delete"
        case .addEnding: return "Add Ending"
        case .editEnding: return "Edit Ending"
        case .removeEnding: return "Delete Ending"
        case .endFirstEnding: return "End 1st"
        case .endSecondEnding: return "End 2nd"
        case .addMeasureAfter: return "Add bar after"
        case .addInsideRepeat: return "Add Inside Repeat"
        case .addAfterRepeat: return "Add After Repeat"
        case .addMultipleMeasures: return "Add bar stack"
        case .addMeasureAtBeginning: return "Add opening bar"
        case .addDoubleBarline: return "Add double bar"
        case .deleteMeasure: return "Delete Measure"
        case .deleteMeasureRange: return "Delete Range"
        case .confirmDeleteRange: return "Delete To"
        case .resetBarline: return "Reset Barline"
        case .startNewRow: return "Start New Row"
        case .joinRowAbove: return "Join Row Above"
        case .moveToRowBelow: return "Move to Row Below"
        case .evenSystemMeasures: return "Even System Measures"
        case .fillRow: return "Fill Row"
        case .mergeMeasures: return "Merge with Next Measure"
        case .applyMeasureCount: return "Apply Count"
        case .applyToNextTimeSignature: return "To Next Meter"
        case .applyToEnd: return "To End"
        default: return nil
        }
    }

    static func resolve(title: String, systemImage: String? = nil) -> Self? {
        // Match action names, never data substrings (for example a font named "Bold").
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        switch title {
        case "Select": return .select
        case "Write & Render": return .writeAndRender
        case "Free Ink": return .freeInk
        case "Measures": return .measures
        case "Repeats": return .repeats
        case "Chord": return .chord
        case "Barline": return .barline
        case "Ending": return .ending
        case "Start Repeat": return .startRepeat
        case "End Repeat": return .endRepeat
        case "Repeat This Measure": return .repeatMeasure
        case "Remove Repeat": return .removeRepeat
        case "Add Ending": return .addEnding
        case "Edit Ending", "Edit Ending…": return .editEnding
        case "Remove Ending", "Delete Ending": return .removeEnding
        case "1st Ending…": return .firstEnding
        case "2nd Ending…": return .secondEnding
        case "Custom Ending…": return .customEnding
        case "Start 1st Ending Here": return .startFirstEnding
        case "Start 2nd Ending Here": return .startSecondEnding
        case "End 1st Ending": return .endFirstEnding
        case "End 2nd Ending": return .endSecondEnding
        case "Add One After", "Add bar after": return .addMeasureAfter
        case "Add Inside Repeat": return .addInsideRepeat
        case "Add After Repeat": return .addAfterRepeat
        case "Add Multiple After…", "Add Multiple…", "Add bar stack": return .addMultipleMeasures
        case "Add at Beginning", "Add opening bar": return .addMeasureAtBeginning
        case "Add Double Barline", "Double barline", "Add double bar": return .addDoubleBarline
        case "Delete Measure", "Delete Measure…": return .deleteMeasure
        case "Delete Range…": return .deleteMeasureRange
        case "Delete To": return .confirmDeleteRange
        case "Reset Barline", "Reset Barline…": return .resetBarline
        case "Start New Row": return .startNewRow
        case "Join Row Above": return .joinRowAbove
        case "Move to Row Below": return .moveToRowBelow
        case "Even System Measures": return .evenSystemMeasures
        case "Fill Row": return .fillRow
        case "Merge with Next Measure": return .mergeMeasures
        case "Add Text": return .addText
        case "Text": return .text
        case "Above": return .textAbove
        case "Below": return .textBelow
        case "Edit": return .editText
        case "Larger": return .larger
        case "Smaller": return .smaller
        case "Reset Width": return .resetWidth
        case "Reset Position": return .resetPosition
        case "Form Markers": return .formMarkers
        case "Time Signature": return .timeSignature(numerator: 4, denominator: 4)
        case "Done", "Apply", "Save", "Confirm", "Use Ending": return .systemSymbol("checkmark")
        case "Cancel", "Close": return .systemSymbol("xmark")
        case "Delete", "Remove": return .systemSymbol("trash")
        case "Undo Delete": return .systemSymbol("arrow.uturn.backward")
        case "Back", "Back to Writing", "Back to Layouts": return .systemSymbol("chevron.left")
        case "Continue": return .systemSymbol("arrow.right")
        case "Correct": return .systemSymbol("text.badge.checkmark")
        case "Clear Draft Ink": return .systemSymbol("eraser")
        case "Render", "Render Chord", "Render Chords", "Render All", "Render Reviewed Chords": return .manualRender
        case "Review", "Review & Render": return .systemSymbol("text.badge.checkmark")
        case "Automatic", "Automatic — render as you write": return .automaticRender
        case "Manual", "Manual — check previews, then render", "Manual Render with Preview": return .manualRender
        case "Keyboard": return .systemSymbol("keyboard")
        case "Scribble": return .systemSymbol("pencil.and.scribble")
        case "Setup": return .systemSymbol("doc.text")
        case "Add Page": return .systemSymbol("doc.badge.plus")
        case "Header": return .header
        case "Typed": return .systemSymbol("keyboard")
        case "Handwritten": return .freeInk
        case "Clear Handwritten Header": return .systemSymbol("eraser")
        case "Key", "Chart Key", "Key Change at Selected Measure": return .keySignature
        case "Instrument": return .systemSymbol("pianokeys")
        case "Transpose": return .transpose
        case "Style", "Appearance": return .appearance
        case "Fonts", "Typography": return .typography
        case "Engraving": return .engraving
        case "System Spacing": return .staffSpacing
        case "Apply Measure Count": return .applyMeasureCount
        case "To Next Time Signature": return .applyToNextTimeSignature
        case "To End of Piece": return .applyToEnd
        case "Move", "Move left or right": return .manipulation(.moveHorizontal)
        case "Lengthen", "Adjust length": return .manipulation(.lengthen)
        case "Move Up or Down", "Height": return .manipulation(.moveVertical)
        case "Add": return .systemSymbol("plus")
        case "Restore", "Restore Ink": return .systemSymbol("arrow.uturn.backward")
        case "Fix Writing", "Rewrite", "Rewrite This Chord": return .writeAndRender
        case "Export", "Export PDF", "Share": return .systemSymbol("square.and.arrow.up")
        case "Guide", "Help": return .systemSymbol("book")
        case "Chart Options": return .systemSymbol("slider.horizontal.3")
        case "Add to Setlist": return .systemSymbol("text.badge.plus")
        case "Create Editable Chart": return .writeAndRender
        case "Create Blank Page": return .systemSymbol("doc.badge.plus")
        case "Customize": return .systemSymbol("slider.horizontal.3")
        case "Rhythm": return .systemSymbol("music.note")
        default:
            if title.hasPrefix("Key (") || title.hasPrefix("Chart Key (") { return .keySignature }
            if title.hasPrefix("Instrument (") { return .systemSymbol("pianokeys") }
            if let systemImage, UIImage(systemName: systemImage) != nil { return .systemSymbol(systemImage) }
            return nil
        }
    }

    /// Fixed artwork bounds keep tool slots stable as their pending action changes.
    var templateImage: UIImage {
        let key = String(reflecting: self) as NSString
        if let image = Self.images.object(forKey: key) { return image }
        let image: UIImage
        if case let .systemSymbol(name) = self,
           let symbol = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(
               pointSize: compactActionSymbolName == nil ? 27 : Self.compactActionSymbolPointSize,
               weight: .semibold, scale: compactActionSymbolName == nil ? .unspecified : .medium)) {
            image = symbol.withRenderingMode(.alwaysTemplate)
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.opaque = false
            image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 40), format: format).image { renderer in
                draw(in: renderer.cgContext)
            }.withRenderingMode(.alwaysTemplate)
        }
        let pixelCost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        Self.images.setObject(image, forKey: key, cost: pixelCost)
        return image
    }

    private static let images: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 128
        cache.totalCostLimit = 4 * 1_024 * 1_024
        return cache
    }()

    private func draw(in context: CGContext) {
        context.setStrokeColor(UIColor.black.cgColor)
        context.setFillColor(UIColor.black.cgColor)
        context.setLineWidth(2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch self {
        case .chord:
            text("C7", frame: CGRect(x: 7, y: 2, width: 50, height: 36), size: 30)
        case .barline:
            line(CGPoint(x: 32, y: 5), CGPoint(x: 32, y: 35), context: context)
        case .select:
            system("cursorarrow", in: CGRect(x: 18, y: 4, width: 28, height: 32))
        case .writeAndRender:
            system("pencil", in: CGRect(x: 2, y: 6, width: 22, height: 26))
            arrow(from: CGPoint(x: 27, y: 20), to: CGPoint(x: 37, y: 20), context: context)
            text("C7", frame: CGRect(x: 39, y: 7, width: 25, height: 27), size: 19)
        case .freeInk:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 6, y: 27))
            path.addCurve(to: CGPoint(x: 32, y: 13), controlPoint1: CGPoint(x: 51, y: 1), controlPoint2: CGPoint(x: 6, y: 2))
            path.addCurve(to: CGPoint(x: 55, y: 27), controlPoint1: CGPoint(x: 57, y: 0), controlPoint2: CGPoint(x: 6, y: 36))
            path.lineWidth = 2.4; path.stroke()
        case .measures:
            measure(CGRect(x: 7, y: 9, width: 50, height: 24), context: context)
            line(CGPoint(x: 24, y: 9), CGPoint(x: 24, y: 33), context: context)
            line(CGPoint(x: 41, y: 9), CGPoint(x: 41, y: 33), context: context)
        case .repeats, .repeatMeasure:
            measure(CGRect(x: 7, y: 10, width: 50, height: 23), context: context)
            repeatEdge(x: 10, start: true, context: context)
            repeatEdge(x: 54, start: false, context: context)
            if self == .repeatMeasure { text("1", frame: CGRect(x: 24, y: 14, width: 16, height: 18), size: 14) }
        case .startRepeat, .endRepeat, .removeRepeat:
            measure(CGRect(x: 11, y: 9, width: 42, height: 24), context: context)
            repeatEdge(x: self == .endRepeat ? 50 : 14, start: self != .endRepeat, context: context)
            if self == .removeRepeat { badge("xmark", at: CGPoint(x: 55, y: 9)) }
        case .ending, .addEnding, .editEnding, .removeEnding, .firstEnding, .secondEnding, .customEnding,
             .startFirstEnding, .startSecondEnding, .endFirstEnding, .endSecondEnding:
            let isSecond = self == .secondEnding || self == .startSecondEnding || self == .endSecondEnding
            line(CGPoint(x: 9, y: 30), CGPoint(x: 9, y: 8), context: context)
            line(CGPoint(x: 9, y: 8), CGPoint(x: 55, y: 8), context: context)
            line(CGPoint(x: 55, y: 8), CGPoint(x: 55, y: 30), context: context)
            text(self == .customEnding ? "…" : (isSecond ? "2." : "1."),
                frame: CGRect(x: 14, y: 10, width: 29, height: 23), size: 18)
            if self == .addEnding { badge("plus", at: CGPoint(x: 54, y: 29)) }
            if self == .editEnding { badge("pencil", at: CGPoint(x: 54, y: 29)) }
            if self == .removeEnding { badge("xmark", at: CGPoint(x: 54, y: 29)) }
            if self == .startFirstEnding || self == .startSecondEnding { dot(x: 9, y: 33, radius: 3, context: context) }
            if self == .endFirstEnding || self == .endSecondEnding { dot(x: 55, y: 33, radius: 3, context: context) }
        case .addMeasureAfter, .addInsideRepeat, .addAfterRepeat, .addMeasureAtBeginning:
            measure(CGRect(x: 5, y: 11, width: 25, height: 23), context: context)
            measure(CGRect(x: 30, y: 11, width: 28, height: 23), context: context)
            let newX: CGFloat = self == .addMeasureAtBeginning ? 17 : 45
            plus(at: CGPoint(x: newX, y: 23), context: context)
            if self == .addInsideRepeat { repeatEdge(x: 56, start: false, context: context) }
            if self == .addAfterRepeat { repeatEdge(x: 28, start: false, context: context) }
        case .addMultipleMeasures:
            let edges: [CGFloat] = [6, 23, 40, 57]
            for x in edges { line(CGPoint(x: x, y: 10), CGPoint(x: x, y: 34), context: context) }
            for x in [CGFloat(14.5), 31.5, 48.5] {
                plus(at: CGPoint(x: x, y: 22), context: context)
            }
        case .addDoubleBarline, .resetBarline:
            measure(CGRect(x: 6, y: 10, width: 51, height: 24), context: context)
            line(CGPoint(x: 31, y: 8), CGPoint(x: 31, y: 35), context: context)
            if self == .addDoubleBarline {
                line(CGPoint(x: 36, y: 8), CGPoint(x: 36, y: 35), context: context)
                badge("plus", at: CGPoint(x: 53, y: 8))
            } else { badge("arrow.uturn.backward", at: CGPoint(x: 50, y: 7)) }
        case .deleteMeasure, .deleteMeasureRange, .confirmDeleteRange:
            measure(CGRect(x: 5, y: 10, width: 54, height: 24), context: context)
            if self != .deleteMeasure {
                line(CGPoint(x: 23, y: 10), CGPoint(x: 23, y: 34), context: context)
                line(CGPoint(x: 41, y: 10), CGPoint(x: 41, y: 34), context: context)
            }
            system(self == .confirmDeleteRange ? "checkmark" : "trash", in: CGRect(x: 24, y: 13, width: 16, height: 18))
        case .startNewRow, .joinRowAbove, .moveToRowBelow:
            systemRow(y: 6, count: 3, context: context)
            systemRow(y: 26, count: 2, context: context)
            let movesUp = self == .joinRowAbove
            let source = CGPoint(x: movesUp ? 43 : 47, y: movesUp ? 28 : 15)
            let target = CGPoint(x: movesUp ? 52 : 45, y: movesUp ? 17 : 25)
            arrow(from: source, to: target, context: context)
            if self == .startNewRow { line(CGPoint(x: 43, y: 2), CGPoint(x: 43, y: 18), context: context) }
        case .evenSystemMeasures:
            let xs: [CGFloat] = [6, 23, 40, 57]
            for x in xs { line(CGPoint(x: x, y: 16), CGPoint(x: x, y: 33), context: context) }
            for x in [CGFloat(14.5), 31.5, 48.5] { text("=", frame: CGRect(x: x - 6, y: 1, width: 12, height: 14), size: 13) }
        case .fillRow:
            measure(CGRect(x: 5, y: 10, width: 54, height: 24), context: context)
            arrow(from: CGPoint(x: 30, y: 22), to: CGPoint(x: 10, y: 22), context: context)
            arrow(from: CGPoint(x: 34, y: 22), to: CGPoint(x: 54, y: 22), context: context)
        case .mergeMeasures:
            measure(CGRect(x: 5, y: 10, width: 54, height: 24), context: context)
            context.saveGState(); context.setLineDash(phase: 0, lengths: [2, 3])
            line(CGPoint(x: 32, y: 10), CGPoint(x: 32, y: 34), context: context)
            context.restoreGState()
            arrow(from: CGPoint(x: 16, y: 22), to: CGPoint(x: 27, y: 22), context: context)
            arrow(from: CGPoint(x: 48, y: 22), to: CGPoint(x: 37, y: 22), context: context)
        case .text, .addText:
            text("Aa", frame: CGRect(x: 4, y: 6, width: 56, height: 29), size: 25)
        case .editText, .larger, .smaller:
            text("Aa", frame: CGRect(x: 9, y: 6, width: 40, height: 29), size: self == .smaller ? 18 : 25)
            if self == .editText { badge("pencil", at: CGPoint(x: 54, y: 29)) }
            if self == .larger { badge("plus", at: CGPoint(x: 54, y: 29)) }
            if self == .smaller { badge("minus", at: CGPoint(x: 54, y: 29)) }
        case .textAbove, .textBelow:
            let above = self == .textAbove
            measure(CGRect(x: 7, y: above ? 24 : 4, width: 50, height: 12), context: context)
            text("Aa", frame: CGRect(x: 19, y: above ? 0 : 18, width: 30, height: 21), size: 18)
        case .resetWidth, .resetPosition:
            measure(CGRect(x: 8, y: 12, width: 46, height: 21), context: context)
            system("arrow.uturn.backward", in: CGRect(x: 25, y: 3, width: 22, height: 19))
            if self == .resetWidth { line(CGPoint(x: 17, y: 17), CGPoint(x: 17, y: 28), context: context) }
            else { dot(x: 17, y: 23, radius: 2.5, context: context) }
        case .formMarkers:
            notation(NotationGlyphCatalog.segno, frame: CGRect(x: 3, y: 2, width: 29, height: 36))
            notation(NotationGlyphCatalog.coda, frame: CGRect(x: 34, y: 2, width: 27, height: 36))
        case let .formMarker(type):
            switch type {
            case .codaMarker: notation(NotationGlyphCatalog.coda, frame: CGRect(x: 15, y: 2, width: 34, height: 36))
            case .segno: notation(NotationGlyphCatalog.segno, frame: CGRect(x: 15, y: 2, width: 34, height: 36))
            case .toCoda:
                arrow(from: CGPoint(x: 5, y: 20), to: CGPoint(x: 22, y: 20), context: context)
                notation(NotationGlyphCatalog.coda, frame: CGRect(x: 28, y: 2, width: 32, height: 36))
            default: text(type.editorMenuDisplayText, frame: CGRect(x: 1, y: 5, width: 62, height: 30), size: type.editorMenuDisplayText.count > 7 ? 12 : 18)
            }
        case let .timeSignature(numerator, denominator):
            text("\(numerator)", frame: CGRect(x: 10, y: 0, width: 44, height: 22), size: 21)
            text("\(denominator)", frame: CGRect(x: 10, y: 19, width: 44, height: 22), size: 21)
        case .customTimeSignature:
            text("n", frame: CGRect(x: 13, y: 0, width: 29, height: 22), size: 20)
            text("d", frame: CGRect(x: 13, y: 19, width: 29, height: 22), size: 20)
            badge("pencil", at: CGPoint(x: 53, y: 25))
        case .keySignature:
            notation(NotationGlyphCatalog.accidentalFlat, frame: CGRect(x: 10, y: 3, width: 17, height: 34))
            notation(NotationGlyphCatalog.accidentalSharp, frame: CGRect(x: 35, y: 3, width: 20, height: 34))
        case .transpose:
            system("music.note", in: CGRect(x: 3, y: 16, width: 17, height: 22))
            system("music.note", in: CGRect(x: 43, y: 1, width: 17, height: 22))
            arrow(from: CGPoint(x: 24, y: 28), to: CGPoint(x: 40, y: 11), context: context)
            text("±1", frame: CGRect(x: 19, y: 0, width: 25, height: 17), size: 12)
        case .staffSpacing:
            staff(y: 4, context: context); staff(y: 27, context: context)
            arrow(from: CGPoint(x: 32, y: 19), to: CGPoint(x: 32, y: 14), context: context)
            arrow(from: CGPoint(x: 32, y: 21), to: CGPoint(x: 32, y: 26), context: context)
        case .header:
            context.stroke(CGRect(x: 12, y: 2, width: 40, height: 36))
            text("Aa", frame: CGRect(x: 17, y: 4, width: 30, height: 19), size: 15)
            for y in [CGFloat(25), 30, 35] { line(CGPoint(x: 19, y: y), CGPoint(x: 45, y: y), context: context) }
        case .typography:
            text("Aa", frame: CGRect(x: 4, y: 2, width: 56, height: 36), size: 30)
        case .appearance:
            context.stroke(CGRect(x: 7, y: 3, width: 32, height: 34))
            text("Aa", frame: CGRect(x: 10, y: 6, width: 26, height: 22), size: 17)
            system("paintpalette", in: CGRect(x: 35, y: 15, width: 26, height: 24))
        case .engraving:
            staff(y: 7, context: context)
            system("slider.horizontal.3", in: CGRect(x: 20, y: 17, width: 27, height: 21))
        case .automaticRender, .manualRender:
            system(self == .automaticRender ? "pencil" : "eye", in: CGRect(x: 2, y: 9, width: 24, height: 24))
            arrow(from: CGPoint(x: 29, y: 21), to: CGPoint(x: 38, y: 21), context: context)
            text("C7", frame: CGRect(x: 40, y: 8, width: 24, height: 26), size: 18)
            if self == .manualRender { badge("checkmark", at: CGPoint(x: 20, y: 32)) }
        case .applyMeasureCount, .applyToNextTimeSignature, .applyToEnd:
            systemRow(y: 13, count: 3, context: context)
            if self == .applyMeasureCount { text("#", frame: CGRect(x: 24, y: 24, width: 17, height: 16), size: 14) }
            if self == .applyToNextTimeSignature { text("3", frame: CGRect(x: 48, y: 0, width: 13, height: 14), size: 11) }
            if self == .applyToEnd { line(CGPoint(x: 57, y: 11), CGPoint(x: 57, y: 26), context: context) }
        case let .manipulation(kind):
            kind.draw(in: CGRect(x: 7, y: 4, width: 50, height: 32), color: .black)
        case let .systemSymbol(name):
            system(name, in: CGRect(x: 17, y: 5, width: 30, height: 30))
        }
    }

    private func line(_ from: CGPoint, _ to: CGPoint, context: CGContext) {
        context.move(to: from); context.addLine(to: to); context.strokePath()
    }

    private func measure(_ frame: CGRect, context: CGContext) {
        // Measures use the chart's barline language, not closed rectangular boxes.
        line(CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.minX, y: frame.maxY), context: context)
        line(CGPoint(x: frame.maxX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.maxY), context: context)
    }

    private func repeatEdge(x: CGFloat, start: Bool, context: CGContext) {
        line(CGPoint(x: x, y: 8), CGPoint(x: x, y: 34), context: context)
        line(CGPoint(x: x + (start ? 4 : -4), y: 8), CGPoint(x: x + (start ? 4 : -4), y: 34), context: context)
        for y in [CGFloat(18), 25] { dot(x: x + (start ? 10 : -10), y: y, radius: 1.6, context: context) }
    }

    private func systemRow(y: CGFloat, count: Int, context: CGContext) {
        let width: CGFloat = 16
        for index in 0..<count { measure(CGRect(x: 6 + CGFloat(index) * width, y: y, width: width, height: 10), context: context) }
    }

    private func staff(y: CGFloat, context: CGContext) {
        for offset in 0..<3 {
            line(CGPoint(x: 7, y: y + CGFloat(offset) * 3), CGPoint(x: 57, y: y + CGFloat(offset) * 3), context: context)
        }
    }

    private func dot(x: CGFloat, y: CGFloat, radius: CGFloat, context: CGContext) {
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func plus(at point: CGPoint, context: CGContext) {
        line(CGPoint(x: point.x - 5, y: point.y), CGPoint(x: point.x + 5, y: point.y), context: context)
        line(CGPoint(x: point.x, y: point.y - 5), CGPoint(x: point.x, y: point.y + 5), context: context)
    }

    private func arrow(from: CGPoint, to: CGPoint, context: CGContext) {
        line(from, to, context: context)
        let angle = atan2(to.y - from.y, to.x - from.x)
        for offset in [CGFloat(-0.65), 0.65] {
            let point = CGPoint(x: to.x - cos(angle + offset) * 4, y: to.y - sin(angle + offset) * 4)
            line(point, to, context: context)
        }
    }

    private func badge(_ symbol: String, at point: CGPoint) {
        system(symbol, in: CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14))
    }

    private func system(_ name: String, in frame: CGRect) {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold))?
            .withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: frame)
    }

    private func text(_ value: String, frame: CGRect, size: CGFloat) {
        let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center
        (value as NSString).draw(in: frame, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: UIColor.black, .paragraphStyle: paragraph])
    }

    private func notation(_ glyph: String, frame: CGRect) {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let font = CTFontCreateWithName("Bravura" as CFString, 30, nil)
        var character = Array(glyph.utf16)[0]
        var glyphID = CGGlyph()
        guard CTFontGetGlyphsForCharacters(font, &character, &glyphID, 1),
              let path = CTFontCreatePathForGlyph(font, glyphID, nil),
              let context = UIGraphicsGetCurrentContext() else { return }
        let bounds = path.boundingBoxOfPath
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(frame.width / bounds.width, frame.height / bounds.height)
        context.saveGState()
        context.translateBy(x: frame.midX, y: frame.midY)
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -bounds.midX, y: -bounds.midY)
        context.addPath(path); context.fillPath()
        context.restoreGState()
    }
}

/// An action is visual; a musical value or an unknown action stays readable.
/// Accessibility always uses its semantic name, independently of the artwork.
struct EditorPictographLabel: View {
    let title: String
    var systemImage: String? = nil
    var pictograph: EditorActionPictograph? = nil
    var preservesValue = false
    var showsCaption = false
    var caption: String? = nil

    private var resolved: EditorActionPictograph? {
        preservesValue ? nil : (pictograph ?? EditorActionPictograph.resolve(title: title, systemImage: systemImage))
    }

    private var resolvedCaption: String? {
        guard showsCaption || caption != nil else { return nil }
        return caption ?? resolved?.hybridCaption ?? title
    }

    var body: some View {
        Group {
            if let resolved {
                VStack(spacing: 2) {
                    if let symbolName = resolved.compactActionSymbolName {
                        Image(systemName: symbolName)
                            .font(.system(size: EditorActionPictograph.compactActionSymbolPointSize, weight: .semibold))
                            .imageScale(.medium)
                            .frame(width: 52, height: resolvedCaption == nil ? 32 : 26)
                    } else {
                        Image(uiImage: resolved.templateImage)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: resolvedCaption == nil ? 32 : 26)
                    }
                    if let resolvedCaption {
                        Text(resolvedCaption)
                            .font(.caption2.weight(.semibold))
                            .multilineTextAlignment(.center)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Reserve the complete picture and wrapped caption before
                // the button applies its minimum target and clipping shape.
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, resolvedCaption == nil ? 0 : 4)
                .accessibilityHidden(true)
            } else {
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}
#endif
