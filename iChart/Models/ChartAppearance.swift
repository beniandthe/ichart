import CoreGraphics
import Foundation

struct SmuflEngravingDefaults: Codable, Hashable {
    var staffLineThickness: Double
    var stemThickness: Double
    var beamThickness: Double
    var thinBarlineThickness: Double
    var thickBarlineThickness: Double
    var barlineSeparation: Double
    var tieEndpointThickness: Double
    var tieMidpointThickness: Double
}

enum NotationFontPreset: String, Codable, CaseIterable, Hashable, Identifiable {
    case bravura
    case petaluma
    case leland
    case museJazz
    case finaleMaestro
    case finaleJazz
    case finaleBroadway
    case finaleEngraver
    case finaleAsh
    case finaleLegacy

    static let selectableCases: [NotationFontPreset] = [
        .petaluma,
        .leland,
        .museJazz,
        .finaleMaestro,
        .finaleJazz,
        .finaleBroadway,
        .finaleEngraver,
        .finaleLegacy
    ]

    var id: String { rawValue }

    var requiresPremiumFonts: Bool {
        switch releaseSafePreset {
        case .petaluma, .museJazz, .finaleJazz: return true
        default: return false
        }
    }

    var releaseSafePreset: NotationFontPreset {
        switch self {
        case .bravura:
            return .leland
        case .finaleAsh:
            return .finaleJazz
        default:
            return self
        }
    }

    var displayText: String {
        switch self {
        case .bravura:
            return "Bravura"
        case .petaluma:
            return "Petaluma"
        case .leland:
            return "Leland"
        case .museJazz:
            return "MuseJazz"
        case .finaleMaestro:
            return "Finale Maestro"
        case .finaleJazz:
            return "Finale Jazz"
        case .finaleBroadway:
            return "Finale Broadway"
        case .finaleEngraver:
            return "Finale Engraver"
        case .finaleAsh:
            return "Finale Ash"
        case .finaleLegacy:
            return "Finale Legacy"
        }
    }

    var detailText: String {
        switch self {
        case .bravura:
            return "Clean engraved notation, close to Dorico defaults."
        case .petaluma:
            return "Handwritten jazz engraving with an organic real-book feel."
        case .leland:
            return "MuseScore-style engraving with broad, readable glyphs."
        case .museJazz:
            return "Open handwritten MuseScore jazz notation family."
        case .finaleMaestro:
            return "Classic Finale notation for polished studio charts."
        case .finaleJazz:
            return "Finale's handwritten jazz notation family."
        case .finaleBroadway:
            return "Bold theater-copyist notation character."
        case .finaleEngraver:
            return "Formal engraved Finale notation."
        case .finaleAsh:
            return "Looser handwritten Finale notation."
        case .finaleLegacy:
            return "Older Finale compatibility look."
        }
    }

    var notationPreviewSampleText: String {
        let four = NotationGlyphCatalog.timeSignatureDigit(4) ?? "4"
        let timeSignature = "\(four)\(four)"
        let flatNote = "\(NotationGlyphCatalog.accidentalFlat)\(NotationGlyphCatalog.noteheadBlack)"
        return [
            NotationGlyphCatalog.trebleClef,
            timeSignature,
            NotationGlyphCatalog.noteQuarterUp,
            NotationGlyphCatalog.eighthRest,
            flatNote,
            NotationGlyphCatalog.coda,
            NotationGlyphCatalog.segno
        ].joined(separator: "  ")
    }

    var postScriptName: String {
        switch self {
        case .bravura:
            return "Bravura"
        case .petaluma:
            return "Petaluma"
        case .leland:
            return "Leland"
        case .museJazz:
            return "MuseJazz"
        case .finaleMaestro:
            return "FinaleMaestro"
        case .finaleJazz:
            return "FinaleJazz"
        case .finaleBroadway:
            return "FinaleBroadway"
        case .finaleEngraver:
            return "FinaleEngraver"
        case .finaleAsh:
            return "FinaleAsh"
        case .finaleLegacy:
            return "FinaleLegacy"
        }
    }

