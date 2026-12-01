import Foundation

struct SectionLabel: Identifiable, Codable, Hashable {
    var id: UUID
    var text: String
    var type: SectionLabelType
    var anchorMeasureID: UUID
    var anchorSystemID: UUID
    var rawInput: String?
}

enum SectionLabelType: String, Codable, CaseIterable, Hashable {
    case sectionName
    case rehearsalMark
}

struct CueTextHorizontalPlacement: Codable, Hashable {
    enum Region: String, Codable, Hashable {
        case measure
        case leadingMargin
        case trailingMargin

        var marginLabel: String? {
            switch self {
            case .measure: return nil
            case .leadingMargin: return "Left row margin"
            case .trailingMargin: return "Right row margin"
            }
        }
    }

    let region: Region
    let fraction: Double
    /// Preserve the line wrapping of a cue moved across measures of different widths.
    let wrapWidth: Double?

    init(region: Region, fraction: Double, wrapWidth: Double? = nil) {
        self.region = region
        self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        self.wrapWidth = wrapWidth.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey { case region, fraction, wrapWidth }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(region: try values.decode(Region.self, forKey: .region),
                  fraction: try values.decode(Double.self, forKey: .fraction),
                  wrapWidth: try values.decodeIfPresent(Double.self, forKey: .wrapWidth))
    }
}

enum CueTextAlignment: String, Codable, CaseIterable, Hashable {
    case left, center, right
}

/// Whole-cue formatting. Older chart readers ignore this optional object and
/// continue to read the existing text, scale, emphasis and attachment fields.
struct CueTextFormatting: Codable, Hashable {
    var isBold: Bool
    var isItalic: Bool
    var alignment: CueTextAlignment?

    init(isBold: Bool = false, isItalic: Bool = false, alignment: CueTextAlignment? = nil) {
        self.isBold = isBold
        self.isItalic = isItalic
        self.alignment = alignment
    }

    private enum CodingKeys: String, CodingKey { case isBold, isItalic, alignment }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isBold = try values.decodeIfPresent(Bool.self, forKey: .isBold) ?? false
        isItalic = try values.decodeIfPresent(Bool.self, forKey: .isItalic) ?? false
        alignment = try values.decodeIfPresent(CueTextAlignment.self, forKey: .alignment)
    }
}

struct CueText: Identifiable, Codable, Hashable {
    var id: UUID
    var text: String
    var anchorMeasureID: UUID
    var position: CuePosition
    var emphasis: CueEmphasis
    var scale: Double
    var beatFraction: Double?
    var verticalOffset: Double
    var rawInput: String?
    var horizontalPlacement: CueTextHorizontalPlacement?
    /// Explicit displacement from the automatic lane, with verticalOffset
    /// retained as the constrained fallback for earlier chart readers.
    var manualVerticalOffset: Double?
    var formatting: CueTextFormatting?

    var resolvedAlignment: CueTextAlignment {
        formatting?.alignment ?? (position == .trailingEdge ? .right : .left)
    }

    init(
        id: UUID,
        text: String,
        anchorMeasureID: UUID,
        position: CuePosition,
        emphasis: CueEmphasis,
        scale: Double = Self.defaultScale,
        beatFraction: Double? = nil,
        verticalOffset: Double = 0,
        rawInput: String? = nil,
        horizontalPlacement: CueTextHorizontalPlacement? = nil,
        manualVerticalOffset: Double? = nil,
        formatting: CueTextFormatting? = nil
    ) {
        self.id = id
        self.text = text
        self.anchorMeasureID = anchorMeasureID
        self.position = position
        self.emphasis = emphasis
        self.scale = Self.clampedScale(scale)
        self.beatFraction = Self.clampedBeatFraction(beatFraction)
        self.manualVerticalOffset = Self.finiteManualVerticalOffset(manualVerticalOffset)
        self.verticalOffset = Self.clampedVerticalOffset(self.manualVerticalOffset ?? verticalOffset)
        self.rawInput = rawInput
        self.horizontalPlacement = horizontalPlacement
        self.formatting = formatting
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case anchorMeasureID
        case position
        case emphasis
        case scale
        case beatFraction
        case verticalOffset
        case rawInput
        case horizontalPlacement
        case manualVerticalOffset
        case formatting
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        anchorMeasureID = try container.decode(UUID.self, forKey: .anchorMeasureID)
        position = try container.decode(CuePosition.self, forKey: .position)
        emphasis = try container.decode(CueEmphasis.self, forKey: .emphasis)
        scale = Self.clampedScale(try container.decodeIfPresent(Double.self, forKey: .scale) ?? Self.defaultScale)
        beatFraction = Self.clampedBeatFraction(try container.decodeIfPresent(Double.self, forKey: .beatFraction))
        verticalOffset = Self.clampedVerticalOffset(
            try container.decodeIfPresent(Double.self, forKey: .verticalOffset) ?? 0
        )
        rawInput = try container.decodeIfPresent(String.self, forKey: .rawInput)
        horizontalPlacement = try container.decodeIfPresent(CueTextHorizontalPlacement.self, forKey: .horizontalPlacement)
        manualVerticalOffset = Self.finiteManualVerticalOffset(
            try container.decodeIfPresent(Double.self, forKey: .manualVerticalOffset)
        )
        formatting = try container.decodeIfPresent(CueTextFormatting.self, forKey: .formatting)
    }

