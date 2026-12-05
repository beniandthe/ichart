import CoreGraphics
import Foundation

enum MeasureAuthoringState: String, Codable, Hashable {
    case open
    case committed
}

/// A drawn subdivision keeps the original measure's width intent when the
/// layout chooses a default width for other, automatically sized measures.
/// Older readers can ignore this optional metadata and retain the physical
/// segment widths stored in manualLayoutWidth.
struct RhythmSectionSplitLayoutSource: Codable, Hashable {
    var groupID: UUID
    var manualLayoutWidth: Double?
    var authoringState: MeasureAuthoringState
}

struct LeadSheetStaffPosition: Codable, Hashable {
    static let topLineStep = 0
    static let bottomLineStep = 8

    var staffStep: Int

    init(staffStep: Int) {
        self.staffStep = Self.clampedStep(staffStep)
    }

    static func clampedStep(_ step: Int) -> Int {
        min(max(step, topLineStep), bottomLineStep)
    }
}

struct LeadSheetPitchedNoteEvent: Identifiable, Codable, Hashable {
    var id: UUID
    var rhythmSlotIndex: Int
    var staffPosition: LeadSheetStaffPosition
    var sourceInkData: Data?

    init(
        id: UUID = UUID(),
        rhythmSlotIndex: Int,
        staffPosition: LeadSheetStaffPosition,
        sourceInkData: Data? = nil
    ) {
        self.id = id
        self.rhythmSlotIndex = rhythmSlotIndex
        self.staffPosition = staffPosition
        self.sourceInkData = normalizedPersistentInkDrawingData(sourceInkData)
    }
}

struct LeadSheetPitchedNoteInput: Hashable {
    var rhythmValue: RhythmValue
    var staffPosition: LeadSheetStaffPosition
    var sourceInkData: Data?

    init(
        rhythmValue: RhythmValue,
        staffPosition: LeadSheetStaffPosition,
        sourceInkData: Data? = nil
    ) {
        self.rhythmValue = rhythmValue
        self.staffPosition = staffPosition
        self.sourceInkData = normalizedPersistentInkDrawingData(sourceInkData)
    }
}

struct LeadSheetPitchedNoteSlotInput: Hashable {
    var rhythmSlotIndex: Int
    var staffPosition: LeadSheetStaffPosition
    var sourceInkData: Data?

    init(
        rhythmSlotIndex: Int,
        staffPosition: LeadSheetStaffPosition,
        sourceInkData: Data? = nil
    ) {
        self.rhythmSlotIndex = rhythmSlotIndex
        self.staffPosition = staffPosition
        self.sourceInkData = normalizedPersistentInkDrawingData(sourceInkData)
    }
}

struct Measure: Identifiable, Codable, Hashable {
    static let minimumManualLayoutWidth: CGFloat = 96
    static let maximumManualLayoutWidth: CGFloat = 900
    static let minimumDrawnRhythmTailWidth: CGFloat = 32

    var id: UUID
    var index: Int
    var meterOverride: Meter?
    var beatGridPreset: BeatGridPreset
    var rhythmMap: MeasureRhythmMap? = nil
    var pitchedNoteEvents: [LeadSheetPitchedNoteEvent]
    var manualLayoutWidth: Double? = nil
    var rhythmFittedRowID: UUID? = nil
    var usesDrawnRhythmTailWidth = false
    var rhythmSectionSplitLayoutSource: RhythmSectionSplitLayoutSource? = nil
    var paperLayout: PaperMeasureLayout? = nil
    var handwrittenRhythmicNotationData: Data? = nil
    var handwrittenRhythmicNotationCoordinateSpace: PersistentInkCoordinateSpace? = nil
    // A deliberate row-opening style, independent of paper-layout geometry.
    // Nil retains the historical opening-barline policy for existing charts.
    var leadingBarlineOverride: BarlineType? = nil
    var barlineAfter: BarlineType
    var chordEvents: [ChordEvent]
    var cueTextIDs: [UUID]
    var roadmapObjectIDs: [UUID]
    var authoringState: MeasureAuthoringState {
        didSet {
            if authoringState == .committed {
                isExplicitlyAddedOpenMeasure = false
            }
        }
    }
    var isExplicitlyAddedOpenMeasure = false

