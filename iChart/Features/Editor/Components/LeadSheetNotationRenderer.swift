#if canImport(UIKit)
import CoreText
import Foundation
import UIKit

enum LeadSheetHeaderTextFittingPolicy {
    static func paragraphStyle(alignment: NSTextAlignment) -> NSParagraphStyle {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = .byWordWrapping
        return paragraphStyle
    }

    static func textFrame(
        for text: String,
        in size: CGSize,
        font: UIFont,
        color: UIColor = .black,
        alignment: NSTextAlignment = .left
    ) -> CTFrame {
        let attributedText = NSAttributedString(string: text, attributes: [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
            .paragraphStyle: paragraphStyle(alignment: alignment)
        ])
        return CTFramesetterCreateFrame(
            CTFramesetterCreateWithAttributedString(attributedText),
            CFRange(location: 0, length: attributedText.length),
            CGPath(rect: CGRect(origin: .zero, size: size), transform: nil),
            nil
        )
    }

    static func fittedFont(
        for text: String,
        in size: CGSize,
        font: UIFont,
        alignment: NSTextAlignment = .left
    ) -> UIFont {
        guard !text.isEmpty,
              size.width >= 1,
              size.height >= 1,
              size.width.isFinite,
              size.height.isFinite else {
            return font
        }

        func fits(_ candidate: UIFont) -> Bool {
            let frame = textFrame(
                for: text,
                in: size,
                font: candidate,
                alignment: alignment
            )
            let visibleRange = CTFrameGetVisibleStringRange(frame)
            return visibleRange.location == 0 && visibleRange.length == (text as NSString).length
        }

        guard !fits(font) else {
            return font
        }

        // Ask the same CoreText frame used for drawing which characters fit.
        // A bounding-size estimate can report a fitting box while the last
        // word is still outside its visible range.
        var lowerPointSize = font.pointSize
        for _ in 0..<16 {
            lowerPointSize /= 2
            if fits(font.withSize(lowerPointSize)) {
                break
            }
        }
        var upperPointSize = font.pointSize

        for _ in 0..<18 {
            let pointSize = (lowerPointSize + upperPointSize) / 2
            if fits(font.withSize(pointSize)) {
                lowerPointSize = pointSize
            } else {
                upperPointSize = pointSize
            }
        }
        return font.withSize(lowerPointSize)
    }
}

enum NotationGlyphPathCache {
    private struct CacheKey: Hashable {
        var fontName: String
        var pointSizeKey: Int
        var glyph: String
    }

    private static let lock = NSLock()
    private static var cachedPaths: [CacheKey: CGPath] = [:]
    private static var defaultCriticalLeadSheetWarmupTask: Task<Void, Never>?
    private static let defaultCriticalNotationFonts: [NotationFontPreset] = [.petaluma]
    private static let defaultCriticalEngravingPresets: [EngravingPreset] = [.compact, .balanced, .wide]

    static func scheduleDefaultLeadSheetWarmup() {
        _ = defaultCriticalWarmupTask()
    }

    static func prepareDefaultLeadSheetWarmup() async {
        await defaultCriticalWarmupTask().value
    }

    static func prepareCriticalLeadSheetWarmup(for chart: Chart?) async {
        guard let chart else {
            await prepareDefaultLeadSheetWarmup()
            return
        }

        guard !isCoveredByDefaultCriticalWarmup(chart) else {
            await prepareDefaultLeadSheetWarmup()
            return
        }

        await Task.detached(priority: .userInitiated) {
            warmLeadSheetGlyphs(
                traceName: "notationWarmup.chartCritical",
                notationFonts: [chart.notationFont],
                symbols: criticalSymbols(for: chart),
                engravingPresets: [chart.engravingPreset]
            )
        }.value
    }

    private static func defaultCriticalWarmupTask() -> Task<Void, Never> {
        lock.lock()
        if let defaultCriticalLeadSheetWarmupTask {
            lock.unlock()
            return defaultCriticalLeadSheetWarmupTask
        }

        let task = Task.detached(priority: .userInitiated) {
            warmLeadSheetGlyphs(
                traceName: "notationWarmup.launchCritical",
                notationFonts: defaultCriticalNotationFonts,
                symbols: commonLeadSheetSymbols(),
                engravingPresets: defaultCriticalEngravingPresets
            )
        }
        defaultCriticalLeadSheetWarmupTask = task
        lock.unlock()
        return task
    }

    static func path(for glyph: String, font: UIFont) -> CGPath? {
        let key = CacheKey(
            fontName: font.fontName,
            pointSizeKey: Int((font.pointSize * 1000).rounded()),
            glyph: glyph
        )

        lock.lock()
        if let cachedPath = cachedPaths[key] {
            lock.unlock()
            return cachedPath
        }
        lock.unlock()

        let characters = Array(glyph.utf16)
        guard characters.count == 1 else {
            return nil
        }

        let ctFont = font as CTFont
        var character = characters[0]
        var cgGlyph = CGGlyph()
        guard CTFontGetGlyphsForCharacters(ctFont, &character, &cgGlyph, 1),
              let glyphPath = CTFontCreatePathForGlyph(ctFont, cgGlyph, nil) else {
            return nil
        }

        lock.lock()
        cachedPaths[key] = glyphPath
        lock.unlock()
        return glyphPath
    }

    private static func warmLeadSheetGlyphs(
        traceName: String,
        notationFonts: [NotationFontPreset],
        symbols: [NotationGlyphCatalog.Symbol],
        engravingPresets: [EngravingPreset]
    ) {
        let uniqueNotationFonts = unique(notationFonts.map(\.releaseSafePreset))
        let uniqueSymbols = unique(symbols)
        let glyphs = uniqueSymbols.compactMap(NotationGlyphCatalog.glyph(for:))
        let pointSizes = notationGlyphPointSizes(for: engravingPresets)
        let span = IChartPerformanceTrace.start(
            traceName,
            metadata: [
                "fonts": uniqueNotationFonts.map(\.rawValue).joined(separator: ","),
                "glyphs": "\(glyphs.count)",
                "sizes": "\(pointSizes.count)"
            ]
        )

        NotationFontRegistrar.registerBundledFontsIfNeeded()

        for preset in uniqueNotationFonts {
            _ = SmuflFontMetadataStore.metadata(for: preset)
            for symbol in uniqueSymbols {
                _ = SmuflFontMetadataStore.metrics(for: symbol, in: preset)
            }
        }

        for preset in uniqueNotationFonts {
            for pointSize in pointSizes {
                guard let font = UIFont(name: preset.postScriptName, size: pointSize) else {
                    continue
                }

                for glyph in glyphs {
                    _ = path(for: glyph, font: font)
                }
            }
        }

        IChartPerformanceTrace.end(span)
    }

    private static func commonLeadSheetSymbols() -> [NotationGlyphCatalog.Symbol] {
        [
            .trebleClef,
            .bassClef,
            .noteheadWhole,
            .noteheadHalf,
            .noteheadBlack,
            .noteWhole,
            .noteHalfUp,
            .noteHalfDown,
            .noteQuarterUp,
            .noteQuarterDown,
            .note8thUp,
            .note8thDown,
            .note16thUp,
            .note16thDown,
            .slashNotehead,
            .slashWholeNotehead,
            .slashHalfNotehead,
            .augmentationDot,
            .flag8thUp,
            .flag8thDown,
            .flag16thUp,
            .flag16thDown,
            .wholeRest,
            .halfRest,
            .quarterRest,
            .eighthRest,
            .sixteenthRest,
            .accidentalFlat,
            .accidentalSharp,
            .coda,
            .segno
        ] + (0...9).map(NotationGlyphCatalog.Symbol.timeSignatureDigit)
    }

    private static func criticalSymbols(for chart: Chart) -> [NotationGlyphCatalog.Symbol] {
        commonLeadSheetSymbols()
            + [
                chart.renderedClef == .bass ? .bassClef : .trebleClef,
                .timeSignatureDigit(chart.defaultMeter.numerator),
                .timeSignatureDigit(chart.defaultMeter.denominator)
            ]
    }

    private static func isCoveredByDefaultCriticalWarmup(_ chart: Chart) -> Bool {
        defaultCriticalNotationFonts.contains(chart.notationFont.releaseSafePreset)
            && defaultCriticalEngravingPresets.contains(chart.engravingPreset)
    }

    private static func notationGlyphPointSizes(for engravingPresets: [EngravingPreset]) -> [CGFloat] {
        unique(engravingPresets).flatMap { preset in
            let glyphScale = CGFloat(preset.glyphScale)
            return [
                CGFloat(10.5 * 4) * glyphScale,
                CGFloat(10.5 * 0.84 * 4) * glyphScale
            ]
        }
    }

    private static func unique<Value: Hashable>(_ values: [Value]) -> [Value] {
        var seen = Set<Value>()
        return values.filter { seen.insert($0).inserted }
    }
}

enum LeadSheetRoadmapLabelFitting {
    static func fittedBaseFontSize(
        for text: String,
        in rect: CGRect,
        baseFontSize: CGFloat,
        minimumFontSize: CGFloat,
        baseFontProvider: (CGFloat) -> UIFont,
        symbolFontProvider: (String, UIFont) -> UIFont
    ) -> CGFloat {
        guard rect.width > 1, rect.height > 1, !text.isEmpty else {
            return baseFontSize
        }

        let baseFont = baseFontProvider(baseFontSize)
        let baseBounds = measuredBounds(
            for: text,
            baseFont: baseFont,
            symbolFontProvider: symbolFontProvider
        )
        guard baseBounds.width > 0, baseBounds.height > 0 else {
            return baseFontSize
        }

        let widthScale = rect.width / baseBounds.width
        let heightScale = rect.height / baseBounds.height
        var fittedSize = baseFontSize
        let scale = min(widthScale, heightScale)
        if scale < 1 {
            fittedSize = max(minimumFontSize, floor(baseFontSize * scale * 0.98))
        }

        while fittedSize > minimumFontSize {
            let bounds = measuredBounds(
                for: text,
                baseFont: baseFontProvider(fittedSize),
                symbolFontProvider: symbolFontProvider
            )
            if ceil(bounds.width) <= rect.width + 0.5,
               ceil(bounds.height) <= rect.height + 0.5 {
                return fittedSize
            }

            fittedSize -= 0.5
        }

        return minimumFontSize
    }

    static func attributedText(
        _ text: String,
        baseFont: UIFont,
        color: UIColor,
        alignment: NSTextAlignment,
        symbolFontProvider: (String, UIFont) -> UIFont
    ) -> NSMutableAttributedString {
        let normalizedText = text
            .replacingOccurrences(of: "𝄌", with: NotationGlyphCatalog.coda)
            .replacingOccurrences(of: "𝄋", with: NotationGlyphCatalog.segno)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = .byClipping

        let attributedText = NSMutableAttributedString(
            string: normalizedText,
            attributes: [
                .font: baseFont,
                .foregroundColor: color,
                .paragraphStyle: paragraphStyle
            ]
        )

        applyNotationFont(
            to: attributedText,
            symbolGlyph: NotationGlyphCatalog.coda,
            baseFont: baseFont,
            symbolFontProvider: symbolFontProvider
        )
        applyNotationFont(
            to: attributedText,
            symbolGlyph: NotationGlyphCatalog.segno,
            baseFont: baseFont,
            symbolFontProvider: symbolFontProvider
        )

        return attributedText
    }

    static func measuredBounds(
        for text: String,
        baseFont: UIFont,
        symbolFontProvider: (String, UIFont) -> UIFont
    ) -> CGRect {
        let attributedText = attributedText(
            text,
            baseFont: baseFont,
            color: .black,
            alignment: .center,
            symbolFontProvider: symbolFontProvider
        )
        return attributedText.boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
    }

    private static func applyNotationFont(
        to attributedText: NSMutableAttributedString,
        symbolGlyph: String,
        baseFont: UIFont,
        symbolFontProvider: (String, UIFont) -> UIFont
    ) {
        let fullRange = NSRange(location: 0, length: attributedText.length)
        let source = attributedText.string as NSString
        let symbolFont = symbolFontProvider(symbolGlyph, baseFont)
        var searchRange = fullRange

        while searchRange.length > 0 {
            let matchRange = source.range(of: symbolGlyph, options: [], range: searchRange)
            guard matchRange.location != NSNotFound else {
                return
            }

            attributedText.addAttributes(
                [
                    .font: symbolFont,
                    .baselineOffset: -baseFont.pointSize * 0.04
                ],
                range: matchRange
            )

            let nextLocation = matchRange.location + matchRange.length
            searchRange = NSRange(
                location: nextLocation,
                length: fullRange.location + fullRange.length - nextLocation
            )
        }
    }
}

enum LeadSheetRoadmapMarkerTypography {
    private static let notationSymbolMultiplier: CGFloat = 1.12
    private static let targetNotationGlyphHeightInStaffSpaces: CGFloat = 3.5
    private static let minimumNormalizationScale: CGFloat = 0.65
    private static let maximumNormalizationScale: CGFloat = 1.85

    static func baseFontSize(
        layoutStyle: ChartLayoutStyle,
        type: RoadmapType,
        scale: CGFloat
    ) -> CGFloat {
        if layoutStyle == .simpleChordSheet {
            return (type.isStandaloneNotationMarker ? 22 : 20) * scale
        }

        return (layoutStyle == .rhythmSectionSheet ? 15.2 : 14.8) * scale
    }