    var textPostScriptName: String? {
        switch self {
        case .bravura:
            return "BravuraText"
        case .petaluma:
            return "PetalumaText"
        case .leland:
            return "LelandText"
        case .museJazz:
            return "MuseJazzText"
        case .finaleMaestro:
            return "FinaleMaestroText"
        case .finaleJazz:
            return "FinaleJazzText"
        case .finaleBroadway:
            return "FinaleBroadwayText"
        case .finaleAsh:
            return "FinaleAshText"
        case .finaleEngraver, .finaleLegacy:
            return nil
        }
    }

    var chordTextPostScriptName: String? {
        switch self {
        case .museJazz:
            return "MuseJazzText"
        case .finaleJazz:
            return "FinaleJazzTextLowercase"
        default:
            return textPostScriptName
        }
    }

    var smuflMetadataDirectoryName: String {
        switch self {
        case .bravura:
            return "Bravura"
        case .petaluma:
            return "Petaluma"
        case .leland:
            return "Leland"
        case .museJazz:
            return "MuseJazz"
        case .finaleMaestro:
            return "Finale Maestro"
        case .finaleJazz:
            return "Finale Jazz"
        case .finaleBroadway:
            return "Finale Broadway"
        case .finaleEngraver:
            return "Finale Engraver"
        case .finaleAsh:
            return "Finale Ash"
        case .finaleLegacy:
            return "Finale Legacy"
        }
    }

    var smuflMetadataFileName: String {
        "\(smuflMetadataDirectoryName).json"
    }

    var smuflEngravingDefaults: SmuflEngravingDefaults {
        SmuflFontMetadataStore.metadata(for: self)?.engravingDefaults ?? fallbackSmuflEngravingDefaults
    }

    private var fallbackSmuflEngravingDefaults: SmuflEngravingDefaults {
        switch self {
        case .bravura, .petaluma:
            return SmuflEngravingDefaults(
                staffLineThickness: 0.13,
                stemThickness: 0.12,
                beamThickness: 0.5,
                thinBarlineThickness: 0.16,
                thickBarlineThickness: 0.5,
                barlineSeparation: 0.4,
                tieEndpointThickness: 0.1,
                tieMidpointThickness: 0.22
            )
        case .leland, .museJazz:
            return SmuflEngravingDefaults(
                staffLineThickness: 0.11,
                stemThickness: 0.1,
                beamThickness: 0.5,
                thinBarlineThickness: 0.18,
                thickBarlineThickness: 0.55,
                barlineSeparation: 0.37,
                tieEndpointThickness: 0.05,
                tieMidpointThickness: 0.21
            )
        case .finaleMaestro:
            return SmuflEngravingDefaults(
                staffLineThickness: 0.091,
                stemThickness: 0.091,
                beamThickness: 0.5,
                thinBarlineThickness: 0.1,
                thickBarlineThickness: 0.5,
                barlineSeparation: 0.5,
                tieEndpointThickness: 0.05,
                tieMidpointThickness: 0.25
            )
        case .finaleJazz, .finaleBroadway, .finaleAsh:
            return SmuflEngravingDefaults(
                staffLineThickness: 0.15,
                stemThickness: 0.15,
                beamThickness: 0.5,
                thinBarlineThickness: 0.15,
                thickBarlineThickness: 0.5,
                barlineSeparation: 0.5,
                tieEndpointThickness: 0.07,
                tieMidpointThickness: 0.33
            )
        case .finaleEngraver, .finaleLegacy:
            return SmuflEngravingDefaults(
                staffLineThickness: 0.07,
                stemThickness: 0.07,
                beamThickness: 0.5,
                thinBarlineThickness: 0.07,
                thickBarlineThickness: 0.5,
                barlineSeparation: 0.5,
                tieEndpointThickness: 0.04,
                tieMidpointThickness: 0.25
            )
        }
    }
}

enum ChartFontFamilyPreset: String, Codable, CaseIterable, Hashable, Identifiable {
    case bravura
    case petaluma
    case leland
    case museJazz
    case finaleMaestro
    case finaleJazz
    case finaleBroadway
    case finaleAsh

    static let selectableCases: [ChartFontFamilyPreset] = [
        .petaluma,
        .leland,
        .museJazz,
        .finaleMaestro,
        .finaleJazz,
        .finaleBroadway
    ]

    var id: String { rawValue }

    var requiresPremiumFonts: Bool {
        releaseSafeTextFamily.notationFont.requiresPremiumFonts
    }