    init(
        id: UUID,
        index: Int,
        meterOverride: Meter?,
        beatGridPreset: BeatGridPreset,
        rhythmMap: MeasureRhythmMap? = nil,
        pitchedNoteEvents: [LeadSheetPitchedNoteEvent] = [],
        manualLayoutWidth: Double? = nil,
        handwrittenRhythmicNotationData: Data? = nil,
        handwrittenRhythmicNotationCoordinateSpace: PersistentInkCoordinateSpace? = nil,
        barlineAfter: BarlineType,
        chordEvents: [ChordEvent],
        cueTextIDs: [UUID],
        roadmapObjectIDs: [UUID],
        authoringState: MeasureAuthoringState = .committed,
        leadingBarlineOverride: BarlineType? = nil
    ) {
        self.id = id
        self.index = index
        self.meterOverride = meterOverride
        self.beatGridPreset = beatGridPreset
        self.rhythmMap = rhythmMap
        self.pitchedNoteEvents = pitchedNoteEvents
        self.manualLayoutWidth = manualLayoutWidth
        self.handwrittenRhythmicNotationData = normalizedPersistentInkDrawingData(handwrittenRhythmicNotationData)
        self.handwrittenRhythmicNotationCoordinateSpace = Self.coordinateSpace(
            handwrittenRhythmicNotationCoordinateSpace,
            for: self.handwrittenRhythmicNotationData
        )
        self.leadingBarlineOverride = leadingBarlineOverride
        self.barlineAfter = barlineAfter
        self.chordEvents = chordEvents
        self.cueTextIDs = cueTextIDs
        self.roadmapObjectIDs = roadmapObjectIDs
        self.authoringState = authoringState
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case index
        case meterOverride
        case beatGridPreset
        case rhythmMap
        case pitchedNoteEvents
        case manualLayoutWidth
        case rhythmFittedRowID
        case usesDrawnRhythmTailWidth
        case rhythmSectionSplitLayoutSource
        case paperLayout
        case handwrittenRhythmicNotationData
        case handwrittenRhythmicNotationCoordinateSpace
        case leadingBarlineOverride
        case barlineAfter
        case chordEvents
        case cueTextIDs
        case roadmapObjectIDs
        case authoringState
        case isExplicitlyAddedOpenMeasure
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        index = try container.decode(Int.self, forKey: .index)
        meterOverride = try container.decodeIfPresent(Meter.self, forKey: .meterOverride)
        beatGridPreset = try container.decode(BeatGridPreset.self, forKey: .beatGridPreset)
        rhythmMap = try container.decodeIfPresent(MeasureRhythmMap.self, forKey: .rhythmMap)
        pitchedNoteEvents = try container.decodeIfPresent([LeadSheetPitchedNoteEvent].self, forKey: .pitchedNoteEvents) ?? []
        manualLayoutWidth = try container.decodeIfPresent(Double.self, forKey: .manualLayoutWidth)
        rhythmFittedRowID = try container.decodeIfPresent(UUID.self, forKey: .rhythmFittedRowID)
        usesDrawnRhythmTailWidth = try container.decodeIfPresent(Bool.self, forKey: .usesDrawnRhythmTailWidth) ?? false
        rhythmSectionSplitLayoutSource = try container.decodeIfPresent(RhythmSectionSplitLayoutSource.self,
            forKey: .rhythmSectionSplitLayoutSource)
        paperLayout = try container.decodeIfPresent(PaperMeasureLayout.self, forKey: .paperLayout)
        if paperLayout?.isValid == false { paperLayout = nil }
        handwrittenRhythmicNotationData = normalizedPersistentInkDrawingData(
            try container.decodeIfPresent(Data.self, forKey: .handwrittenRhythmicNotationData)
        )
        handwrittenRhythmicNotationCoordinateSpace = Self.coordinateSpace(
            try container.decodeIfPresent(
                PersistentInkCoordinateSpace.self,
                forKey: .handwrittenRhythmicNotationCoordinateSpace
            ),
            for: handwrittenRhythmicNotationData
        )
        leadingBarlineOverride = try container.decodeIfPresent(BarlineType.self, forKey: .leadingBarlineOverride)
        barlineAfter = try container.decode(BarlineType.self, forKey: .barlineAfter)
        chordEvents = try container.decode([ChordEvent].self, forKey: .chordEvents)
        cueTextIDs = try container.decode([UUID].self, forKey: .cueTextIDs)
        roadmapObjectIDs = try container.decode([UUID].self, forKey: .roadmapObjectIDs)
        authoringState = try container.decodeIfPresent(MeasureAuthoringState.self, forKey: .authoringState) ?? .committed
        if authoringState == .open {
            isExplicitlyAddedOpenMeasure = try container.decodeIfPresent(Bool.self,
                forKey: .isExplicitlyAddedOpenMeasure) ?? false
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(index, forKey: .index)
        try container.encodeIfPresent(meterOverride, forKey: .meterOverride)
        try container.encode(beatGridPreset, forKey: .beatGridPreset)
        try container.encodeIfPresent(rhythmMap, forKey: .rhythmMap)
        if !pitchedNoteEvents.isEmpty {
            try container.encode(pitchedNoteEvents, forKey: .pitchedNoteEvents)
        }
        try container.encodeIfPresent(manualLayoutWidth, forKey: .manualLayoutWidth)
        try container.encodeIfPresent(rhythmFittedRowID, forKey: .rhythmFittedRowID)
        if usesDrawnRhythmTailWidth {
            try container.encode(true, forKey: .usesDrawnRhythmTailWidth)
        }
        try container.encodeIfPresent(rhythmSectionSplitLayoutSource, forKey: .rhythmSectionSplitLayoutSource)
        try container.encodeIfPresent(paperLayout, forKey: .paperLayout)
        try container.encodeIfPresent(handwrittenRhythmicNotationData, forKey: .handwrittenRhythmicNotationData)
        try container.encodeIfPresent(
            handwrittenRhythmicNotationCoordinateSpace,
            forKey: .handwrittenRhythmicNotationCoordinateSpace
        )
        try container.encodeIfPresent(leadingBarlineOverride, forKey: .leadingBarlineOverride)
        try container.encode(barlineAfter, forKey: .barlineAfter)
        try container.encode(chordEvents, forKey: .chordEvents)
        try container.encode(cueTextIDs, forKey: .cueTextIDs)
        try container.encode(roadmapObjectIDs, forKey: .roadmapObjectIDs)
        try container.encode(authoringState, forKey: .authoringState)
        if isExplicitlyAddedOpenMeasure {
            try container.encode(true, forKey: .isExplicitlyAddedOpenMeasure)
        }
    }

    func resolvedMeter(defaultMeter: Meter) -> Meter {
        meterOverride ?? defaultMeter
    }

    private static func coordinateSpace(
        _ coordinateSpace: PersistentInkCoordinateSpace?,
        for drawingData: Data?
    ) -> PersistentInkCoordinateSpace? {
        drawingData == nil ? nil : coordinateSpace
    }

    func resolvedLayoutWidth(defaultWidth: CGFloat) -> CGFloat {
        let proposedWidth = manualLayoutWidth.map { CGFloat($0) } ?? defaultWidth
        return Self.clampedManualLayoutWidth(proposedWidth)
    }

    var drawnRhythmTailLayoutWidth: CGFloat? {
        guard usesDrawnRhythmTailWidth, let manualLayoutWidth,
              manualLayoutWidth.isFinite,
              (Self.minimumDrawnRhythmTailWidth...Self.maximumManualLayoutWidth).contains(CGFloat(manualLayoutWidth)) else {
            return nil
        }
        return CGFloat(manualLayoutWidth)
    }

    static func clampedManualLayoutWidth(_ width: CGFloat) -> CGFloat {
        min(max(width, minimumManualLayoutWidth), maximumManualLayoutWidth)
    }
}

enum BeatGridPreset: String, Codable, CaseIterable, Hashable {
    case simple
    case swung
    case eighthSubdivision
    case tripletSubdivision
}

enum BarlineType: String, Codable, CaseIterable, Hashable, Sendable {
    case single
    case double
    case final
}