    static let defaultScale: Double = 1
    static let minimumScale: Double = 0.75
    static let maximumScale: Double = 1.8
    static let scaleStep: Double = 0.125
    static let minimumVerticalOffset: Double = -72
    static let maximumVerticalOffset: Double = 72

    static func clampedScale(_ scale: Double) -> Double {
        guard scale.isFinite else {
            return defaultScale
        }

        return min(max(scale, minimumScale), maximumScale)
    }

    static func clampedBeatFraction(_ fraction: Double?) -> Double? {
        guard let fraction,
              fraction.isFinite else {
            return nil
        }

        return min(max(fraction, 0), 0.9999)
    }

    static func clampedVerticalOffset(_ offset: Double) -> Double {
        guard offset.isFinite else {
            return 0
        }

        return min(max(offset, minimumVerticalOffset), maximumVerticalOffset)
    }

    static func finiteManualVerticalOffset(_ offset: Double?) -> Double? {
        guard let offset, offset.isFinite else { return nil }
        return offset
    }
}

enum CuePosition: String, Codable, CaseIterable, Hashable {
    case above
    case below
    case leadingEdge
    case trailingEdge
}

enum CueEmphasis: String, Codable, CaseIterable, Hashable {
    case subtle
    case normal
    case strong
}

enum EndingEndStyle: String, Codable, CaseIterable, Hashable, Identifiable {
    case open
    case closed

    var id: String { rawValue }

    var displayText: String {
        switch self {
        case .open: return "Open"
        case .closed: return "Closed"
        }
    }
}

struct RoadmapObject: Identifiable, Codable, Hashable {
    var id: UUID
    var type: RoadmapType
    var startMeasureID: UUID
    var endMeasureID: UUID?
    var anchorSystemID: UUID?
    var placement: RoadmapPlacement
    var displayText: String?
    var count: Int?
    var linkedTargetID: UUID?
    var rawInput: String?
    var horizontalOffsetWithinMeasure: Double? = nil
    var scale: Double? = nil
    var endingEndStyle: EndingEndStyle? = nil
    /// Original repeat-sign ink retained for correction/replay after rendering.
    /// Older charts omit this field and preserve their existing representation.
    var sourceInkData: Data? = nil
    /// Vertical displacement in layout points. An omitted value uses automatic placement.
    var verticalOffset: Double? = nil

    var resolvedEndingEndStyle: EndingEndStyle {
        endingEndStyle ?? .closed
    }

    var resolvedEndingDisplayText: String {
        Self.normalizedEndingDisplayText(displayText)
            ?? type.compactEndingDisplayText
            ?? type.defaultDisplayText
    }

    static func normalizedEndingDisplayText(_ text: String?) -> String? {
        guard let text else { return nil }
        let normalized = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return normalized.isEmpty ? nil : normalized
    }

    var resolvedDisplayText: String {
        displayText ?? type.defaultDisplayText
    }

    var resolvedHorizontalOffsetWithinMeasure: Double {
        Self.clampedHorizontalOffset(horizontalOffsetWithinMeasure ?? 0)
    }

    var resolvedVerticalOffset: Double {
        CueText.clampedVerticalOffset(verticalOffset ?? 0)
    }

    var resolvedScale: Double {
        Self.clampedScale(scale ?? Self.defaultScale)
    }