    var releaseSafeTextFamily: ChartFontFamilyPreset {
        switch self {
        case .bravura:
            return .leland
        case .finaleAsh:
            return .finaleJazz
        default:
            return self
        }
    }

    var displayText: String {
        switch self {
        case .bravura:
            return "Bravura"
        case .petaluma:
            return "Petaluma"
        case .leland:
            return "Leland"
        case .museJazz:
            return "MuseJazz"
        case .finaleMaestro:
            return "Finale Maestro"
        case .finaleJazz:
            return "Finale Jazz"
        case .finaleBroadway:
            return "Finale Broadway"
        case .finaleAsh:
            return "Finale Ash"
        }
    }

    var detailText: String {
        switch self {
        case .bravura:
            return "Clean engraved text with broad music-symbol support."
        case .petaluma:
            return "Handwritten real-book family with matching text and symbols."
        case .leland:
            return "Broad MuseScore-style notation with readable text support."
        case .museJazz:
            return "Open handwritten jazz family from MuseScore."
        case .finaleMaestro:
            return "Classic Finale studio-copyist look."
        case .finaleJazz:
            return "Finale handwritten jazz family with lowercase-safe chords."
        case .finaleBroadway:
            return "Bold theater-copyist family."
        case .finaleAsh:
            return "Loose handwritten Finale family."
        }
    }

    var notationFont: NotationFontPreset {
        switch self {
        case .bravura:
            return .leland
        case .petaluma:
            return .petaluma
        case .leland:
            return .leland
        case .museJazz:
            return .museJazz
        case .finaleMaestro:
            return .finaleMaestro
        case .finaleJazz:
            return .finaleJazz
        case .finaleBroadway:
            return .finaleBroadway
        case .finaleAsh:
            return .finaleJazz
        }
    }

    init(notationFont: NotationFontPreset) {
        switch notationFont {
        case .bravura:
            self = .leland
        case .petaluma:
            self = .petaluma
        case .leland:
            self = .leland
        case .museJazz:
            self = .museJazz
        case .finaleMaestro:
            self = .finaleMaestro
        case .finaleJazz:
            self = .finaleJazz
        case .finaleBroadway:
            self = .finaleBroadway
        case .finaleAsh:
            self = .finaleJazz
        case .finaleEngraver, .finaleLegacy:
            self = .leland
        }
    }

    var textPostScriptName: String? {
        notationFont.textPostScriptName
    }

    var chordTextPostScriptName: String? {
        notationFont.chordTextPostScriptName
    }

    var symbolPostScriptName: String {
        notationFont.postScriptName
    }
}

struct ChartTypographySettings: Codable, Hashable {
    var matchedSet: ChartFontFamilyPreset
    var chordOverride: ChartFontFamilyPreset?
    var headerOverride: ChartFontFamilyPreset?
    var textOverride: ChartFontFamilyPreset?

    init(
        matchedSet: ChartFontFamilyPreset,
        chordOverride: ChartFontFamilyPreset? = nil,
        headerOverride: ChartFontFamilyPreset? = nil,
        textOverride: ChartFontFamilyPreset? = nil
    ) {
        self.matchedSet = matchedSet.releaseSafeTextFamily
        self.chordOverride = chordOverride?.releaseSafeTextFamily
        self.headerOverride = headerOverride?.releaseSafeTextFamily
        self.textOverride = textOverride?.releaseSafeTextFamily
    }

    private enum CodingKeys: String, CodingKey {
        case matchedSet
        case chordOverride
        case headerOverride
        case textOverride
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            matchedSet: try container.decodeIfPresent(ChartFontFamilyPreset.self, forKey: .matchedSet) ?? .petaluma,
            chordOverride: try container.decodeIfPresent(ChartFontFamilyPreset.self, forKey: .chordOverride),
            headerOverride: try container.decodeIfPresent(ChartFontFamilyPreset.self, forKey: .headerOverride),
            textOverride: try container.decodeIfPresent(ChartFontFamilyPreset.self, forKey: .textOverride)
        )
    }

    static func `default`(for notationFont: NotationFontPreset = .finaleBroadway) -> ChartTypographySettings {
        ChartTypographySettings(matchedSet: ChartFontFamilyPreset(notationFont: notationFont))
    }

    var resolvedChordFont: ChartFontFamilyPreset {
        chordOverride ?? matchedSet
    }

    var resolvedHeaderFont: ChartFontFamilyPreset {
        headerOverride ?? matchedSet
    }

    var resolvedTextFont: ChartFontFamilyPreset {
        textOverride ?? matchedSet
    }
}