    static func minimumFontSize(
        layoutStyle: ChartLayoutStyle,
        type: RoadmapType,
        scale: CGFloat
    ) -> CGFloat {
        if layoutStyle == .simpleChordSheet {
            return (type.isStandaloneNotationMarker ? 21 : 17.5) * scale
        }

        return (layoutStyle == .rhythmSectionSheet ? 8.5 : 8) * scale
    }

    static func notationSymbolPointSize(
        for symbolGlyph: String,
        baseFontSize: CGFloat,
        notationFont: NotationFontPreset
    ) -> CGFloat {
        baseFontSize
            * notationSymbolMultiplier
            * notationSymbolNormalizationScale(
                for: symbolGlyph,
                notationFont: notationFont
            )
    }

    static func notationSymbolNormalizationScale(
        for symbolGlyph: String,
        notationFont: NotationFontPreset
    ) -> CGFloat {
        guard let symbol = notationSymbol(for: symbolGlyph),
              let boundingBox = SmuflFontMetadataStore.metrics(
                for: symbol,
                in: notationFont.releaseSafePreset
              )?.boundingBox,
              boundingBox.height.isFinite,
              boundingBox.height > 0 else {
            return 1
        }

        let scale = targetNotationGlyphHeightInStaffSpaces / CGFloat(boundingBox.height)
        return min(max(scale, minimumNormalizationScale), maximumNormalizationScale)
    }

    private static func notationSymbol(
        for glyph: String
    ) -> NotationGlyphCatalog.Symbol? {
        switch glyph {
        case NotationGlyphCatalog.coda:
            return .coda
        case NotationGlyphCatalog.segno:
            return .segno
        default:
            return nil
        }
    }
}

enum LeadSheetStaffLineGeometry {
    static func horizontalSpan(
        for system: LeadSheetSystemLayout,
        layoutStyle: ChartLayoutStyle
    ) -> (minX: CGFloat, maxX: CGFloat) {
        guard layoutStyle == .rhythmSectionSheet,
              let firstMeasure = system.measures.first,
              let lastMeasure = system.measures.last else {
            return (system.frame.minX, system.frame.maxX)
        }

        let structuralStartX = rhythmSectionSystemStartX(
            for: firstMeasure,
            staffSpace: system.staffSpace
        )
        // The first Rhythm measure owns a leading setup extension for the clef,
        // key signature, and (on the first system) meter. A leading repeat sits
        // at the musical measure boundary, to the right of that extension. Staff
        // lines still have to run behind the setup notation, so a repeat must
        // never become the visible start of the staff.
        let startX = min(system.frame.minX, structuralStartX)
        let endX = rhythmSectionSystemEndX(
            for: lastMeasure,
            staffSpace: system.staffSpace
        )
        let minX = min(startX, endX)
        let maxX = max(startX, endX)

        // Repeat markers and editable measure frames are derived independently.
        // Never let a transient invalid or collapsed edge suppress the staff.
        guard minX.isFinite,
              maxX.isFinite,
              maxX - minX >= max(1, system.staffSpace) else {
            return (system.frame.minX, system.frame.maxX)
        }

        return (minX, maxX)
    }

    private static func rhythmSectionSystemStartX(
        for measure: LeadSheetMeasureLayout,
        staffSpace: CGFloat
    ) -> CGFloat {
        if let leadingRepeatFrame = measure.repeatMarkerLayouts
            .filter({ $0.edge == .leading })
            .map(\.frame)
            .min(by: { $0.minX < $1.minX }) {
            return leadingRepeatFrame.minX
        }

        let barline = measure.leadingBarline ?? .single
        let x = measure.frame.minX
        switch barline {
        case .single:
            return x
        case .double, .final:
            return x - LeadSheetBarlineMetrics.separation(staffSpace: staffSpace)
        }
    }

    private static func rhythmSectionSystemEndX(
        for measure: LeadSheetMeasureLayout,
        staffSpace: CGFloat
    ) -> CGFloat {
        if let trailingRepeatFrame = measure.repeatMarkerLayouts
            .filter({ $0.edge == .trailing })
            .map(\.frame)
            .max(by: { $0.maxX < $1.maxX }) {
            return trailingRepeatFrame.maxX
        }

        let x = measure.trailingBarlineFrame.midX
        switch measure.barlineAfter {
        case .single:
            return x
        case .double, .final:
            return x + LeadSheetBarlineMetrics.separation(staffSpace: staffSpace) / 2
        }
    }
}

struct LeadSheetChordRenderFit {
    var rootFontSize: CGFloat
    var horizontalScale: CGFloat
    var naturalWidth: CGFloat
    var renderedWidth: CGFloat
    var minimumReadableWidth: CGFloat
    var meetsReadableMinimum: Bool
}

enum LeadSheetChordTextFitting {
    // Standalone legacy calculation retained for compatibility. Interactive
    // chord rendering no longer fits its typography to an available width.
    static func fit(
        availableWidth: CGFloat,
        preferredRootFontSize: CGFloat,
        minimumRootFontSize: CGFloat,
        preferredNaturalWidth: CGFloat,
        maximumRootFontSize: CGFloat? = nil
    ) -> LeadSheetChordRenderFit {
        let availableWidth = availableWidth.isFinite ? max(0.01, availableWidth) : 0.01
        let preferredWidth = preferredNaturalWidth.isFinite ? max(0.01, preferredNaturalWidth) : 1
        let preferredSize = max(0.01, preferredRootFontSize)
        let fittingSize = preferredSize * min(1, availableWidth / preferredWidth)
        let requestedMaximum = maximumRootFontSize.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? preferredSize
        let rootSize = min(fittingSize, requestedMaximum)
        let naturalWidth = preferredWidth * rootSize / preferredSize
        let minimumReadableWidth = preferredWidth * min(preferredSize, minimumRootFontSize) / preferredSize
        return LeadSheetChordRenderFit(
            rootFontSize: rootSize,
            horizontalScale: 1,
            naturalWidth: naturalWidth,
            renderedWidth: naturalWidth,
            minimumReadableWidth: minimumReadableWidth,
            meetsReadableMinimum: rootSize + 0.001 >= min(preferredSize, minimumRootFontSize)
        )
    }
}

enum LeadSheetCueTextFontMatrix {
    static func italicTransform(inheriting matrix: CGAffineTransform) -> CGAffineTransform {
        let components = [matrix.a, matrix.b, matrix.c, matrix.d, matrix.tx, matrix.ty]
        let determinant = matrix.a * matrix.d - matrix.b * matrix.c
        let inherited = components.allSatisfy(\.isFinite) && determinant.isFinite
            && abs(determinant) > CGFloat.ulpOfOne ? matrix : .identity
        let shear = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
        return inherited.concatenating(shear)
    }
}

struct LeadSheetCueTextTypesetter {
    private let framesetter: CTFramesetter
    private let range: CFRange
    private let lineHeight: CGFloat
    let horizontalInset: CGFloat
    private let verticalInset: CGFloat

    init(text: String, font: UIFont, color: UIColor = .black, alignment: NSTextAlignment = .left,
         strokeWidth: CGFloat = 0, horizontalInset: CGFloat = 0, verticalInset: CGFloat = 0) {
        self.horizontalInset = max(0, horizontalInset)
        self.verticalInset = max(0, verticalInset)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
            .paragraphStyle: LeadSheetHeaderTextFittingPolicy.paragraphStyle(alignment: alignment)
        ]
        if strokeWidth != 0 {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = strokeWidth
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = color.cgColor
        }
        let attributed = NSAttributedString(string: text, attributes: attributes)
        framesetter = CTFramesetterCreateWithAttributedString(attributed)
        range = CFRange(location: 0, length: attributed.length)
        lineHeight = max(1, ceil(font.lineHeight))
    }

    func suggestedSize(width: CGFloat) -> CGSize {
        let size = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, range, nil,
            CGSize(width: max(1, width - horizontalInset * 2), height: CGFloat.greatestFiniteMagnitude), nil)
        return CGSize(width: size.width + horizontalInset * 2, height: size.height + verticalInset * 2)
    }

    func layout(width: CGFloat) -> (frame: CTFrame, textWidth: CGFloat, height: CGFloat, baselineShift: CGFloat, lineCount: Int) {
        func makeFrame(height: CGFloat) -> CTFrame {
            CTFramesetterCreateFrame(framesetter, range,
                CGPath(rect: CGRect(x: 0, y: 0, width: max(1, width - horizontalInset * 2), height: height), transform: nil), nil)
        }
        var height = max(1, ceil(suggestedSize(width: width).height) + 1)
        var frame = makeFrame(height: height)
        for _ in 0..<8 {
            if CTFrameGetVisibleStringRange(frame).length == range.length { break }
            height += lineHeight
            frame = makeFrame(height: height)
        }
        let lines = CTFrameGetLines(frame) as! [CTLine]
        guard !lines.isEmpty else { return (frame, 0, 1, 0, 0) }
        var origins = Array(repeating: CGPoint.zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        var bottom = CGFloat.infinity, top = -CGFloat.infinity, textWidth: CGFloat = 0
        for (line, origin) in zip(lines, origins) {
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
                - CTLineGetTrailingWhitespaceWidth(line)
            textWidth = max(textWidth, CGFloat(width))
            bottom = min(bottom, origin.y - descent)
            top = max(top, origin.y + ascent)
        }
        // Keep Core Text's baselines and line breaks, with only a small
        // drawing allowance outside the first and last lines.
        return (frame, textWidth + horizontalInset * 2,
            ceil(top - bottom) + 1 + verticalInset * 2, 0.5 - bottom + verticalInset, lines.count)
    }
}

struct LeadSheetNotationRenderer {
    let chart: Chart

    private var style: LeadSheetNotationStyle {
        LeadSheetNotationStyle(
            layoutStyle: chart.layoutStyle,
            documentStyle: chart.stylePreset,
            notationFont: chart.notationFont,
            typography: ChartTypographyResolver(chart: chart),
            engravingPreset: chart.engravingPreset
        )
    }

    func drawPaper(_ frame: CGRect, in context: CGContext, showsShadow: Bool = true) {
        if showsShadow {
            context.saveGState()
            let shadowColor = UIColor.black.withAlphaComponent(0.12).cgColor
            context.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: shadowColor)
            let shadowPath = UIBezierPath(roundedRect: frame, cornerRadius: 4)
            UIColor.white.setFill()
            shadowPath.fill()
            context.restoreGState()
        }