    static func clampedHorizontalOffset(_ offset: Double) -> Double {
        guard offset.isFinite else {
            return 0
        }

        return min(max(offset, 0), 1)
    }

    static let defaultScale: Double = 1
    static let minimumScale: Double = 0.75
    static let maximumScale: Double = 1.8
    static let scaleStep: Double = 0.125

    static func clampedScale(_ scale: Double) -> Double {
        guard scale.isFinite else {
            return defaultScale
        }

        return min(max(scale, minimumScale), maximumScale)
    }
}

enum RoadmapType: String, Codable, CaseIterable, Hashable {
    case repeatSpan
    case ending1
    case ending2
    case codaMarker
    case toCoda
    case segno
    case ds
    case dsAlCoda
    case dc
    case dcAlFine
    case fine
    case noChord
    case vampCount

    var defaultDisplayText: String {
        switch self {
        case .repeatSpan:
            return "Repeat"
        case .ending1:
            return "1st Ending"
        case .ending2:
            return "2nd Ending"
        case .codaMarker:
            return NotationGlyphCatalog.coda
        case .toCoda:
            return "To \(NotationGlyphCatalog.coda)"
        case .segno:
            return NotationGlyphCatalog.segno
        case .ds:
            return "D.S."
        case .dsAlCoda:
            return "D.S. al \(NotationGlyphCatalog.coda)"
        case .dc:
            return "D.C."
        case .dcAlFine:
            return "D.C. al Fine"
        case .fine:
            return "Fine"
        case .noChord:
            return "N.C."
        case .vampCount:
            return "Vamp"
        }
    }

    var editorMenuDisplayText: String {
        switch self {
        case .codaMarker:
            return "Coda"
        case .toCoda:
            return "To Coda"
        case .segno:
            return "Segno"
        case .dsAlCoda:
            return "D.S. al Coda"
        case .repeatSpan, .ending1, .ending2, .ds, .dc, .dcAlFine, .fine, .noChord, .vampCount:
            return defaultDisplayText
        }
    }

    var editorMenuSystemImageName: String {
        switch self {
        case .codaMarker, .toCoda:
            return "scope"
        case .segno:
            return "signature"
        case .ds, .dsAlCoda, .dc, .dcAlFine:
            return "textformat"
        case .fine:
            return "flag.checkered"
        case .noChord:
            return "nosign"
        case .repeatSpan, .ending1, .ending2, .vampCount:
            return "signpost.right"
        }
    }

    var isEnding: Bool {
        switch self {
        case .ending1, .ending2:
            return true
        default:
            return false
        }
    }

    var isPointMarker: Bool {
        switch self {
        case .codaMarker, .toCoda, .segno, .ds, .dsAlCoda, .dc, .dcAlFine, .fine, .noChord:
            return true
        default:
            return false
        }
    }

    var isStandaloneNotationMarker: Bool {
        switch self {
        case .codaMarker, .segno:
            return true
        default:
            return false
        }
    }

    var containsNotationMarkerGlyph: Bool {
        switch self {
        case .codaMarker, .toCoda, .segno, .dsAlCoda:
            return true
        default:
            return false
        }
    }

    var linkTargetTypes: [RoadmapType] {
        switch self {
        case .toCoda:
            return [.codaMarker]
        case .ds, .dsAlCoda:
            return [.segno]
        case .dcAlFine:
            return [.fine]
        default:
            return []
        }
    }

    var linkTargetSearchDirection: RoadmapLinkTargetSearchDirection {
        switch self {
        case .toCoda:
            return .after
        case .ds, .dsAlCoda, .dcAlFine:
            return .before
        default:
            return .nearest
        }
    }

    var usesStructuredLayout: Bool {
        self == .repeatSpan || isEnding || isPointMarker
    }

    static let navigationPointMarkerTypes: [RoadmapType] = [
        .codaMarker,
        .toCoda,
        .segno,
        .ds,
        .dsAlCoda,
        .dc,
        .dcAlFine,
        .fine,
        .noChord
    ]

    var compactEndingDisplayText: String? {
        switch self {
        case .ending1:
            return "1."
        case .ending2:
            return "2."
        default:
            return nil
        }
    }
}

enum RoadmapLinkTargetSearchDirection: Hashable {
    case before
    case after
    case nearest
}

enum RoadmapPlacement: String, Codable, CaseIterable, Hashable {
    case floatingTop
    case snappedTop
    case snappedBottom
    case inline
}