/// Font access applies only to an explicit edit. Saved fonts remain available
/// to the resolver, page layout, and PDF renderer after access changes.
enum ChartFontSelection: Hashable {
    case matchedSet(ChartFontFamilyPreset)
    case chordOverride(ChartFontFamilyPreset?)
    case headerOverride(ChartFontFamilyPreset?)
    case textOverride(ChartFontFamilyPreset?)
    case notation(NotationFontPreset)

    func requiresPremiumFonts(in chart: Chart) -> Bool {
        switch self {
        case .matchedSet(let preset):
            return preset.requiresPremiumFonts
        case .chordOverride(let preset), .headerOverride(let preset), .textOverride(let preset):
            return (preset ?? chart.typography.matchedSet).requiresPremiumFonts
        case .notation(let preset):
            return preset.requiresPremiumFonts
        }
    }
}

enum ChartFontSelectionPolicy {
    static func canApply(_ selection: ChartFontSelection, to chart: Chart, canUsePremiumFonts: Bool) -> Bool {
        canUsePremiumFonts || !selection.requiresPremiumFonts(in: chart)
    }

    /// Returns false for an unavailable choice without changing any chart data.
    @discardableResult
    static func apply(_ selection: ChartFontSelection, to chart: inout Chart, canUsePremiumFonts: Bool) -> Bool {
        guard canApply(selection, to: chart, canUsePremiumFonts: canUsePremiumFonts) else {
            return false
        }
        switch selection {
        case .matchedSet(let preset): chart.setMatchedFontFamily(preset)
        case .chordOverride(let preset): chart.setChordFontOverride(preset)
        case .headerOverride(let preset): chart.setHeaderFontOverride(preset)
        case .textOverride(let preset): chart.setTextFontOverride(preset)
        case .notation(let preset): chart.setNotationFont(preset)
        }
        return true
    }
}

enum StaffSystemDensity: String, Codable, CaseIterable, Hashable, Identifiable {
    case standard
    case close
    case dense

    var id: String { rawValue }

    var displayText: String {
        switch self {
        case .standard: return "Standard"
        case .close: return "Closer"
        case .dense: return "Dense"
        }
    }

    var detailText: String {
        switch self {
        case .standard: return "Original system spacing for this engraving preset."
        case .close: return "Less space between systems, with the same staff and text size."
        case .dense: return "Fit more systems while keeping room for notation and cues."
        }
    }
}

/// A chart-local vertical override. Nil uses the compact display default;
/// archived preset density is retained for older readers and ink-source recovery.
enum ChartCustomSystemSpacing {
    static let scaleRange: ClosedRange<Double> = 0.55...1.5
    static let defaultScale = scaleRange.lowerBound

    static func clamp(_ scale: Double) -> Double {
        guard scale.isFinite else { return 1 }
        return min(max(scale, scaleRange.lowerBound), scaleRange.upperBound)
    }

    static func normalizedScale(_ scale: Double?) -> Double? {
        guard let scale, scale.isFinite else { return nil }
        return clamp(scale)
    }

    static func initialScale(for density: StaffSystemDensity) -> Double {
        switch density {
        case .standard: return 1
        case .close: return 0.85
        case .dense: return 0.65
        }
    }
}

enum NotationReadabilityPreset: String, Codable, CaseIterable, Hashable, Identifiable {
    case standard
    case performance

    var id: String { rawValue }

    var displayText: String {
        switch self {
        case .standard: return "Standard"
        case .performance: return "Performance"
        }
    }

    var detailText: String {
        switch self {
        case .standard:
            return "Original repeat signs, endings, and navigation symbols."
        case .performance:
            return "Stronger repeats, larger ending numbers, and clearer navigation cues."
        }
    }

    var navigationScale: CGFloat { self == .performance ? 1.18 : 1 }
    var strokeScale: CGFloat { self == .performance ? 1.55 : 1 }
    var endingHeight: CGFloat { self == .performance ? 26 : 20 }
}

enum EngravingPreset: String, Codable, CaseIterable, Hashable, Identifiable {
    case compact
    case balanced
    case wide
    case bold