        let paperPath = UIBezierPath(rect: frame)
        style.paperFillColor.setFill()
        paperPath.fill()
        drawPaperRuling(in: frame, context: context)
        style.paperBorderColor.setStroke()
        paperPath.lineWidth = 1.2 * style.strokeScale
        paperPath.stroke()
    }

    private func drawPaperRuling(in frame: CGRect, context: CGContext) {
        guard style.paperRuling == .staffPaper else {
            return
        }

        context.saveGState()
        UIBezierPath(rect: frame).addClip()

        let rulingBounds = frame.insetBy(dx: 34, dy: 48)
        let staffLineSpacing: CGFloat = style.paperRulingStaffLineSpacing
        let staffGroupSpacing: CGFloat = style.paperRulingStaffGroupSpacing
        var groupTop = rulingBounds.minY
        style.paperRulingColor.setStroke()

        while groupTop <= rulingBounds.maxY {
            let groupPath = UIBezierPath()
            for lineIndex in 0..<5 {
                let y = groupTop + CGFloat(lineIndex) * staffLineSpacing
                guard y <= rulingBounds.maxY else {
                    continue
                }
                groupPath.move(to: CGPoint(x: rulingBounds.minX, y: y))
                groupPath.addLine(to: CGPoint(x: rulingBounds.maxX, y: y))
            }
            groupPath.lineWidth = style.paperRulingLineWidth
            groupPath.stroke()
            groupTop += staffGroupSpacing
        }

        context.restoreGState()
    }

    func drawHeader(_ header: LeadSheetHeaderLayout) {
        guard chart.headerInputMode == .typed else {
            return
        }

        let title = chart.title.trimmingCharacters(in: .whitespacesAndNewlines)
        drawHeaderText(
            style.headerTitleText(title),
            in: header.titleFrame,
            font: style.titleFont(size: style.titleFontSize),
            color: style.inkColor,
            alignment: .center
        )

        if let composerFrame = header.composerFrame,
           let composerCredit = normalizedText(chart.composerCredit) {
            drawHeaderText(
                composerCredit,
                in: composerFrame,
                font: style.metadataFont(size: style.headerMetadataFontSize),
                color: style.inkColor.withAlphaComponent(style.headerMetadataAlpha),
                alignment: .right
            )
        }

        if let styleNoteFrame = header.styleNoteFrame,
           let styleNote = LeadSheetPageLayoutEngine.resolvedStyleNote(for: chart) {
            drawHeaderText(
                styleNote,
                in: styleNoteFrame,
                font: style.metadataFont(size: style.headerMetadataFontSize),
                color: style.inkColor.withAlphaComponent(style.headerMetadataAlpha)
            )
        }

        if let keyFrame = header.keyFrame {
            drawHeaderText(
                chart.displayedDocumentKey.titleDisplayText,
                in: keyFrame,
                font: style.metadataFont(size: style.headerMetadataFontSize),
                color: style.inkColor.withAlphaComponent(style.headerMetadataAlpha),
                alignment: .center
            )
        }

        if let meterFrame = header.meterFrame {
            drawHeaderText(
                chart.defaultMeter.displayText,
                in: meterFrame,
                font: style.metadataFont(size: style.headerMetadataFontSize),
                color: style.inkColor.withAlphaComponent(style.headerMetadataAlpha),
                alignment: .center
            )
        }
    }

    func drawSectionText(_ text: String, in frame: CGRect) {
        if chart.layoutStyle == .simpleChordSheet || chart.layoutStyle == .rhythmSectionSheet {
            let isRhythmSection = chart.layoutStyle == .rhythmSectionSheet
            let font = style.sectionBadgeFont(size: isRhythmSection ? 13.5 : 15)
            let label = text.uppercased()
            let textWidth = (label as NSString).size(withAttributes: [.font: font]).width
            let boxHeight = min(frame.height, isRhythmSection ? 20 : 22)
            let horizontalPadding: CGFloat = isRhythmSection ? 7 : 8
            let boxWidth = min(frame.width, max(boxHeight, ceil(textWidth) + horizontalPadding))
            let boxFrame = CGRect(
                x: frame.minX,
                y: frame.minY,
                width: boxWidth,
                height: boxHeight
            )
            let boxPath = UIBezierPath(rect: boxFrame)
            style.inkColor.setFill()
            boxPath.fill()
            drawText(
                label,
                in: boxFrame.insetBy(dx: 2, dy: 0),
                font: font,
                color: style.paperFillColor,
                alignment: .center
            )
            return
        }

        drawText(
            text.uppercased(),
            in: frame,
            font: style.metadataFont(size: 15),
            color: style.inkColor.withAlphaComponent(0.9)
        )
    }

    func drawRoadmapText(_ text: String, in frame: CGRect) {
        let isRhythmSection = chart.layoutStyle == .rhythmSectionSheet
        drawRoadmapLabel(
            text.uppercased(),
            in: frame,
            font: navigationFont(size: (isRhythmSection ? 13.4 : 13) * chart.notationReadability.navigationScale),
            color: style.inkColor.withAlphaComponent(chart.notationReadability == .performance ? 1 : (isRhythmSection ? 0.86 : 0.78)),
            alignment: .right
        )
    }

    func cueTextFont(emphasis: CueEmphasis, scale: CGFloat, formatting: CueTextFormatting? = nil) -> UIFont {
        let base = style.textFont(size: LeadSheetCueTextTypography.fontSize(
            layoutStyle: chart.layoutStyle, emphasis: emphasis, scale: scale
        ))
        guard let formatting, formatting.isBold || formatting.isItalic else { return base }
        var font = base
        var traits = base.fontDescriptor.symbolicTraits
        if formatting.isBold { traits.insert(.traitBold) }
        if formatting.isItalic { traits.insert(.traitItalic) }
        if let descriptor = base.fontDescriptor.withSymbolicTraits(traits) {
            let candidate = UIFont(descriptor: descriptor, size: base.pointSize)
            if candidate.familyName == base.familyName { font = candidate }
        }
        // Single-face chart fonts can lack an italic companion. Slant that
        // same face rather than switching the cue to an unrelated family.
        if formatting.isItalic && !font.fontDescriptor.symbolicTraits.contains(.traitItalic) {
            let matrix = LeadSheetCueTextFontMatrix.italicTransform(inheriting: font.fontDescriptor.matrix)
            font = UIFont(descriptor: font.fontDescriptor.withMatrix(matrix), size: font.pointSize)
        }
        return font
    }

    private func cueTextTypesetter(text: String, emphasis: CueEmphasis, scale: CGFloat,
        formatting: CueTextFormatting?, alignment: CueTextAlignment, maximumWidth: CGFloat,
        color: UIColor = .black) -> LeadSheetCueTextTypesetter {
        let font = cueTextFont(emphasis: emphasis, scale: scale, formatting: formatting)
        let isBold = formatting?.isBold == true
        let isItalic = formatting?.isItalic == true
        let requestedInset: CGFloat = isItalic ? ceil(font.pointSize * 0.2) : (isBold ? 1 : 0)
        let inset = min(requestedInset, max(0, (maximumWidth - 1) / 2))
        let textAlignment: NSTextAlignment
        switch alignment {
        case .left: textAlignment = .left
        case .center: textAlignment = .center
        case .right: textAlignment = .right
        }
        return LeadSheetCueTextTypesetter(text: text, font: font, color: color, alignment: textAlignment,
            // A small fill-and-stroke emphasis also works for bundled fonts
            // without a bold companion; it preserves their chart-wide face.
            strokeWidth: isBold ? -1.5 : 0, horizontalInset: inset, verticalInset: isBold ? 1 : 0)
    }

    func cueTextRenderMetrics(for cueText: CueText, maximumWidth: CGFloat) -> (size: CGSize, lineCount: Int) {
        let widthLimit = maximumWidth.isFinite ? max(1, maximumWidth) : CGFloat.greatestFiniteMagnitude
        let typesetter = cueTextTypesetter(text: cueText.text, emphasis: cueText.emphasis,
            scale: CGFloat(cueText.scale), formatting: cueText.formatting, alignment: cueText.resolvedAlignment,
            maximumWidth: widthLimit)
        let suggested = typesetter.suggestedSize(width: widthLimit)
        var width = min(widthLimit, max(1, ceil(suggested.width) + 1))
        var measured = typesetter.layout(width: width)
        // Re-measure at the widest actual line so wrapping agrees with drawing.
        for _ in 0..<2 {
            let fitted = min(widthLimit, max(1, ceil(measured.textWidth) + 1))
            if abs(fitted - width) < 0.001 { break }
            width = fitted
            measured = typesetter.layout(width: width)
        }
        return (CGSize(width: width, height: measured.height), measured.lineCount)
    }

    func drawCueText(_ cueTextLayout: LeadSheetCueTextLayout) {
        let alpha: CGFloat
        switch cueTextLayout.emphasis {
        case .subtle:
            alpha = chart.layoutStyle == .rhythmSectionSheet ? 0.72 : 0.68
        case .normal:
            alpha = chart.layoutStyle == .rhythmSectionSheet ? 0.82 : 0.78
        case .strong:
            alpha = chart.layoutStyle == .rhythmSectionSheet ? 0.92 : 0.88
        }

        let rect = cueTextLayout.frame
        guard let context = UIGraphicsGetCurrentContext(), rect.width >= 1, rect.height >= 1 else { return }
        let typesetter = cueTextTypesetter(text: cueTextLayout.text, emphasis: cueTextLayout.emphasis,
            scale: cueTextLayout.scale, formatting: cueTextLayout.formatting,
            alignment: cueTextLayout.formatting?.alignment ?? (cueTextLayout.position == .trailingEdge ? .right : .left),
            maximumWidth: rect.width, color: style.inkColor.withAlphaComponent(alpha))
        let text = typesetter.layout(width: rect.width)
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: rect.minX + typesetter.horizontalInset, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: 0, y: text.baselineShift)
        CTFrameDraw(text.frame, context)
        context.restoreGState()
    }

    func drawEnding(_ endingLayout: LeadSheetEndingLayout) {
        let isRhythmSection = chart.layoutStyle == .rhythmSectionSheet
        let bracketY = endingLayout.frame.minY + 3
        let hookBottomY = endingLayout.frame.maxY
        let path = UIBezierPath()
        if endingLayout.showsLeadingHook {
            path.move(to: CGPoint(x: endingLayout.frame.minX, y: hookBottomY))
            path.addLine(to: CGPoint(x: endingLayout.frame.minX, y: bracketY))
        } else {
            path.move(to: CGPoint(x: endingLayout.frame.minX, y: bracketY))
        }
        path.addLine(to: CGPoint(x: endingLayout.frame.maxX, y: bracketY))
        if endingLayout.showsTrailingHook {
            path.addLine(to: CGPoint(x: endingLayout.frame.maxX, y: hookBottomY))
        }
        path.lineWidth = (isRhythmSection ? 1.45 : 1.35) * style.strokeScale * chart.notationReadability.strokeScale
        path.lineCapStyle = .butt
        path.lineJoinStyle = .miter
        style.inkColor.setStroke()
        path.stroke()

        guard endingLayout.showsText else {
            return
        }

        let labelFrame = endingLayout.labelFrame.isEmpty ? CGRect(
            x: endingLayout.frame.minX + 6,
            y: bracketY + 1,
            width: max(1, endingLayout.frame.width - 12),
            height: max(1, endingLayout.frame.height - 4)
        ) : endingLayout.labelFrame
        let fontSize = endingLayout.labelFontSize > 0
            ? endingLayout.labelFontSize
            : (isRhythmSection ? 12.4 : 12) * chart.notationReadability.navigationScale
        endingLabelAttributedText(endingLayout.text, fontSize: fontSize).draw(
            with: labelFrame,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
    }

    func endingLabelFont(size: CGFloat) -> UIFont {
        navigationFont(size: size)
    }

    func endingLabelAttributedText(_ text: String, fontSize: CGFloat) -> NSAttributedString {
        let isRhythmSection = chart.layoutStyle == .rhythmSectionSheet
        let color = chart.notationReadability == .performance
            ? style.inkColor
            : style.inkColor.withAlphaComponent(isRhythmSection ? 0.92 : 0.88)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .left
        paragraphStyle.lineBreakMode = .byWordWrapping
        let attributedText = LeadSheetRoadmapLabelFitting.attributedText(
            text,
            baseFont: endingLabelFont(size: fontSize),
            color: color,
            alignment: .left,
            symbolFontProvider: roadmapSymbolFont(for:baseFont:)
        )
        let fullRange = NSRange(location: 0, length: attributedText.length)
        attributedText.addAttribute(.paragraphStyle, value: paragraphStyle, range: fullRange)
        if chart.notationReadability == .performance {
            attributedText.addAttributes(
                [.strokeWidth: -1.2, .strokeColor: color],
                range: fullRange
            )
        }
        return attributedText
    }

    func drawRoadmapMarker(_ markerLayout: LeadSheetRoadmapMarkerLayout) {
        let isRhythmSection = chart.layoutStyle == .rhythmSectionSheet
        let baseFontSize = roadmapMarkerBaseFontSize(for: markerLayout)
        let label = markerLayout.text.uppercased()
        let labelFrame = roadmapMarkerLabelFrame(for: markerLayout)
        let color = style.inkColor.withAlphaComponent(chart.notationReadability == .performance ? 1 : (isRhythmSection ? 0.94 : 0.88))

        // Standalone Coda and Segno markers must not pass through attributed-text
        // fitting. Some SMuFL fonts (notably Finale Broadway) expose a line height
        // several times taller than the visible outline, which makes the text
        // fitter shrink an otherwise correctly normalized glyph. Centering the
        // actual outline keeps its visible size stable across notation fonts.
        if drawStandaloneRoadmapNotationMarker(
            markerLayout.type,
            in: labelFrame,
            baseFontSize: baseFontSize,
            color: color
        ) {
            return
        }

        let fontSize = LeadSheetRoadmapLabelFitting.fittedBaseFontSize(
            for: label,
            in: labelFrame,
            baseFontSize: baseFontSize,
            minimumFontSize: roadmapMarkerMinimumFontSize(for: markerLayout),
            baseFontProvider: { navigationFont(size: $0) },
            symbolFontProvider: roadmapSymbolFont(for:baseFont:)
        )

        drawRoadmapLabel(
            label,
            in: labelFrame,
            font: navigationFont(size: fontSize),
            color: color,
            alignment: .center
        )
    }

    func measureNumberLayouts(for system: LeadSheetSystemLayout) -> [LeadSheetMeasureNumberLayout] {
        guard chart.showsMeasureNumbers else { return [] }
        if let labels = system.measureNumberLabels { return labels }
        let paintedChords = system.measures.flatMap { fittedChordLayouts($0.chordLayouts) }
            .map { chordPaintedBounds(for: $0) }
        return LeadSheetMeasureNumberLayoutPolicy.layouts(for: system, chart: chart,
            extraOccupiedFrames: paintedChords)
    }

    func drawStaffLines(for system: LeadSheetSystemLayout) {
        let staffSpace = system.staffSpace
        let horizontalSpan = LeadSheetStaffLineGeometry.horizontalSpan(
            for: system,
            layoutStyle: chart.layoutStyle
        )
        for lineY in system.staffLineYPositions {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: horizontalSpan.minX, y: lineY))
            path.addLine(to: CGPoint(x: horizontalSpan.maxX, y: lineY))
            path.lineWidth = style.staffLineWidth(staffSpace: staffSpace)
            style.inkColor.withAlphaComponent(style.staffLineAlpha).setStroke()
            path.stroke()
        }
        // Editor, PDF export and their previews already share this paint
        // seam. Numbers add no staff or measure spacing and own no source ink.
        for number in measureNumberLayouts(for: system) {
            drawText(number.text, in: number.frame,
                font: style.metadataFont(size: LeadSheetMeasureNumberLayoutPolicy.fontSize(for: chart)),
                color: style.inkColor.withAlphaComponent(0.75))
        }
    }

    func drawFreeInkArticulations(
        for paperPage: LeadSheetPaperPageLayout,
        pageLayout: LeadSheetPageLayout,
        in context: CGContext,
        excludingMarkID: UUID? = nil,
        excludingMeasureID: UUID? = nil
    ) {
        guard !chart.freeInkArticulations.isEmpty else { return }
        context.saveGState()
        context.clip(to: paperPage.frame)
        defer { context.restoreGState() }
        for mark in chart.freeInkArticulations where mark.id != excludingMarkID {
            guard let target = FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: pageLayout),
                  excludingMeasureID == nil || target.measureID != excludingMeasureID,
                  paperPage.frame.contains(target.center) else { continue }
            drawFreeInkArticulation(mark.kind, at: target)
        }
    }

    func drawFreeInkArticulation(_ kind: FreeInkArticulationKind, at target: FreeInkArticulationPlacement.Target) {
        let symbol: NotationGlyphCatalog.Symbol
        switch kind {
        case .fermata: symbol = target.isBelowStaff ? .fermataBelow : .fermataAbove
        case .accent: symbol = target.isBelowStaff ? .accentBelow : .accentAbove
        case .marcato: symbol = target.isBelowStaff ? .marcatoBelow : .marcatoAbove
        }
        var displayStaffSpace = target.staffSpace * 0.72
        if let box = style.glyphMetrics(for: symbol)?.boundingBox, box.width > 0, box.height > 0 {
            let glyphScale = CGFloat(chart.engravingPreset.glyphScale)
            displayStaffSpace = min(displayStaffSpace,
                                    target.markFrame.width / (CGFloat(box.width) * glyphScale),
                                    target.markFrame.height / (CGFloat(box.height) * glyphScale))
        }
        drawNotationSymbol(symbol, centeredAt: target.center, staffSpace: displayStaffSpace)
    }

    func drawClef(in frame: CGRect) {
        let symbol: NotationGlyphCatalog.Symbol = chart.renderedClef == .bass ? .bassClef : .trebleClef
        drawNotationSymbol(
            symbol,
            centeredAt: CGPoint(x: frame.midX, y: frame.midY + 2),
            staffSpace: style.defaultStaffSpace
        )
    }

    func drawKeySignature(_ layouts: [LeadSheetKeySignatureLayout]) {
        for layout in layouts {
            drawNotationSymbol(
                layout.symbol,
                centeredAt: layout.frame.center,
                staffSpace: layout.staffSpace
            )
        }
    }

    func drawKeyText(_ text: String, in frame: CGRect) {
        drawText(
            text,
            in: frame,
            font: style.metadataFont(size: min(13, frame.height * 0.72)),
            color: style.inkColor.withAlphaComponent(0.74),
            alignment: .center
        )
    }

    func drawTimeSignature(_ meter: Meter, in frame: CGRect) {
        if NotationGlyphCatalog.glyph(for: .timeSignatureDigit(meter.numerator)) != nil,
           NotationGlyphCatalog.glyph(for: .timeSignatureDigit(meter.denominator)) != nil {
            let digitStaffSpace = style.defaultStaffSpace * 0.84
            drawNotationSymbol(
                .timeSignatureDigit(meter.numerator),
                centeredAt: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.22),
                staffSpace: digitStaffSpace
            )
            drawNotationSymbol(
                .timeSignatureDigit(meter.denominator),
                centeredAt: CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.78),
                staffSpace: digitStaffSpace
            )
        } else {
            let numberHeight = frame.height * 0.42
            let fontSize = min(19, frame.height * 0.34)
            let numeratorRect = CGRect(
                x: frame.minX,
                y: frame.minY,
                width: frame.width,
                height: numberHeight
            )
            let denominatorRect = CGRect(
                x: frame.minX,
                y: frame.maxY - numberHeight,
                width: frame.width,
                height: numberHeight
            )
            drawText(
                "\(meter.numerator)",
                in: numeratorRect,
                font: style.timeSignatureFont(size: fontSize),
                color: style.inkColor,
                alignment: .center
            )
            drawText(
                "\(meter.denominator)",
                in: denominatorRect,
                font: style.timeSignatureFont(size: fontSize),
                color: style.inkColor,
                alignment: .center
            )
        }
    }

    func drawChord(_ chordLayout: LeadSheetChordLayout) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let compression = chordRenderFit(for: chordLayout).horizontalScale
        context.saveGState()
        defer { context.restoreGState() }
        // Compress the complete chord around its saved left anchor. A single
        // x-only transform covers root, suffix, bass, token gaps, and vector
        // music symbols without changing any font height or vertical position.
        context.translateBy(x: chordLayout.frame.minX, y: 0)
        context.scaleBy(x: compression, y: 1)
        context.translateBy(x: -chordLayout.frame.minX, y: 0)
        if chart.layoutStyle == .simpleChordSheet {
            drawSimpleChord(chordLayout)
            return
        }

        drawStructuredChord(chordLayout)
    }

    func chordRenderFit(for chordLayout: LeadSheetChordLayout) -> LeadSheetChordRenderFit {
        let configuredSize = chart.layoutStyle == .simpleChordSheet
            ? ChartTypographyResolver.simpleChordPrimaryFontSize
            : ChartTypographyResolver.structuredChordPrimaryFontSize
        let naturalSize = chordRenderSize(for: chordLayout, primaryFontSize: configuredSize)
        let horizontalScale = chordLayout.horizontalCompressionScale.isFinite
            ? min(1, max(0.35, chordLayout.horizontalCompressionScale))
            : 1
        let minimumSize = ChartTypographyResolver.minimumPracticalChordPrimaryFontSize
        return LeadSheetChordRenderFit(
            rootFontSize: configuredSize,
            horizontalScale: horizontalScale,
            naturalWidth: naturalSize.width,
            renderedWidth: naturalSize.width * horizontalScale,
            minimumReadableWidth: naturalSize.width * 0.35,
            meetsReadableMinimum: configuredSize + 0.001 >= minimumSize
        )
    }

    /// Uncompressed typography dimensions. Compression is a drawing transform,
    /// never a font-size change or a neighbor-driven fitting instruction.
    func chordRenderSize(for chordLayout: LeadSheetChordLayout, primaryFontSize: CGFloat) -> CGSize {
        let isSimple = chart.layoutStyle == .simpleChordSheet
        let rootSize = primaryFontSize.isFinite ? max(0.01, primaryFontSize) : 0.01
        let suffixSize = isSimple
            ? style.simpleChordSuffixFontSize(primarySize: rootSize)
            : style.structuredChordSuffixFontSize(primarySize: rootSize)
        let bassSize = isSimple
            ? style.simpleChordSlashBassFontSize(primarySize: rootSize)
            : style.structuredChordSlashBassFontSize(primarySize: rootSize)
        let runs = chordRenderRuns(
            for: chordLayout,
            rootFont: style.chordFont(size: rootSize),
            suffixFont: style.chordFont(size: suffixSize),
            slashBassFont: style.chordFont(size: bassSize),
            symbolFont: style.chordSymbolFont(size: suffixSize),
            suffixFontSize: suffixSize
        )
        let configuredSize = isSimple
            ? ChartTypographyResolver.simpleChordPrimaryFontSize
            : ChartTypographyResolver.structuredChordPrimaryFontSize
        let gapWidth = CGFloat(max(0, runs.count - 1))
            * ChartTypographyResolver.simpleChordTokenGapWidth * rootSize / configuredSize
        let rootHeight = runs.filter { $0.role == .primaryText }.map(\.size.height).max()
            ?? (chordLayout.text as NSString).size(withAttributes: [.font: style.chordFont(size: rootSize)]).height
        let suffixY = rootHeight * (isSimple ? 0.16 : 0.18)
        let bassHeight = runs.filter { $0.role == .slashBassText }.map(\.size.height).max() ?? 0
        let bassY = max(0, rootHeight - bassHeight * (isSimple ? 0.96 : 0.92))
        let totalHeight = runs.map { run -> CGFloat in
            switch run.role {
            case .primaryText: return run.size.height
            case .slashBassText: return bassY + run.size.height
            case .suffixText, .musicSymbol: return suffixY + run.size.height
            }
        }.max() ?? rootHeight
        return CGSize(
            width: max(0.01, runs.reduce(CGFloat(0)) { $0 + $1.size.width } + gapWidth),
            height: max(0.01, totalHeight)
        )
    }

    /// Conservative painted bounds from the same fonts, token advances and
    /// run origins used by drawChord. The final fixed outset covers raster
    /// antialiasing; callers solving a fit request zero and reserve it once.
    func chordPaintedBounds(for chordLayout: LeadSheetChordLayout) -> CGRect {
        let fit = chordRenderFit(for: chordLayout)
        return chordPaintedBounds(for: chordLayout, primaryFontSize: fit.rootFontSize,
            horizontalScale: fit.horizontalScale)
    }

    func chordPaintedBounds(for chordLayout: LeadSheetChordLayout, primaryFontSize: CGFloat,
        horizontalScale: CGFloat = 1, paintOutset: CGFloat = ImportedChordAutomaticFitPolicy.paintOutset) -> CGRect {
        let isSimple = chart.layoutStyle == .simpleChordSheet
        let rootSize = primaryFontSize.isFinite ? max(0.01, primaryFontSize) : 0.01
        let suffixSize = isSimple ? style.simpleChordSuffixFontSize(primarySize: rootSize)
            : style.structuredChordSuffixFontSize(primarySize: rootSize)
        let bassSize = isSimple ? style.simpleChordSlashBassFontSize(primarySize: rootSize)
            : style.structuredChordSlashBassFontSize(primarySize: rootSize)
        let rootFont = style.chordFont(size: rootSize)
        let runs = chordRenderRuns(for: chordLayout, rootFont: rootFont,
            suffixFont: style.chordFont(size: suffixSize), slashBassFont: style.chordFont(size: bassSize),
            symbolFont: style.chordSymbolFont(size: suffixSize), suffixFontSize: suffixSize)
        let rootHeight = runs.filter { $0.role == .primaryText }.map(\.size.height).max()
            ?? (chordLayout.text as NSString).size(withAttributes: [.font: rootFont]).height
        let bassHeight = runs.filter { $0.role == .slashBassText }.map(\.size.height).max() ?? 0
        let rootY = chordLayout.frame.midY - chordRenderSize(for: chordLayout, primaryFontSize: rootSize).height / 2
        let configuredSize = isSimple ? ChartTypographyResolver.simpleChordPrimaryFontSize
            : ChartTypographyResolver.structuredChordPrimaryFontSize
        let placed = positionedChordRuns(runs, originX: chordLayout.frame.minX, rootY: rootY,
            suffixY: rootY + rootHeight * (isSimple ? 0.16 : 0.18),
            slashBassY: rootY + max(0, rootHeight - bassHeight * (isSimple ? 0.96 : 0.92)),
            tokenGapWidth: ChartTypographyResolver.simpleChordTokenGapWidth * rootSize / configuredSize)
        var bounds = CGRect.null
        for item in placed {
            let ink = item.run.drawsVectorSymbol
                ? vectorChordSymbolPaintedBounds(item.run.text, in: item.frame)
                : ChordRenderSizeCache.paintedBounds(for: item.run.text, font: item.run.font)
                    .offsetBy(dx: item.frame.minX, dy: item.frame.minY)
            if !ink.isNull, !ink.isEmpty { bounds = bounds.union(ink) }
        }
        guard !bounds.isNull else { return .null }
        let scale = horizontalScale.isFinite ? min(1, max(0, horizontalScale)) : 1
        let outset = paintOutset.isFinite ? max(0, paintOutset) : 0
        return CGRect(x: chordLayout.frame.minX + (bounds.minX - chordLayout.frame.minX) * scale,
            y: bounds.minY, width: bounds.width * scale, height: bounds.height)
            .insetBy(dx: -outset, dy: -outset)
    }

    func fittedChordLayouts(_ chordLayouts: [LeadSheetChordLayout]) -> [LeadSheetChordLayout] {
        // Compatibility entry point shared by editor and export. Layout has
        // already resolved the user's horizontal compression. Neighboring
        // chords and the measure's available space never override that choice.
        chordLayouts
    }

    private func drawStructuredChord(_ chordLayout: LeadSheetChordLayout) {
        let rootFontSize = chordRenderFit(for: chordLayout).rootFontSize
        let suffixFontSize = style.structuredChordSuffixFontSize(primarySize: rootFontSize)
        let slashBassFontSize = style.structuredChordSlashBassFontSize(primarySize: rootFontSize)
        let rootFont = style.chordFont(size: rootFontSize)
        let suffixFont = style.chordFont(size: suffixFontSize)
        let slashBassFont = style.chordFont(size: slashBassFontSize)
        let symbolFont = style.chordSymbolFont(size: suffixFontSize)
        let runs = chordRenderRuns(
            for: chordLayout,
            rootFont: rootFont,
            suffixFont: suffixFont,
            slashBassFont: slashBassFont,
            symbolFont: symbolFont,
            suffixFontSize: suffixFontSize
        )
        let tokenGapWidth = ChartTypographyResolver.simpleChordTokenGapWidth
            * rootFontSize / ChartTypographyResolver.structuredChordPrimaryFontSize
        let startX = chordLayout.frame.minX
        let rootHeight = runs
            .filter { $0.role == .primaryText }
            .map(\.size.height)
            .max() ?? (chordLayout.text as NSString).size(withAttributes: [.font: rootFont]).height
        let rootY = chordLayout.frame.midY
            - chordRenderSize(for: chordLayout, primaryFontSize: rootFontSize).height / 2
        let suffixY = rootY + rootHeight * 0.18
        let slashBassHeight = runs
            .filter { $0.role == .slashBassText }
            .map(\.size.height)
            .max() ?? ("/B" as NSString).size(withAttributes: [.font: slashBassFont]).height
        let slashBassY = rootY + max(0, rootHeight - slashBassHeight * 0.92)

        drawChordRuns(runs, originX: startX, rootY: rootY, suffixY: suffixY, slashBassY: slashBassY, tokenGapWidth: tokenGapWidth)
    }

    private func drawSimpleChord(_ chordLayout: LeadSheetChordLayout) {
        let rootFontSize = chordRenderFit(for: chordLayout).rootFontSize
        let rootFont = style.chordFont(size: rootFontSize)
        let suffixFontSize = style.simpleChordSuffixFontSize(primarySize: rootFontSize)
        let slashBassFontSize = style.simpleChordSlashBassFontSize(primarySize: rootFontSize)
        let suffixFont = style.chordFont(size: suffixFontSize)
        let slashBassFont = style.chordFont(size: slashBassFontSize)
        let symbolFont = style.chordSymbolFont(size: suffixFontSize)
        let runs = chordRenderRuns(
            for: chordLayout,
            rootFont: rootFont,
            suffixFont: suffixFont,
            slashBassFont: slashBassFont,
            symbolFont: symbolFont,
            suffixFontSize: suffixFontSize
        )
        let tokenGapWidth = ChartTypographyResolver.simpleChordTokenGapWidth
            * rootFontSize / ChartTypographyResolver.simpleChordPrimaryFontSize
        let startX = chordLayout.frame.minX
        let rootHeight = runs
            .filter { $0.role == .primaryText }
            .map(\.size.height)
            .max() ?? (chordLayout.text as NSString).size(withAttributes: [.font: rootFont]).height
        let rootY = chordLayout.frame.midY
            - chordRenderSize(for: chordLayout, primaryFontSize: rootFontSize).height / 2
        let suffixY = rootY + rootHeight * 0.16
        let slashBassHeight = runs
            .filter { $0.role == .slashBassText }
            .map(\.size.height)
            .max() ?? ("/B" as NSString).size(withAttributes: [.font: slashBassFont]).height
        let slashBassY = rootY + max(0, rootHeight - slashBassHeight * 0.96)

        drawChordRuns(runs, originX: startX, rootY: rootY, suffixY: suffixY, slashBassY: slashBassY, tokenGapWidth: tokenGapWidth)
    }

    private func chordRenderRuns(
        for chordLayout: LeadSheetChordLayout,
        rootFont: UIFont,
        suffixFont: UIFont,
        slashBassFont: UIFont,
        symbolFont: UIFont,
        suffixFontSize: CGFloat
    ) -> [ChordRenderRun] {
        let tokens: [ChordTypographyToken]
        if let symbol = chordLayout.symbol {
            tokens = style.chordTokens(for: symbol)
        } else {
            let parts = SimpleChordTextParts(text: chordLayout.text)
            tokens = [
                ChordTypographyToken(text: parts.root, role: .primaryText),
                ChordTypographyToken(text: parts.suffix, role: .suffixText)
            ].filter { !$0.text.isEmpty }
        }

        return tokens.map { token in
            let font: UIFont
            switch token.role {
            case .primaryText:
                font = rootFont
            case .suffixText:
                font = suffixFont
            case .slashBassText:
                font = slashBassFont
            case .musicSymbol:
                font = suffixFont.supportsNotationGlyph(token.text) ? suffixFont : symbolFont
            }

            let drawsVectorSymbol = token.role == .musicSymbol
                && !font.supportsNotationGlyph(token.text)
            let size = drawsVectorSymbol
                ? vectorChordSymbolSize(for: token.text, fontSize: suffixFontSize)
                : ChordRenderSizeCache.size(for: token.text, font: font)

            return ChordRenderRun(
                text: token.text,
                role: token.role,
                font: font,
                size: size,
                drawsVectorSymbol: drawsVectorSymbol
            )
        }
    }

    private func positionedChordRuns(_ runs: [ChordRenderRun], originX: CGFloat,
        rootY: CGFloat, suffixY: CGFloat, slashBassY: CGFloat,
        tokenGapWidth: CGFloat) -> [PositionedChordRenderRun] {
        var cursorX = originX
        return runs.enumerated().map { index, run in
            if index > 0 { cursorX += tokenGapWidth }
            let y: CGFloat
            switch run.role {
            case .primaryText: y = rootY
            case .slashBassText: y = slashBassY
            case .suffixText, .musicSymbol: y = suffixY
            }
            let frame = run.drawsVectorSymbol
                ? CGRect(x: cursorX, y: y + run.size.height * 0.12,
                    width: run.size.width, height: run.size.height * 0.78)
                : CGRect(origin: CGPoint(x: cursorX, y: y), size: run.size)
            cursorX += run.size.width
            return PositionedChordRenderRun(run: run, frame: frame)
        }
    }

    private func drawChordRuns(_ runs: [ChordRenderRun], originX: CGFloat,
        rootY: CGFloat, suffixY: CGFloat, slashBassY: CGFloat, tokenGapWidth: CGFloat) {
        for item in positionedChordRuns(runs, originX: originX, rootY: rootY,
            suffixY: suffixY, slashBassY: slashBassY, tokenGapWidth: tokenGapWidth) {
            if item.run.drawsVectorSymbol {
                drawVectorChordSymbol(item.run.text, in: item.frame)
            } else {
                (item.run.text as NSString).draw(at: item.frame.origin,
                    withAttributes: [.font: item.run.font, .foregroundColor: style.inkColor])
            }
        }
    }

    private func vectorChordSymbolPaintedBounds(_ text: String, in frame: CGRect) -> CGRect {
        let lineWidth = max(CGFloat(0.01), min(frame.width, frame.height) * 0.1)
        switch text {
        case "△", "Δ", "∆":
            // Round joins and the half-stroke-inset vertices stay in frame.
            return frame
        case "°":
            return frame.insetBy(dx: frame.width * 0.08, dy: frame.height * 0.08)
                .insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        case "ø":
            // The diagonal extends one stroke beyond the circle, then its
            // round caps add another half stroke in both axes.
            return frame.insetBy(dx: frame.width * 0.12, dy: frame.height * 0.12)
                .insetBy(dx: -lineWidth * 1.5, dy: -lineWidth * 1.5)
        default:
            return frame
        }
    }

    private func vectorChordSymbolSize(for text: String, fontSize: CGFloat) -> CGSize {
        switch text {
        case "△", "Δ", "∆":
            return CGSize(width: fontSize * 0.78, height: fontSize * 0.82)
        case "ø":
            return CGSize(width: fontSize * 0.72, height: fontSize * 0.86)
        case "°":
            return CGSize(width: fontSize * 0.46, height: fontSize * 0.66)
        default:
            return CGSize(width: fontSize * 0.62, height: fontSize * 0.8)
        }
    }

    private func drawVectorChordSymbol(_ text: String, in frame: CGRect) {
        let lineWidth = max(CGFloat(0.01), min(frame.width, frame.height) * 0.1)
        style.inkColor.setStroke()

        switch text {
        case "△", "Δ", "∆":
            let triangle = UIBezierPath()
            triangle.move(to: CGPoint(x: frame.midX, y: frame.minY + lineWidth / 2))
            triangle.addLine(to: CGPoint(x: frame.maxX - lineWidth / 2, y: frame.maxY - lineWidth / 2))
            triangle.addLine(to: CGPoint(x: frame.minX + lineWidth / 2, y: frame.maxY - lineWidth / 2))
            triangle.close()
            triangle.lineWidth = lineWidth
            triangle.lineJoinStyle = .round
            triangle.stroke()
        case "°", "ø":
            let circleFrame = text == "ø"
                ? frame.insetBy(dx: frame.width * 0.12, dy: frame.height * 0.12)
                : frame.insetBy(dx: frame.width * 0.08, dy: frame.height * 0.08)
            let circle = UIBezierPath(ovalIn: circleFrame)
            circle.lineWidth = lineWidth
            circle.stroke()

            if text == "ø" {
                let slash = UIBezierPath()
                slash.move(to: CGPoint(x: circleFrame.minX - lineWidth, y: circleFrame.maxY + lineWidth))
                slash.addLine(to: CGPoint(x: circleFrame.maxX + lineWidth, y: circleFrame.minY - lineWidth))
                slash.lineWidth = lineWidth
                slash.lineCapStyle = .round
                slash.stroke()
            }
        default:
            break
        }
    }

    func drawNote(_ noteLayout: LeadSheetNoteLayout) {
        switch noteLayout.symbolStyle {
        case .pitchedNote:
            drawPitchedNote(noteLayout)
        case .slash:
            drawSlashNote(noteLayout)
        case .wholeRest:
            drawRest(.wholeRest, for: noteLayout)
        case .halfRest:
            drawRest(.halfRest, for: noteLayout)
        case .quarterRest:
            drawRest(.quarterRest, for: noteLayout)
        case .sixteenthRest:
            drawRest(.sixteenthRest, for: noteLayout)
        case .eighthRest:
            drawRest(.eighthRest, for: noteLayout)
        case .measureRepeat:
            drawMeasureRepeat(for: noteLayout)
        }
    }

    func notePaintedBounds(_ noteLayout: LeadSheetNoteLayout) -> CGRect {
        noteLayout.paintedBounds(
            stemWidth: style.stemWidth(staffSpace: noteLayout.staffSpace),
            beamThickness: style.beamThickness(staffSpace: noteLayout.staffSpace),
            tieWidth: style.tieMidpointWidth(staffSpace: noteLayout.staffSpace)
        ) { symbol, point, anchorName in
            guard let glyph = NotationGlyphCatalog.glyph(for: symbol) else { return nil }
            let metrics = style.glyphMetrics(for: symbol)
            let fontSize = style.notationGlyphPointSize(for: symbol, staffSpace: noteLayout.staffSpace, metrics: metrics)
            let font = style.notationGlyphFont(size: fontSize, requiring: glyph)
            guard let path = NotationGlyphPathCache.path(for: glyph, font: font),
                  let centerAnchor = metrics?.boundingBox?.center else {
                let size = (glyph as NSString).size(withAttributes: [.font: font])
                return CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
            }
            let anchor = anchorName.flatMap { metrics?.anchor(named: $0) } ?? centerAnchor
            let scale = fontSize / 4
            let origin = CGPoint(x: point.x - CGFloat(anchor.x) * scale, y: point.y + CGFloat(anchor.y) * scale)
            let box = path.boundingBoxOfPath
            return CGRect(x: origin.x + box.minX, y: origin.y - box.maxY, width: box.width, height: box.height)
        }
    }

    func drawBarline(_ barline: BarlineType, in frame: CGRect) {
        switch barline {
        case .single:
            drawSingleBarline(at: frame.midX, from: frame.minY, to: frame.maxY)
        case .double:
            let staffSpace = staffSpace(fromStaffHeight: frame.height)
            let separation = style.barlineSeparation(staffSpace: staffSpace)
            drawSingleBarline(at: frame.midX - separation / 2, from: frame.minY, to: frame.maxY)
            drawSingleBarline(at: frame.midX + separation / 2, from: frame.minY, to: frame.maxY)
        case .final:
            let staffSpace = staffSpace(fromStaffHeight: frame.height)
            let separation = style.barlineSeparation(staffSpace: staffSpace)
            drawSingleBarline(at: frame.midX - separation / 2, from: frame.minY, to: frame.maxY)
            drawSingleBarline(
                at: frame.midX + separation / 2,
                from: frame.minY,
                to: frame.maxY,
                semanticWidth: .thick
            )
        }
    }

    func drawSimpleChordStanzaTerminalBarline(
        for system: LeadSheetSystemLayout,
        paperFrame: CGRect
    ) {
        guard let terminalFrame = LeadSheetSimpleChordTerminalBarlineGeometry.barlineFrame(
            for: system,
            paperFrame: paperFrame,
            layoutStyle: chart.layoutStyle
        ) else {
            return
        }

        drawBarline(.single, in: terminalFrame)
    }

    func drawLeadingBarline(_ barline: BarlineType, at x: CGFloat, from startY: CGFloat, to endY: CGFloat) {
        switch barline {
        case .single:
            drawSingleBarline(at: x, from: startY, to: endY)
        case .double:
            let staffSpace = staffSpace(fromStaffHeight: endY - startY)
            let separation = style.barlineSeparation(staffSpace: staffSpace)
            drawSingleBarline(at: x - separation, from: startY, to: endY)
            drawSingleBarline(at: x, from: startY, to: endY)
        case .final:
            let staffSpace = staffSpace(fromStaffHeight: endY - startY)
            let separation = style.barlineSeparation(staffSpace: staffSpace)
            drawSingleBarline(at: x - separation, from: startY, to: endY)
            drawSingleBarline(
                at: x,
                from: startY,
                to: endY,
                semanticWidth: .thick
            )
        }
    }

    func drawRepeatMarker(_ marker: LeadSheetRepeatMarkerLayout) {
        drawRepeatBoundary([marker])
    }

    /// Conservative painted envelope of the same repeat boundary geometry used
    /// below. Its left edge includes only the dots/wings actually present.
    func repeatBoundaryPaintedBounds(_ markers: [LeadSheetRepeatMarkerLayout],
        trailingLineX overrideX: CGFloat? = nil) -> CGRect? {
        guard let first = markers.first else { return nil }
        let frame = markers.dropFirst().reduce(first.frame) { $0.union($1.frame) }
        let metrics = LeadSheetRepeatReadabilityMetrics(chart: chart, staffHeight: frame.height)
        let trailingLineX = overrideX ?? first.frame.midX + metrics.separation / 2
        let leadingLineX = overrideX.map { $0 - metrics.separation }
            ?? first.frame.midX - metrics.separation / 2
        let edges = Set(markers.map(\.edge))
        var left = leadingLineX - metrics.lineWidth / 2
        var right = trailingLineX + metrics.lineWidth / 2
        if edges.contains(.trailing) {
            left = min(left, leadingLineX - metrics.dotOffset - metrics.dotRadius)
        }
        if edges.contains(.leading) {
            right = max(right, trailingLineX + metrics.dotOffset + metrics.dotRadius)
        }
        if chart.repeatWings {
            if edges.contains(.leading) {
                left = min(left, leadingLineX - metrics.wingLineWidth / 2)
                right = max(right, leadingLineX + metrics.wingLength + metrics.wingLineWidth / 2)
            }
            if edges.contains(.trailing) {
                left = min(left, trailingLineX - metrics.wingLength - metrics.wingLineWidth / 2)
                right = max(right, trailingLineX + metrics.wingLineWidth / 2)
            }
        }
        return CGRect(x: left, y: frame.minY - metrics.verticalOutset,
            width: right - left, height: frame.height + 2 * metrics.verticalOutset)
    }

    func drawRepeatBoundary(
        _ markers: [LeadSheetRepeatMarkerLayout],
        trailingLineX overrideX: CGFloat? = nil
    ) {
        guard let firstMarker = markers.first else {
            return
        }

        let frame = markers
            .dropFirst()
            .reduce(firstMarker.frame) { partialFrame, marker in
                partialFrame.union(marker.frame)
            }
        let staffSpace = staffSpace(fromStaffHeight: frame.height)
        let metrics = LeadSheetRepeatReadabilityMetrics(chart: chart, staffHeight: frame.height)
        let separation = metrics.separation
        let lineWidth = metrics.lineWidth
        let dotRadius = metrics.dotRadius
        let dotOffset = metrics.dotOffset
        let centerX = firstMarker.frame.midX
        let trailingLineX = overrideX ?? centerX + separation / 2
        let leadingLineX = overrideX.map { $0 - separation }
            ?? centerX - separation / 2
        let edges = Set(markers.map(\.edge))

        drawRepeatBarline(
            at: leadingLineX,
            from: frame.minY,
            to: frame.maxY,
            width: lineWidth
        )

        if chart.repeatWings {
            if edges.contains(.leading) {
                drawRepeatWings(at: leadingLineX, direction: 1, in: frame, metrics: metrics)
            }
            if edges.contains(.trailing) {
                drawRepeatWings(at: trailingLineX, direction: -1, in: frame, metrics: metrics)
            }
        }
        drawRepeatBarline(
            at: trailingLineX,
            from: frame.minY,
            to: frame.maxY,
            width: lineWidth
        )

        if edges.contains(.trailing) {
            drawRepeatDots(
                atX: leadingLineX - dotOffset,
                in: frame,
                staffSpace: staffSpace,
                radius: dotRadius
            )
        }

        if edges.contains(.leading) {
            drawRepeatDots(
                atX: trailingLineX + dotOffset,
                in: frame,
                staffSpace: staffSpace,
                radius: dotRadius
            )
        }
    }

    func drawSingleBarline(
        at x: CGFloat,
        from startY: CGFloat,
        to endY: CGFloat,
        width: CGFloat? = nil,
        semanticWidth: BarlineStrokeWidth = .thin
    ) {
        let staffSpace = staffSpace(fromStaffHeight: endY - startY)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: startY))
        path.addLine(to: CGPoint(x: x, y: endY))
        let resolvedWidth = width.map { $0 * style.strokeScale }
            ?? style.barlineWidth(semanticWidth, staffSpace: staffSpace)
        path.lineWidth = chart.layoutStyle == .simpleChordSheet
            ? max(resolvedWidth * 1.65, 1.55 * style.strokeScale)
            : resolvedWidth
        style.inkColor.setStroke()
        path.stroke()
    }

    private func drawRepeatBarline(at x: CGFloat, from startY: CGFloat, to endY: CGFloat, width: CGFloat) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: startY))
        path.addLine(to: CGPoint(x: x, y: endY))
        path.lineWidth = width
        style.inkColor.setStroke()
        path.stroke()
    }

    private func drawRepeatWings(
        at x: CGFloat,
        direction: CGFloat,
        in frame: CGRect,
        metrics: LeadSheetRepeatReadabilityMetrics
    ) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: frame.minY))
        path.addLine(to: CGPoint(x: x + direction * metrics.wingLength, y: frame.minY - metrics.wingHeight))
        path.move(to: CGPoint(x: x, y: frame.maxY))
        path.addLine(to: CGPoint(x: x + direction * metrics.wingLength, y: frame.maxY + metrics.wingHeight))
        path.lineWidth = metrics.wingLineWidth
        path.lineCapStyle = .round
        style.inkColor.setStroke()
        path.stroke()
    }

    private func drawRepeatDots(
        atX dotX: CGFloat,
        in frame: CGRect,
        staffSpace: CGFloat,
        radius dotRadius: CGFloat
    ) {
        let dotCenters = [
            CGPoint(x: dotX, y: frame.midY - staffSpace / 2),
            CGPoint(x: dotX, y: frame.midY + staffSpace / 2)
        ]

        style.inkColor.setFill()
        for center in dotCenters {
            UIBezierPath(
                ovalIn: CGRect(
                    x: center.x - dotRadius,
                    y: center.y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )
            ).fill()
        }
    }

    func drawOpenMeasureHint(_ measure: LeadSheetMeasureLayout) {
        let guidePath = UIBezierPath()
        guidePath.move(to: CGPoint(x: measure.trailingBarlineFrame.midX, y: measure.staffFrame.minY))
        guidePath.addLine(to: CGPoint(x: measure.trailingBarlineFrame.midX, y: measure.staffFrame.maxY))
        guidePath.lineWidth = style.strokeScale
        guidePath.setLineDash([4, 4], count: 2, phase: 0)
        UIColor(white: 0.55, alpha: 0.6).setStroke()
        guidePath.stroke()
    }

    func drawText(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        alignment: NSTextAlignment = .left
    ) {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = .byClipping

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]

        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes,
            context: nil
        )
    }

    private func drawHeaderText(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        alignment: NSTextAlignment = .left
    ) {
        guard let context = UIGraphicsGetCurrentContext(),
              rect.width >= 1,
              rect.height >= 1,
              rect.width.isFinite,
              rect.height.isFinite else {
            return
        }
        let fittedFont = LeadSheetHeaderTextFittingPolicy.fittedFont(
            for: text,
            in: rect.size,
            font: font,
            alignment: alignment
        )
        let frame = LeadSheetHeaderTextFittingPolicy.textFrame(
            for: text,
            in: rect.size,
            font: fittedFont,
            color: color,
            alignment: alignment
        )
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        CTFrameDraw(frame, context)
        context.restoreGState()
    }

    private func drawRoadmapLabel(
        _ text: String,
        in rect: CGRect,
        font: UIFont,
        color: UIColor,
        alignment: NSTextAlignment
    ) {
        let attributedText = NSMutableAttributedString(attributedString: LeadSheetRoadmapLabelFitting.attributedText(
            text,
            baseFont: font,
            color: color,
            alignment: alignment,
            symbolFontProvider: roadmapSymbolFont(for:baseFont:)
        ))
        if chart.notationReadability == .performance {
            // Several bundled handwriting fonts have no bold face. Fill and stroke
            // their outlines so emphasis works with the selected notation style.
            attributedText.addAttributes(
                [.strokeWidth: -1.2, .strokeColor: color],
                range: NSRange(location: 0, length: attributedText.length)
            )
        }

        attributedText.draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            context: nil
        )
    }

    private func roadmapMarkerBaseFontSize(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGFloat {
        LeadSheetRoadmapMarkerTypography.baseFontSize(
            layoutStyle: chart.layoutStyle,
            type: markerLayout.type,
            scale: markerLayout.scale
        )
    }

    private func navigationFont(size: CGFloat) -> UIFont {
        guard chart.notationReadability == .performance else {
            return style.textFont(size: size)
        }
        return style.typography.textUIFont(
            size: size,
            weight: .bold,
            fallback: UIFont.systemFont(ofSize: size, weight: .bold)
        )
    }

    private func roadmapMarkerLabelFrame(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGRect {
        LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: markerLayout)
    }

    private func roadmapMarkerMinimumFontSize(for markerLayout: LeadSheetRoadmapMarkerLayout) -> CGFloat {
        LeadSheetRoadmapMarkerTypography.minimumFontSize(
            layoutStyle: chart.layoutStyle,
            type: markerLayout.type,
            scale: markerLayout.scale
        )
    }

    private func roadmapSymbolFont(for symbolGlyph: String, baseFont: UIFont) -> UIFont {
        style.notationGlyphFont(
            size: LeadSheetRoadmapMarkerTypography.notationSymbolPointSize(
                for: symbolGlyph,
                baseFontSize: baseFont.pointSize,
                notationFont: style.notationFont
            ),
            requiring: symbolGlyph
        )
    }

    @discardableResult
    private func drawStandaloneRoadmapNotationMarker(
        _ type: RoadmapType,
        in rect: CGRect,
        baseFontSize: CGFloat,
        color: UIColor
    ) -> Bool {
        let glyph: String
        switch type {
        case .codaMarker:
            glyph = NotationGlyphCatalog.coda
        case .segno:
            glyph = NotationGlyphCatalog.segno
        default:
            return false
        }

        let font = style.notationGlyphFont(
            size: LeadSheetRoadmapMarkerTypography.notationSymbolPointSize(
                for: glyph,
                baseFontSize: baseFontSize,
                notationFont: style.notationFont
            ),
            requiring: glyph
        )
        guard let glyphPath = NotationGlyphPathCache.path(for: glyph, font: font),
              let context = UIGraphicsGetCurrentContext() else {
            return false
        }

        let pathBounds = glyphPath.boundingBoxOfPath
        guard pathBounds.width.isFinite,
              pathBounds.height.isFinite,
              pathBounds.width > 0,
              pathBounds.height > 0 else {
            return false
        }

        let fitScale = min(
            1,
            min(rect.width / pathBounds.width, rect.height / pathBounds.height)
        )
        let origin = CGPoint(
            x: rect.midX - pathBounds.midX * fitScale,
            y: rect.midY + pathBounds.midY * fitScale
        )

        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: fitScale, y: -fitScale)
        context.addPath(glyphPath)
        context.setFillColor(color.cgColor)
        context.fillPath()
        context.restoreGState()
        return true
    }

    private func drawPitchedNote(_ noteLayout: LeadSheetNoteLayout) {
        drawNotationSymbol(
            noteLayout.noteheadSymbol ?? NotationNoteheadGlyph.pitched(noteLayout.headStyle).symbol,
            centeredAt: noteLayout.noteheadFrame.center,
            staffSpace: noteLayout.staffSpace
        )
        drawStemAndAdornment(for: noteLayout)
        drawSharedNoteAdornment(for: noteLayout)
    }

    private func drawSlashNote(_ noteLayout: LeadSheetNoteLayout) {
        drawNotationSymbol(
            noteLayout.noteheadSymbol ?? NotationNoteheadGlyph.slash(noteLayout.headStyle).symbol,
            centeredAt: noteLayout.noteheadFrame.center,
            staffSpace: noteLayout.staffSpace
        )
        drawStemAndAdornment(for: noteLayout)
        drawSharedNoteAdornment(for: noteLayout)
    }

    private func drawStemAndAdornment(for noteLayout: LeadSheetNoteLayout) {
        guard let stemStart = noteLayout.stemStart,
              let stemEnd = noteLayout.stemEnd else {
            return
        }

        let stemPath = UIBezierPath()
        stemPath.move(to: stemStart)
        stemPath.addLine(to: stemEnd)
        stemPath.lineWidth = style.stemWidth(staffSpace: noteLayout.staffSpace)
        style.inkColor.setStroke()
        stemPath.stroke()

        if let beamEndPoint = noteLayout.beamEndPoint {
            drawBeam(from: stemEnd, to: beamEndPoint, staffSpace: noteLayout.staffSpace)
            if noteLayout.flagStyle == .double {
                let secondaryOffset = Self.secondaryBeamOffset(
                    stemGoesUp: noteLayout.stemGoesUp,
                    beamThickness: style.beamThickness(staffSpace: noteLayout.staffSpace)
                )
                drawBeam(
                    from: CGPoint(x: stemEnd.x, y: stemEnd.y + secondaryOffset),
                    to: CGPoint(x: beamEndPoint.x, y: beamEndPoint.y + secondaryOffset),
                    staffSpace: noteLayout.staffSpace
                )
            }
        } else if noteLayout.flagStyle == .secondaryBackward {
            drawSecondaryBeamBackward(
                from: stemEnd,
                stemGoesUp: noteLayout.stemGoesUp,
                staffSpace: noteLayout.staffSpace
            )
        } else if noteLayout.flagStyle != .none {
            drawFlag(
                from: stemEnd,
                stemGoesUp: noteLayout.stemGoesUp,
                flagStyle: noteLayout.flagStyle,
                staffSpace: noteLayout.staffSpace
            )
        }
    }

    private func drawBeam(from stemEnd: CGPoint, to beamEndPoint: CGPoint, staffSpace: CGFloat) {
        let beamThickness = style.beamThickness(staffSpace: staffSpace)
        let beamPath = UIBezierPath()
        beamPath.move(to: stemEnd)
        beamPath.addLine(to: beamEndPoint)
        beamPath.addLine(to: CGPoint(x: beamEndPoint.x, y: beamEndPoint.y + beamThickness))
        beamPath.addLine(to: CGPoint(x: stemEnd.x, y: stemEnd.y + beamThickness))
        beamPath.close()
        style.inkColor.setFill()
        beamPath.fill()
    }

    private func drawSecondaryBeamBackward(from stemEnd: CGPoint, stemGoesUp: Bool, staffSpace: CGFloat) {
        let beamThickness = style.beamThickness(staffSpace: staffSpace)
        let secondaryOffset = Self.secondaryBeamOffset(stemGoesUp: stemGoesUp, beamThickness: beamThickness)
        let beamLength = staffSpace * 1.25
        let secondaryBeamY = stemEnd.y + secondaryOffset
        drawBeam(
            from: CGPoint(x: stemEnd.x - beamLength, y: secondaryBeamY),
            to: CGPoint(x: stemEnd.x, y: secondaryBeamY),
            staffSpace: staffSpace
        )
    }

    static func secondaryBeamOffset(stemGoesUp: Bool, beamThickness: CGFloat) -> CGFloat {
        beamThickness * (stemGoesUp ? 1.75 : -1.75)
    }

    private func drawFlag(
        from stemEnd: CGPoint,
        stemGoesUp: Bool,
        flagStyle: LeadSheetNoteLayout.FlagStyle,
        staffSpace: CGFloat
    ) {
        let flag: NotationGlyphCatalog.Symbol
        switch flagStyle {
        case .double:
            flag = stemGoesUp ? .flag16thUp : .flag16thDown
        case .single, .secondaryBackward, .none:
            flag = stemGoesUp ? .flag8thUp : .flag8thDown
        }
        let stemAnchorName = stemGoesUp ? "stemUpNW" : "stemDownSW"
        drawNotationSymbol(flag, anchoredAt: stemEnd, anchorName: stemAnchorName, staffSpace: staffSpace)
    }

    private func drawSharedNoteAdornment(for noteLayout: LeadSheetNoteLayout) {
        if let dotFrame = noteLayout.dotFrame {
            drawNotationSymbol(
                .augmentationDot,
                centeredAt: dotFrame.center,
                staffSpace: noteLayout.staffSpace
            )
        }

        if let tieFrame = noteLayout.tieFrame {
            drawTie(in: tieFrame, staffSpace: noteLayout.staffSpace)
        }
    }

    private func drawTie(in tieFrame: CGRect, staffSpace: CGFloat) {
        let tiePath = UIBezierPath()
        tiePath.move(to: CGPoint(x: tieFrame.minX, y: tieFrame.maxY))
        tiePath.addCurve(
            to: CGPoint(x: tieFrame.maxX, y: tieFrame.maxY),
            controlPoint1: CGPoint(x: tieFrame.minX + tieFrame.width * 0.28, y: tieFrame.minY),
            controlPoint2: CGPoint(x: tieFrame.maxX - tieFrame.width * 0.28, y: tieFrame.minY)
        )
        tiePath.lineWidth = style.tieMidpointWidth(staffSpace: staffSpace)
        style.inkColor.setStroke()
        tiePath.stroke()
    }

    private func drawRest(_ rest: NotationRestGlyph, for noteLayout: LeadSheetNoteLayout) {
        drawNotationSymbol(
            rest.symbol,
            centeredAt: rest.center(from: noteLayout.noteheadFrame),
            staffSpace: noteLayout.staffSpace
        )
        drawSharedNoteAdornment(for: noteLayout)
    }

    private func drawMeasureRepeat(for noteLayout: LeadSheetNoteLayout) {
        let fontSize = max(CGFloat(16), noteLayout.staffSpace * 1.55)
        drawText(
            ChordSymbol.chordRepeatDisplayText,
            in: noteLayout.noteheadFrame,
            font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
            color: style.inkColor,
            alignment: .center
        )
    }

    private func drawNotationSymbol(
        _ symbol: NotationGlyphCatalog.Symbol,
        centeredAt center: CGPoint,
        staffSpace: CGFloat
    ) {
        guard let glyph = NotationGlyphCatalog.glyph(for: symbol) else {
            return
        }
        let metrics = style.glyphMetrics(for: symbol)
        let fontSize = style.notationGlyphPointSize(
            for: symbol,
            staffSpace: staffSpace,
            metrics: metrics
        )

        if let centerAnchor = metrics?.boundingBox?.center,
           drawNotationGlyphPath(
            glyph,
            anchoredAt: center,
            smuflAnchor: centerAnchor,
            fontSize: fontSize
           ) {
            return
        }

        drawNotationGlyph(
            glyph,
            centeredAt: center,
            fontSize: fontSize
        )
    }

    private func drawNotationSymbol(
        _ symbol: NotationGlyphCatalog.Symbol,
        anchoredAt anchorPoint: CGPoint,
        anchorName: String,
        staffSpace: CGFloat
    ) {
        guard let glyph = NotationGlyphCatalog.glyph(for: symbol) else {
            return
        }
        let metrics = style.glyphMetrics(for: symbol)
        let fontSize = style.notationGlyphPointSize(
            for: symbol,
            staffSpace: staffSpace,
            metrics: metrics
        )

        guard let anchor = metrics?.anchor(named: anchorName),
              drawNotationGlyphPath(
                glyph,
                anchoredAt: anchorPoint,
                smuflAnchor: anchor,
                fontSize: fontSize
              ) else {
            drawNotationSymbol(symbol, centeredAt: anchorPoint, staffSpace: staffSpace)
            return
        }
    }

    private func drawNotationGlyph(
        _ glyph: String,
        in rect: CGRect,
        fontSize: CGFloat,
        alignment: NSTextAlignment = .center
    ) {
        drawText(
            glyph,
            in: rect,
            font: style.notationGlyphFont(size: fontSize, requiring: glyph),
            color: style.inkColor,
            alignment: alignment
        )
    }

    private func drawNotationGlyph(_ glyph: String, centeredAt center: CGPoint, fontSize: CGFloat) {
        let font = style.notationGlyphFont(size: fontSize, requiring: glyph)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: style.inkColor
        ]
        let glyphSize = (glyph as NSString).size(withAttributes: attributes)
        let origin = CGPoint(
            x: center.x - glyphSize.width / 2,
            y: center.y - glyphSize.height / 2
        )
        (glyph as NSString).draw(at: origin, withAttributes: attributes)
    }

    @discardableResult
    private func drawNotationGlyphPath(
        _ glyph: String,
        anchoredAt anchorPoint: CGPoint,
        smuflAnchor: SmuflPoint,
        fontSize: CGFloat
    ) -> Bool {
        let font = style.notationGlyphFont(size: fontSize, requiring: glyph)
        guard let glyphPath = NotationGlyphPathCache.path(for: glyph, font: font),
              let context = UIGraphicsGetCurrentContext() else {
            return false
        }

        let smuflScale = fontSize / 4
        let glyphOrigin = CGPoint(
            x: anchorPoint.x - CGFloat(smuflAnchor.x) * smuflScale,
            y: anchorPoint.y + CGFloat(smuflAnchor.y) * smuflScale
        )

        context.saveGState()
        context.translateBy(x: glyphOrigin.x, y: glyphOrigin.y)
        context.scaleBy(x: 1, y: -1)
        context.addPath(glyphPath)
        context.setFillColor(style.inkColor.cgColor)
        context.fillPath()
        context.restoreGState()
        return true
    }

    private func normalizedText(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func staffSpace(fromStaffHeight height: CGFloat) -> CGFloat {
        max(1, (height - 4) / 4)
    }
}

private enum LeadSheetPaperRuling {
    case none
    case staffPaper
}

private struct LeadSheetNotationStyle {
    let layoutStyle: ChartLayoutStyle
    let documentStyle: StylePreset
    let notationFont: NotationFontPreset
    let typography: ChartTypographyResolver
    let engravingPreset: EngravingPreset
    let defaultStaffSpace: CGFloat = 10.5

    private var smuflDefaults: SmuflEngravingDefaults {
        notationFont.smuflEngravingDefaults
    }

    var strokeScale: CGFloat {
        engravingPreset.strokeScale
    }

    func staffLineWidth(staffSpace: CGFloat) -> CGFloat {
        scaledStaffSpaceValue(smuflDefaults.staffLineThickness, staffSpace: staffSpace, minimum: 0.7)
            * sheetStaffLineScale
    }

    func stemWidth(staffSpace: CGFloat) -> CGFloat {
        scaledStaffSpaceValue(smuflDefaults.stemThickness, staffSpace: staffSpace, minimum: 0.75)
    }

    func beamThickness(staffSpace: CGFloat) -> CGFloat {
        scaledStaffSpaceValue(smuflDefaults.beamThickness, staffSpace: staffSpace, minimum: 2.5)
    }

    func barlineWidth(_ width: BarlineStrokeWidth, staffSpace: CGFloat) -> CGFloat {
        switch width {
        case .thin:
            return LeadSheetBarlineMetrics.thinWidth(staffSpace: staffSpace, strokeScale: strokeScale)
        case .thick:
            return LeadSheetBarlineMetrics.thickWidth(staffSpace: staffSpace, strokeScale: strokeScale)
        }
    }