    var id: String { rawValue }

    var displayText: String {
        switch self {
        case .compact:
            return "Compact"
        case .balanced:
            return "Balanced"
        case .wide:
            return "Wide"
        case .bold:
            return "Bold"
        }
    }

    var detailText: String {
        switch self {
        case .compact:
            return "Smaller notation and lighter lines in a tighter layout."
        case .balanced:
            return "Regular notation size and line weight, with moderate spacing."
        case .wide:
            return "A roomier layout for notation and handwriting."
        case .bold:
            return "Larger notation symbols and heavier lines."
        }
    }

    var glyphScale: Double {
        switch self {
        case .compact:
            return 0.94
        case .balanced, .wide:
            return 1
        case .bold:
            return 1.12
        }
    }

    var strokeScale: CGFloat {
        switch self {
        case .compact: return 0.92
        case .balanced, .wide: return 1
        case .bold: return 1.28
        }
    }
}

extension StylePreset: Identifiable {
    var id: String { rawValue }

    var displayText: String {
        sheetDisplayText(for: .simpleChordSheet)
    }

    var detailText: String {
        sheetDetailText(for: .simpleChordSheet)
    }

    /// Access applies to new choices only. Rendering and export always use the saved style.
    func requiresPro(for layoutStyle: ChartLayoutStyle) -> Bool {
        switch layoutStyle {
        case .simpleChordSheet, .leadSheet:
            return self != .cleanStudio && self != .plainWhite
        case .rhythmSectionSheet:
            // Older rhythm charts may store the original plain White variant.
            return self != .rehearsalDraft && self != .plainWhite
        }
    }

    static func basicDefault(for layoutStyle: ChartLayoutStyle) -> StylePreset {
        layoutStyle == .rhythmSectionSheet ? .rehearsalDraft : .cleanStudio
    }

    func canUseForSetup(of chart: Chart, premiumStyleAccess: Bool) -> Bool {
        premiumStyleAccess || !requiresPro(for: chart.layoutStyle)
            || (chart.hasCompletedInitialSetup && chart.stylePreset == self)
    }

    /// Both rhythm White variants share a single row. Leave the saved variant intact.
    func selectedSheetRow(for layoutStyle: ChartLayoutStyle) -> StylePreset {
        layoutStyle == .rhythmSectionSheet && self == .plainWhite ? .rehearsalDraft : self
    }

    static func sheetPresets(for layoutStyle: ChartLayoutStyle) -> [StylePreset] {
        switch layoutStyle {
        case .simpleChordSheet, .leadSheet:
            return [.cleanStudio, .gigSheet, .plainWhite, .rehearsalDraft]
        case .rhythmSectionSheet:
            return [.cleanStudio, .gigSheet, .rehearsalDraft]
        }
    }

    func sheetDisplayText(for layoutStyle: ChartLayoutStyle) -> String {
        switch layoutStyle {
        case .simpleChordSheet, .leadSheet:
            switch self {
            case .cleanStudio:
                return "Real Book"
            case .gigSheet:
                return "Staff Paper"
            case .plainWhite:
                return "White"
            case .rehearsalDraft:
                return "White Staff"
            }
        case .rhythmSectionSheet:
            switch self {
            case .cleanStudio:
                return "Paper"
            case .gigSheet:
                return "Warm Paper"
            case .plainWhite:
                return "White"
            case .rehearsalDraft:
                return "White"
            }
        }
    }

    func sheetDetailText(for layoutStyle: ChartLayoutStyle) -> String {
        switch layoutStyle {
        case .simpleChordSheet, .leadSheet:
            switch self {
            case .cleanStudio:
                return "Warm real-book paper for chord-first charts."
            case .gigSheet:
                return "Natural staff paper for chord charts that need lines."
            case .plainWhite:
                return "Plain white page with no background staff lines."
            case .rehearsalDraft:
                return "White staff paper for clean rehearsal copies."
            }
        case .rhythmSectionSheet:
            switch self {
            case .cleanStudio:
                return "Plain paper with standard rhythm staff weight."
            case .gigSheet:
                return "Warmer plain paper with stronger rhythm staff weight."
            case .plainWhite:
                return "Plain white paper with standard rhythm staff weight."
            case .rehearsalDraft:
                return "Plain white paper with lighter rhythm staff weight."
            }
        }
    }
}