    func repeatLineWidth(staffSpace: CGFloat) -> CGFloat {
        LeadSheetBarlineMetrics.repeatLineWidth(
            staffSpace: staffSpace,
            strokeScale: strokeScale,
            layoutStyle: layoutStyle
        )
    }

    func barlineSeparation(staffSpace: CGFloat) -> CGFloat {
        LeadSheetBarlineMetrics.separation(staffSpace: staffSpace)
    }

    func repeatBarlineSeparation(staffSpace: CGFloat) -> CGFloat {
        LeadSheetBarlineMetrics.repeatSeparation(
            staffSpace: staffSpace,
            layoutStyle: layoutStyle
        )
    }

    func repeatDotRadius(staffSpace: CGFloat) -> CGFloat {
        LeadSheetBarlineMetrics.repeatDotRadius(
            staffSpace: staffSpace,
            layoutStyle: layoutStyle
        )
    }

    func repeatDotOffset(thinLineWidth: CGFloat, dotRadius: CGFloat, staffSpace: CGFloat) -> CGFloat {
        LeadSheetBarlineMetrics.repeatDotOffset(
            thinLineWidth: thinLineWidth,
            dotRadius: dotRadius,
            staffSpace: staffSpace,
            layoutStyle: layoutStyle
        )
    }

    func tieMidpointWidth(staffSpace: CGFloat) -> CGFloat {
        scaledStaffSpaceValue(smuflDefaults.tieMidpointThickness, staffSpace: staffSpace, minimum: 0.9)
    }

    var glyphScale: CGFloat {
        CGFloat(engravingPreset.glyphScale)
    }

    var inkColor: UIColor {
        switch documentStyle {
        case .cleanStudio:
            return UIColor(white: 0.055, alpha: 1)
        case .gigSheet:
            return UIColor(white: 0.035, alpha: 1)
        case .plainWhite:
            return UIColor(white: 0.07, alpha: 1)
        case .rehearsalDraft:
            return UIColor(white: 0.18, alpha: 1)
        }
    }

    var paperFillColor: UIColor {
        switch layoutStyle {
        case .simpleChordSheet, .leadSheet:
            switch documentStyle {
            case .cleanStudio:
                return UIColor(red: 1.0, green: 0.976, blue: 0.892, alpha: 1)
            case .gigSheet:
                return UIColor(red: 0.988, green: 0.965, blue: 0.906, alpha: 1)
            case .plainWhite:
                return UIColor(white: 1.0, alpha: 1)
            case .rehearsalDraft:
                return UIColor(white: 1.0, alpha: 1)
            }
        case .rhythmSectionSheet:
            switch documentStyle {
            case .cleanStudio:
                return UIColor(red: 0.992, green: 0.975, blue: 0.922, alpha: 1)
            case .gigSheet:
                return UIColor(red: 0.962, green: 0.986, blue: 0.982, alpha: 1)
            case .plainWhite:
                return UIColor(white: 1.0, alpha: 1)
            case .rehearsalDraft:
                return UIColor(red: 0.988, green: 0.992, blue: 0.996, alpha: 1)
            }
        }
    }