enum LeadSheetBarlineMetrics {
    static func thinWidth(staffSpace: CGFloat, strokeScale: CGFloat) -> CGFloat {
        max(CGFloat(1.05), staffSpace * 0.075) * strokeScale
    }

    static func thickWidth(staffSpace: CGFloat, strokeScale: CGFloat) -> CGFloat {
        max(CGFloat(1.9), staffSpace * 0.17) * strokeScale
    }

    static func repeatLineWidth(
        staffSpace: CGFloat,
        strokeScale: CGFloat,
        layoutStyle: ChartLayoutStyle
    ) -> CGFloat {
        let structuralWidth = thinWidth(staffSpace: staffSpace, strokeScale: strokeScale)
        if layoutStyle == .simpleChordSheet {
            return max(structuralWidth * 1.65, 1.55 * strokeScale)
        }

        return structuralWidth
    }

    static func separation(staffSpace: CGFloat) -> CGFloat {
        max(CGFloat(2.4), staffSpace * 0.4)
    }

    static func repeatSeparation(staffSpace: CGFloat, layoutStyle: ChartLayoutStyle) -> CGFloat {
        if layoutStyle == .simpleChordSheet {
            return max(CGFloat(2.8), staffSpace * 0.23)
        }

        return max(separation(staffSpace: staffSpace) * 1.55, staffSpace * 0.46)
    }

    static func repeatDotRadius(staffSpace: CGFloat, layoutStyle: ChartLayoutStyle) -> CGFloat {
        if layoutStyle == .simpleChordSheet {
            return max(CGFloat(1.55), staffSpace * 0.135)
        }

        return max(CGFloat(1.45), staffSpace * 0.16)
    }

    static func repeatDotOffset(
        thinLineWidth: CGFloat,
        dotRadius: CGFloat,
        staffSpace: CGFloat,
        layoutStyle: ChartLayoutStyle
    ) -> CGFloat {
        let clearance = layoutStyle == .simpleChordSheet
            ? max(CGFloat(0.65), staffSpace * 0.035)
            : max(CGFloat(0.8), staffSpace * 0.05)
        return thinLineWidth / 2 + dotRadius + clearance
    }
}

/// Display ordinals follow logical chart order without rewriting saved
/// measure indexes. Unfinished empty paper targets are writing capacity.
enum ChartMeasureNumberDisplay {
    static let defaultValue = false
    static let legacyInterval = 1
    static let preferredNewInterval = 4
    static let maximumLabelOrdinal = 1_000
    static let intervalRange = 1...1_000

    /// Retain positive saved preferences exactly, including historical values
    /// beyond the current entry range. Resolution caps them without migration.
    static func normalizedInterval(_ value: Int?) -> Int? {
        guard let value, value > 0 else { return nil }
        return value
    }

    static func validatedInterval(_ value: Int?) -> Int? {
        guard let value, intervalRange.contains(value) else { return nil }
        return value
    }

    /// Labels mark interval multiples (4, 8, 12...), with no label on measure
    /// one. The display ceiling never truncates the chart or its ordinal map.
    static func isLabelEligible(ordinal: Int, interval: Int) -> Bool {
        guard ordinal > 1, ordinal <= maximumLabelOrdinal,
              validatedInterval(interval) != nil else { return false }
        return ordinal % interval == 0
    }

    static func numbers(in chart: Chart) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for measure in chart.measures {
            guard result[measure.id] == nil,
                  isNumberable(measure,
                    isPaperWritingPlaceholder: chart.usesPaperMeasureLayout && measure.authoringState == .open
                        && measure.paperLayout?.leadingBarline == nil)
            else { continue }
            result[measure.id] = result.count + 1
        }
        return result
    }

    private static func isNumberable(_ measure: Measure, isPaperWritingPlaceholder: Bool) -> Bool {
        guard isPaperWritingPlaceholder else { return true }
        return !measure.chordEvents.isEmpty || !measure.pitchedNoteEvents.isEmpty
            || measure.rhythmMap?.values.isEmpty == false
            || measure.handwrittenRhythmicNotationData?.isEmpty == false
            || !measure.cueTextIDs.isEmpty || !measure.roadmapObjectIDs.isEmpty
    }
}