    var paperBorderColor: UIColor {
        switch documentStyle {
        case .cleanStudio:
            return UIColor(red: 0.62, green: 0.52, blue: 0.38, alpha: 1)
        case .gigSheet:
            return layoutStyle == .rhythmSectionSheet
                ? UIColor(red: 0.42, green: 0.54, blue: 0.55, alpha: 1)
                : UIColor(red: 0.55, green: 0.48, blue: 0.38, alpha: 1)
        case .plainWhite:
            return UIColor(white: 0.70, alpha: 1)
        case .rehearsalDraft:
            return UIColor(white: 0.62, alpha: 1)
        }
    }

    var paperRuling: LeadSheetPaperRuling {
        guard layoutStyle == .simpleChordSheet else {
            return .none
        }

        switch documentStyle {
        case .cleanStudio, .plainWhite:
            return .none
        case .gigSheet, .rehearsalDraft:
            return .staffPaper
        }
    }

    var paperRulingColor: UIColor {
        switch documentStyle {
        case .cleanStudio, .plainWhite:
            return UIColor.clear
        case .gigSheet:
            return UIColor(red: 0.34, green: 0.40, blue: 0.42, alpha: 0.14)
        case .rehearsalDraft:
            return UIColor(white: 0.42, alpha: 0.12)
        }
    }

    var paperRulingLineWidth: CGFloat {
        switch documentStyle {
        case .cleanStudio, .plainWhite:
            return 0
        case .gigSheet:
            return 0.7
        case .rehearsalDraft:
            return 0.55
        }
    }

    var paperRulingStaffLineSpacing: CGFloat {
        switch documentStyle {
        case .cleanStudio, .plainWhite:
            return 0
        case .gigSheet:
            return 7.2
        case .rehearsalDraft:
            return 7.0
        }
    }

    var paperRulingStaffGroupSpacing: CGFloat {
        switch documentStyle {
        case .cleanStudio, .plainWhite:
            return 0
        case .gigSheet:
            return 74
        case .rehearsalDraft:
            return 78
        }
    }

    var staffLineAlpha: CGFloat {
        switch layoutStyle {
        case .simpleChordSheet:
            return 0.72
        case .leadSheet:
            return 0.74
        case .rhythmSectionSheet:
            switch documentStyle {
            case .cleanStudio:
                return 0.78
            case .gigSheet:
                return 0.9
            case .plainWhite:
                return 0.72
            case .rehearsalDraft:
                return 0.58
            }
        }
    }

    private var sheetStaffLineScale: CGFloat {
        guard layoutStyle == .rhythmSectionSheet else {
            return 1
        }

        switch documentStyle {
        case .cleanStudio:
            return 1
        case .gigSheet:
            return 1.18
        case .plainWhite:
            return 1
        case .rehearsalDraft:
            return 0.82
        }
    }

    var titleFontSize: CGFloat {
        layoutStyle == .simpleChordSheet ? 24 : 38
    }

    var headerMetadataFontSize: CGFloat {
        layoutStyle == .simpleChordSheet ? 18 : 14
    }

    var headerMetadataAlpha: CGFloat {
        layoutStyle == .simpleChordSheet ? 0.92 : 0.8
    }

    func headerTitleText(_ rawTitle: String) -> String {
        guard !rawTitle.isEmpty else {
            return layoutStyle == .simpleChordSheet ? "Untitled Chart" : "UNTITLED CHART"
        }

        return layoutStyle == .simpleChordSheet ? rawTitle : rawTitle.uppercased()
    }

    func titleFont(size: CGFloat) -> UIFont {
        if layoutStyle == .simpleChordSheet {
            return typography.headerUIFont(
                size: size,
                weight: .bold,
                fallback: UIFont.systemFont(ofSize: size, weight: .bold)
            )
        }

        let fallback: UIFont
        switch documentStyle {
        case .cleanStudio:
            fallback = UIFont.systemFont(ofSize: size * 0.94, weight: .semibold)
        case .gigSheet, .plainWhite:
            fallback = UIFont.systemFont(ofSize: size * 0.94, weight: .semibold)
        case .rehearsalDraft:
            fallback = UIFont.systemFont(ofSize: size * 0.9, weight: .bold)
        }
        return typography.headerUIFont(size: fallback.pointSize, weight: .semibold, fallback: fallback)
    }

    func metadataFont(size: CGFloat) -> UIFont {
        if layoutStyle == .simpleChordSheet {
            return typography.headerUIFont(
                size: size,
                weight: .regular,
                fallback: UIFont.systemFont(ofSize: size, weight: .regular)
            )
        }

        let fallback: UIFont
        switch documentStyle {
        case .cleanStudio, .gigSheet, .plainWhite:
            fallback = UIFont.systemFont(ofSize: size, weight: .semibold)
        case .rehearsalDraft:
            fallback = UIFont.systemFont(ofSize: size, weight: .semibold)
        }
        return typography.headerUIFont(size: size, weight: .semibold, fallback: fallback)
    }

    func textFont(size: CGFloat) -> UIFont {
        typography.textUIFont(
            size: size,
            weight: .semibold,
            fallback: markerFont(size: size, weight: .semibold)
        )
    }

    func chordFont(size: CGFloat) -> UIFont {
        if layoutStyle == .simpleChordSheet {
            return typography.chordTextUIFont(size: size, fallback: simpleChordFont(size: size))
        }

        return typography.chordTextUIFont(size: size, fallback: markerFont(size: size, weight: .regular))
    }

    func chordSymbolFont(size: CGFloat) -> UIFont {
        typography.chordSymbolUIFont(size: size, fallback: notationGlyphFont(size: size))
    }

    func chordTokens(for symbol: ChordSymbol) -> [ChordTypographyToken] {
        typography.chordTokens(for: symbol)
    }

    func simpleChordFont(size: CGFloat) -> UIFont {
        UIFont(name: "AvenirNextCondensed-Regular", size: size)
            ?? UIFont.systemFont(ofSize: size, weight: .regular)
    }

    func chordFontSize(fitting frame: CGRect, text: String) -> CGFloat {
        guard layoutStyle == .simpleChordSheet else {
            return ChartTypographyResolver.structuredChordPrimaryFontSize
        }

        var size = min(56, max(24, frame.height * 0.92))
        while size > 16 {
            let font = chordFont(size: size)
            let renderedWidth = (text as NSString).size(withAttributes: [.font: font]).width
            if renderedWidth <= frame.width {
                break
            }
            size -= 1
        }
        return size
    }

    func simpleChordPrimaryFontSize(fitting frame: CGRect, text: String) -> CGFloat {
        ChartTypographyResolver.simpleChordPrimaryFontSize
    }

    func simpleChordSuffixFontSize(primarySize: CGFloat) -> CGFloat {
        ChartTypographyResolver.simpleChordSuffixFontSize(primarySize: primarySize)
    }

    func simpleChordSlashBassFontSize(primarySize: CGFloat) -> CGFloat {
        ChartTypographyResolver.simpleChordSlashBassFontSize(primarySize: primarySize)
    }

    func structuredChordSuffixFontSize(primarySize: CGFloat) -> CGFloat {
        ChartTypographyResolver.structuredChordSuffixFontSize(primarySize: primarySize)
    }

    func structuredChordSlashBassFontSize(primarySize: CGFloat) -> CGFloat {
        ChartTypographyResolver.structuredChordSlashBassFontSize(primarySize: primarySize)
    }

    func sectionBadgeFont(size: CGFloat) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: .bold)
    }

    func timeSignatureFont(size: CGFloat) -> UIFont {
        notationFont.textUIFont(size: size, fallback: markerFont(size: size, weight: .regular))
    }

    func notationGlyphFont(size: CGFloat, requiring glyph: String? = nil) -> UIFont {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let selectedFont = UIFont(name: notationFont.postScriptName, size: size)
        if let selectedFont,
           glyph.map(selectedFont.supportsNotationGlyph) ?? true {
            return selectedFont
        }

        let bravuraFont = UIFont(name: NotationFontPreset.bravura.postScriptName, size: size)
        if let bravuraFont,
           glyph.map(bravuraFont.supportsNotationGlyph) ?? true {
            return bravuraFont
        }

        return selectedFont ?? bravuraFont ?? UIFont.systemFont(ofSize: size)
    }

    func glyphMetrics(for symbol: NotationGlyphCatalog.Symbol) -> SmuflGlyphMetrics? {
        SmuflFontMetadataStore.metrics(for: symbol, in: notationFont)
    }

    func notationGlyphPointSize(
        for symbol: NotationGlyphCatalog.Symbol,
        staffSpace: CGFloat,
        metrics: SmuflGlyphMetrics?
    ) -> CGFloat {
        if metrics?.boundingBox != nil {
            return max(1, staffSpace * 4 * glyphScale)
        }

        return NotationGlyphCatalog.pointSize(for: symbol, staffSpace: staffSpace) * glyphScale
    }

    private func markerFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        if let markerFelt = UIFont(name: "MarkerFelt-Wide", size: size) {
            return markerFelt
        }

        return UIFont.systemFont(ofSize: size, weight: weight)
    }

    private func scaledStaffSpaceValue(_ value: Double, staffSpace: CGFloat, minimum: CGFloat) -> CGFloat {
        max(minimum, CGFloat(value) * staffSpace * strokeScale)
    }
}

private struct NotationNoteheadGlyph {
    let symbol: NotationGlyphCatalog.Symbol

    static func pitched(_ headStyle: LeadSheetNoteLayout.HeadStyle) -> NotationNoteheadGlyph {
        switch headStyle {
        case .whole:
            return NotationNoteheadGlyph(symbol: .noteheadWhole)
        case .half:
            return NotationNoteheadGlyph(symbol: .noteheadHalf)
        case .filled:
            return NotationNoteheadGlyph(symbol: .noteheadBlack)
        }
    }

    static func slash(_ headStyle: LeadSheetNoteLayout.HeadStyle) -> NotationNoteheadGlyph {
        switch headStyle {
        case .whole:
            return NotationNoteheadGlyph(symbol: .slashWholeNotehead)
        case .half:
            return NotationNoteheadGlyph(symbol: .slashHalfNotehead)
        case .filled:
            return NotationNoteheadGlyph(symbol: .slashNotehead)
        }
    }
}

enum BarlineStrokeWidth {
    case thin
    case thick
}

private enum NotationRestGlyph {
    case wholeRest
    case halfRest
    case quarterRest
    case sixteenthRest
    case eighthRest

    var symbol: NotationGlyphCatalog.Symbol {
        switch self {
        case .wholeRest:
            return .wholeRest
        case .halfRest:
            return .halfRest
        case .quarterRest:
            return .quarterRest
        case .sixteenthRest:
            return .sixteenthRest
        case .eighthRest:
            return .eighthRest
        }
    }

    func center(from layoutFrame: CGRect) -> CGPoint {
        switch self {
        case .wholeRest, .halfRest:
            return layoutFrame.center
        case .quarterRest:
            return CGPoint(x: layoutFrame.midX, y: layoutFrame.midY - 1)
        case .sixteenthRest, .eighthRest:
            return CGPoint(x: layoutFrame.midX, y: layoutFrame.midY - 1)
        }
    }
}

private extension LeadSheetSystemLayout {
    var staffSpace: CGFloat {
        guard staffLineYPositions.count >= 2 else {
            return 10.5
        }

        return staffLineYPositions[1] - staffLineYPositions[0]
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}

private extension UIFont {
    func supportsNotationGlyph(_ glyph: String) -> Bool {
        let utf16Characters = Array(glyph.utf16)
        guard !utf16Characters.isEmpty else {
            return false
        }

        var characters = utf16Characters
        var glyphs = Array(repeating: CGGlyph(), count: characters.count)
        let font = self as CTFont
        let hasGlyphs = CTFontGetGlyphsForCharacters(font, &characters, &glyphs, characters.count)
        return hasGlyphs && glyphs.allSatisfy { $0 != 0 }
    }
}

private enum ChordRenderSizeCache {
    private static let sizes: NSCache<NSString, NSValue> = {
        let cache = NSCache<NSString, NSValue>()
        cache.countLimit = 1_024
        return cache
    }()

    private static let inkBounds: NSCache<NSString, NSValue> = {
        let cache = NSCache<NSString, NSValue>()
        cache.countLimit = 1_024
        return cache
    }()

    static func paintedBounds(for text: String, font: UIFont) -> CGRect {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)" as NSString
        if let cached = inkBounds.object(forKey: key) { return cached.cgRectValue }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        guard !ink.isNull, !ink.isEmpty else { return .null }
        let glyphTop = font.ascender - ink.maxY
        let minimumY = min(0, glyphTop)
        let maximumY = max(font.lineHeight, glyphTop + ink.height)
        // Horizontal bounds include the selected font's real overhang. The
        // vertical union is deliberately conservative about UIKit line origin.
        let bounds = CGRect(x: ink.minX, y: minimumY, width: ink.width, height: maximumY - minimumY)
        inkBounds.setObject(NSValue(cgRect: bounds), forKey: key)
        return bounds
    }

    static func size(for text: String, font: UIFont) -> CGSize {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)" as NSString
        if let cached = sizes.object(forKey: key) { return cached.cgSizeValue }
        let size = (text as NSString).size(withAttributes: [.font: font])
        sizes.setObject(NSValue(cgSize: size), forKey: key)
        return size
    }
}

private struct PositionedChordRenderRun {
    var run: ChordRenderRun
    var frame: CGRect
}

private struct ChordRenderRun {
    var text: String
    var role: ChordTypographyTokenRole
    var font: UIFont
    var size: CGSize
    var drawsVectorSymbol: Bool
}

private struct SimpleChordTextParts {
    var root: String
    var suffix: String

    init(text: String) {
        guard let firstCharacter = text.first,
              "ABCDEFG".contains(firstCharacter) else {
            root = text
            suffix = ""
            return
        }

        var rootEnd = text.index(after: text.startIndex)
        if rootEnd < text.endIndex,
           ["b", "♭", "#", "♯"].contains(text[rootEnd]) {
            rootEnd = text.index(after: rootEnd)
        }

        root = String(text[..<rootEnd])
        suffix = String(text[rootEnd...])
    }
}
#endif
