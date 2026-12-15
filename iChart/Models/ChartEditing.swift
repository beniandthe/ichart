import CoreGraphics
import Foundation
#if canImport(PencilKit)
import PencilKit
#endif

enum DoubleBarlineEdge: Hashable {
    case leading
    case trailing
}

extension Chart {
    private func persistentInkCoordinateSpace(
        _ coordinateSpace: PersistentInkCoordinateSpace?,
        for drawingData: Data?
    ) -> PersistentInkCoordinateSpace? {
        drawingData == nil ? nil : coordinateSpace
    }

    func resolvedAuthoringMeasureID(preferredMeasureID: UUID? = nil) -> UUID? {
        if let preferredMeasureID,
           measure(id: preferredMeasureID) != nil {
            return preferredMeasureID
        }

        return measures.first(where: { $0.authoringState == .open })?.id
            ?? measures.last?.id
    }

    mutating func completeInitialSetup(
        title: String,
        key: DocumentKey,
        meter: Meter,
        staffStyle: StaffStyle,
        startingMeasureCount: Int = 1,
        clef: ChartClef = .treble,
        stylePreset: StylePreset? = nil
    ) {
        let wasCompletedInitialSetup = hasCompletedInitialSetup
        self.title = title
        if wasCompletedInitialSetup {
            _ = applyDocumentKeyChange(key)
        } else {
            documentKey = key
            keyChanges = []
        }
        defaultMeter = meter
        self.staffStyle = staffStyle
        if !wasCompletedInitialSetup {
            defaultClef = clef
            hasExplicitClefSelection = layoutStyle.profile.setupPolicy.allowsInitialClefSelection
        }
        if let stylePreset {
            self.stylePreset = stylePreset
        }
        timeSignatureChanges = []
        ensureInitialSystem()
        if measures.isEmpty {
            let measureDefaults = layoutStyle.profile.measureDefaults
            systems[0].spacingMode = measureDefaults.systemSpacingMode
            systems[0].measures = Self.makeInitialMeasures(
                count: startingMeasureCount,
                measureDefaults: measureDefaults
            )
        }
        hasCompletedInitialSetup = true
        updatedAt = .now
    }

    mutating func setStylePreset(_ preset: StylePreset) {
        stylePreset = preset
        updatedAt = .now
    }

    mutating func setNotationFont(_ preset: NotationFontPreset) {
        notationFont = preset.releaseSafePreset
        updatedAt = .now
    }

    mutating func setMatchedFontFamily(_ preset: ChartFontFamilyPreset) {
        let safePreset = preset.releaseSafeTextFamily
        typography.matchedSet = safePreset
        notationFont = safePreset.notationFont
        updatedAt = .now
    }

    mutating func setChordFontOverride(_ preset: ChartFontFamilyPreset?) {
        typography.chordOverride = preset?.releaseSafeTextFamily
        updatedAt = .now
    }

    mutating func setHeaderFontOverride(_ preset: ChartFontFamilyPreset?) {
        typography.headerOverride = preset?.releaseSafeTextFamily
        updatedAt = .now
    }

    mutating func setTextFontOverride(_ preset: ChartFontFamilyPreset?) {
        typography.textOverride = preset?.releaseSafeTextFamily
        updatedAt = .now
    }

    mutating func setEngravingPreset(_ preset: EngravingPreset) {
        engravingPreset = preset
        updatedAt = .now
    }

    mutating func setNotationReadability(_ preset: NotationReadabilityPreset) {
        guard notationReadability != preset else {
            return
        }

        notationReadability = preset
        updatedAt = .now
    }

    mutating func setRepeatWings(_ enabled: Bool) {
        guard repeatWings != enabled else {
            return
        }

        repeatWings = enabled
        updatedAt = .now
    }

    mutating func setStaffSystemDensity(_ density: StaffSystemDensity) {
        guard staffSystemDensity != density || customSystemSpacingScale != nil else {
            return
        }

        staffSystemDensity = density
        customSystemSpacingScale = nil
        updatedAt = .now
    }

    mutating func setCustomSystemSpacingScale(_ scale: Double) {
        guard scale.isFinite else { return }
        let normalized = ChartCustomSystemSpacing.clamp(scale)
        guard customSystemSpacingScale != normalized else { return }
        customSystemSpacingScale = normalized
        updatedAt = .now
    }

    mutating func setHeaderInputMode(_ mode: ChartHeaderInputMode) {
        guard headerInputMode != mode else {
            return
        }

        headerInputMode = mode
        updatedAt = .now
    }

    mutating func setTranspositionView(_ view: TranspositionView) {
        defaultTranspositionView = view
        updatedAt = .now
    }

    @discardableResult
    mutating func setDisplayedDocumentKey(_ key: DocumentKey) -> Bool {
        setDocumentKey(key.concertKey(for: defaultTranspositionView))
    }

    @discardableResult
    mutating func setDocumentKey(_ key: DocumentKey) -> Bool {
        applyDocumentKeyChange(key)
    }

    @discardableResult
    private mutating func applyDocumentKeyChange(_ key: DocumentKey) -> Bool {
        guard documentKey != key else {
            return false
        }

        let transpositionSemitones = documentKey.semitoneDelta(to: key)
        let sourceKeys = Self.effectiveKeysByMeasureID(in: systems,
            documentKey: documentKey, keyChanges: keyChanges)
        documentKey = key
        if let firstMeasureID = measures.first?.id {
            keyChanges.removeAll { $0.measureID == firstMeasureID }
        }
        transposeKeyChanges(by: transpositionSemitones)
        transposeChordEvents(by: transpositionSemitones, in: measures.indices, sourceKeys: sourceKeys)
        updatedAt = .now
        return true
    }

    func effectiveKey(for measure: Measure) -> DocumentKey {
        effectiveKey(forMeasureID: measure.id)
    }

    func effectiveKey(forMeasureID measureID: UUID) -> DocumentKey {
        Self.effectiveKeysByMeasureID(in: systems, documentKey: documentKey,
            keyChanges: keyChanges)[measureID] ?? documentKey
    }

    func keyChange(atStartOf measureID: UUID) -> KeyChange? {
        keyChanges.first(where: { $0.measureID == measureID })
    }

    @discardableResult
    mutating func setDisplayedKeyChange(_ key: DocumentKey, atStartOf measureID: UUID) -> Bool {
        setKeyChange(
            key.concertKey(for: defaultTranspositionView),
            atStartOf: measureID
        )
    }

    @discardableResult
    mutating func setKeyChange(_ key: DocumentKey, atStartOf measureID: UUID) -> Bool {
        guard measure(id: measureID) != nil,
              let targetIndex = measures.firstIndex(where: { $0.id == measureID }) else {
            return false
        }

        if measures.first?.id == measureID {
            return setDocumentKey(key)
        }

        let sourceKeys = Self.effectiveKeysByMeasureID(in: systems,
            documentKey: documentKey, keyChanges: keyChanges)
        let previousKey = sourceKeys[measureID] ?? documentKey
        let normalizedKey = DocumentKey.allStandardKeys.contains(key) ? key : documentKey
        if let existingIndex = keyChanges.firstIndex(where: { $0.measureID == measureID }) {
            guard keyChanges[existingIndex].key != normalizedKey else {
                return false
            }

            keyChanges[existingIndex].key = normalizedKey
        } else {
            keyChanges.append(KeyChange(measureID: measureID, key: normalizedKey))
        }
        keyChanges = normalizedKeyChanges(for: measures)
        let nextKeyChangeIndex = keyChangeMeasureIndex(after: targetIndex)
        let transpositionRange = targetIndex..<(nextKeyChangeIndex ?? measures.count)
        transposeChordEvents(
            by: previousKey.semitoneDelta(to: normalizedKey),
            in: transpositionRange, sourceKeys: sourceKeys
        )
        var forcedBreakStartIDs = currentForcedSystemBreakStartIDs()
        if !forcedBreakStartIDs.contains(measureID) {
            keyChangeSystemBreakMeasureIDs.insert(measureID)
        }
        forcedBreakStartIDs.insert(measureID)
        rebuildSystems(using: measures, forcedBreakStartIDsOverride: forcedBreakStartIDs)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func removeKeyChange(atStartOf measureID: UUID) -> Bool {
        guard let targetIndex = measures.firstIndex(where: { $0.id == measureID }),
              keyChanges.contains(where: { $0.measureID == measureID }) else {
            return false
        }

        let sourceKeys = Self.effectiveKeysByMeasureID(in: systems,
            documentKey: documentKey, keyChanges: keyChanges)
        let previousKey = sourceKeys[measureID] ?? documentKey
        let previousCount = keyChanges.count
        keyChanges.removeAll { $0.measureID == measureID }
        guard keyChanges.count != previousCount else {
            return false
        }

        let newKey = effectiveKey(forMeasureID: measureID)
        let nextKeyChangeIndex = keyChangeMeasureIndex(after: targetIndex)
        let transpositionRange = targetIndex..<(nextKeyChangeIndex ?? measures.count)
        transposeChordEvents(
            by: previousKey.semitoneDelta(to: newKey),
            in: transpositionRange, sourceKeys: sourceKeys
        )
        var forcedBreakStartIDs = currentForcedSystemBreakStartIDs()
        if keyChangeSystemBreakMeasureIDs.remove(measureID) != nil {
            forcedBreakStartIDs.remove(measureID)
        }
        rebuildSystems(using: measures, forcedBreakStartIDsOverride: forcedBreakStartIDs)
        updatedAt = .now
        return true
    }

    mutating func setChordTranspositionSemitones(_ semitones: Int) {
        let normalizedSemitones = Self.normalizedChordTranspositionSemitones(semitones)
        guard normalizedSemitones != 0 else {
            if chordTranspositionSemitones != 0 {
                chordTranspositionSemitones = 0
                updatedAt = .now
            }
            return
        }

        systems = Self.systemsApplyingChordTransposition(to: systems, by: normalizedSemitones,
            keysByMeasureID: Self.effectiveKeysByMeasureID(in: systems,
                documentKey: documentKey, keyChanges: keyChanges))
        chordTranspositionSemitones = 0
        updatedAt = .now
    }

    mutating func transposeChordsByHalfSteps(_ delta: Int) {
        let normalizedDelta = Self.normalizedChordTranspositionSemitones(delta)
        guard normalizedDelta != 0 else {
            return
        }

        systems = Self.systemsApplyingChordTransposition(to: systems, by: normalizedDelta,
            keysByMeasureID: Self.effectiveKeysByMeasureID(in: systems,
                documentKey: documentKey, keyChanges: keyChanges))
        chordTranspositionSemitones = 0
        updatedAt = .now
    }

    @discardableResult
    mutating func setMeasureManualLayoutWidth(_ width: CGFloat?, for measureID: UUID) -> CGFloat? {
        guard let location = measureLocation(id: measureID) else {
            return nil
        }

        let normalizedWidth = width.map { Measure.clampedManualLayoutWidth($0) }
        let normalizedStoredWidth = normalizedWidth.map(Double.init)
        let splitGroupID = systems[location.systemIndex].measures[location.measureIndex]
            .rhythmSectionSplitLayoutSource?.groupID
        guard systems[location.systemIndex].measures[location.measureIndex].manualLayoutWidth != normalizedStoredWidth
                || systems[location.systemIndex].measures[location.measureIndex].usesDrawnRhythmTailWidth
                || splitGroupID != nil else {
            return normalizedWidth
        }

        if let fittedRowID = systems[location.systemIndex].measures[location.measureIndex].rhythmFittedRowID {
            for systemIndex in systems.indices {
                for measureIndex in systems[systemIndex].measures.indices where
                    systems[systemIndex].measures[measureIndex].rhythmFittedRowID == fittedRowID {
                    systems[systemIndex].measures[measureIndex].rhythmFittedRowID = nil
                }
            }
        }
        if let splitGroupID {
            // A deliberate resize, reset or Equal Row makes these physical
            // measures independent sizing units. Internal divider writes use
            // their own setter and retain the source grouping.
            for systemIndex in systems.indices {
                for measureIndex in systems[systemIndex].measures.indices where
                    systems[systemIndex].measures[measureIndex].rhythmSectionSplitLayoutSource?.groupID == splitGroupID {
                    systems[systemIndex].measures[measureIndex].rhythmSectionSplitLayoutSource = nil
                }
            }
        }
        systems[location.systemIndex].measures[location.measureIndex].manualLayoutWidth = normalizedStoredWidth
        systems[location.systemIndex].measures[location.measureIndex].usesDrawnRhythmTailWidth = false
        updatedAt = .now
        return normalizedWidth
    }

    @discardableResult
    mutating func fitRhythmMeasureRows(_ rows: [[UUID]], availableWidths: [CGFloat]) -> Bool {
        guard layoutStyle == .rhythmSectionSheet,
              !rows.isEmpty,
              rows.count == availableWidths.count,
              availableWidths.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            return false
        }
        let orderedMeasureIDs = measures.map(\.id)
        let requestedIDs = rows.flatMap { $0 }
        guard Set(requestedIDs).count == requestedIDs.count,
              rows.allSatisfy({ row in
                  guard let firstID = row.first,
                        let start = orderedMeasureIDs.firstIndex(of: firstID) else { return false }
                  return orderedMeasureIDs.dropFirst(start).prefix(row.count).elementsEqual(row)
              }) else {
            return false
        }

        for (row, availableWidth) in zip(rows, availableWidths) {
            for measureID in row {
                // Keep an ordinary manual width for the edit that follows a
                // responsive fit and for builds that read just the widths.
                setMeasureManualLayoutWidth(availableWidth / CGFloat(row.count), for: measureID)
            }
        }
        let fittedRowIDs = Dictionary(uniqueKeysWithValues: rows.flatMap { row in
            let fittedRowID = UUID()
            return row.map { ($0, fittedRowID) }
        })
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                let measureID = systems[systemIndex].measures[measureIndex].id
                if let fittedRowID = fittedRowIDs[measureID] {
                    systems[systemIndex].measures[measureIndex].rhythmFittedRowID = fittedRowID
                }
            }
        }
        updatedAt = .now
        return true
    }

    func canInsertSystemBreak(before measureID: UUID) -> Bool {
        guard supportsManualSystemBreaks,
              let flatMeasureIndex = measures.firstIndex(where: { $0.id == measureID }) else {
            return false
        }

        return flatMeasureIndex > 0
            && !currentForcedSystemBreakStartIDs().contains(measureID)
    }

    func canRemoveSystemBreak(before measureID: UUID) -> Bool {
        guard supportsManualSystemBreaks,
              let location = measureLocation(id: measureID),
              location.systemIndex > 0,
              location.measureIndex == 0,
              systems[location.systemIndex].lineBreakRule == .forced,
              !systems[location.systemIndex].startsNewPage,
              keyChange(atStartOf: measureID) == nil else {
            return false
        }

        guard layoutStyle == .simpleChordSheet && !usesPaperMeasureLayout else {
            return true
        }

        let mergedMeasureCount = systems[location.systemIndex - 1].measures.count
            + systems[location.systemIndex].measures.count
        return mergedMeasureCount <= simpleSystemMeasureCap
    }

    func hasExplicitPageBreak(before measureID: UUID) -> Bool {
        currentPageBreakStartIDs().contains(measureID)
    }

    /// Move the break between two neighboring visual rows while keeping
    /// measure order, identity, and musical contents intact.
    @discardableResult
    mutating func reflowMeasureRows(
        _ originalRows: [[UUID]],
        into rows: [[UUID]],
        equalizedWidthPerMeasure: [CGFloat]
    ) -> Bool {
        guard supportsManualSystemBreaks,
              originalRows.count == 2,
              let previousBreakID = originalRows.last?.first,
              let firstID = originalRows.first?.first,
              (1...2).contains(rows.count),
              rows.count == equalizedWidthPerMeasure.count,
              equalizedWidthPerMeasure.allSatisfy({ $0.isFinite && $0 > 0 }),
              rows.allSatisfy({ !$0.isEmpty && (layoutStyle != .simpleChordSheet || $0.count <= simpleSystemMeasureCap) }),
              originalRows != rows,
              !hasExplicitPageBreak(before: previousBreakID),
              keyChange(atStartOf: previousBreakID) == nil else {
            return false
        }

        let flatMeasures = measures
        let orderedIDs = originalRows.flatMap { $0 }
        guard orderedIDs == rows.flatMap({ $0 }),
              let firstIndex = flatMeasures.firstIndex(where: { $0.id == firstID }),
              flatMeasures.dropFirst(firstIndex).prefix(orderedIDs.count).map(\.id) == orderedIDs else {
            return false
        }

        var breaks = currentForcedSystemBreakStartIDs()
        let fixedBreaks = breaks.union(currentPageBreakStartIDs()).union(keyChanges.map(\.measureID))
        guard originalRows.allSatisfy({ row in
            row.dropFirst().allSatisfy { !fixedBreaks.contains($0) }
        }) else {
            return false
        }
        let replacesForcedBreak = breaks.remove(previousBreakID) != nil
        if layoutStyle == .simpleChordSheet || replacesForcedBreak,
           let newBreakID = rows.dropFirst().first?.first {
            breaks.insert(newBreakID)
        }
        if layoutStyle == .simpleChordSheet {
            // Simple renders its model systems directly. Keep the boundaries
            // surrounding these rows when either used to begin at the cap.
            breaks.insert(firstID)
            let followingIndex = firstIndex + orderedIDs.count
            if flatMeasures.indices.contains(followingIndex) {
                breaks.insert(flatMeasures[followingIndex].id)
            }
        }

        var candidate = self
        if usesPaperMeasureLayout {
            return reflowPaperMeasureRows(originalRows, into: rows)
        }
        candidate.rebuildSystems(using: flatMeasures, forcedBreakStartIDsOverride: breaks)
        if layoutStyle == .rhythmSectionSheet {
            let bodyWidths = zip(rows, equalizedWidthPerMeasure).map { CGFloat($0.count) * $1 }
            guard candidate.fitRhythmMeasureRows(rows, availableWidths: bodyWidths) else { return false }
        } else {
            for (row, width) in zip(rows, equalizedWidthPerMeasure) {
                for id in row {
                    candidate.setMeasureManualLayoutWidth(width, for: id)
                }
            }
        }
        candidate.updatedAt = .now
        self = candidate
        return true
    }

    @discardableResult
    mutating func insertSystemBreak(before measureID: UUID) -> Bool {
        guard canInsertSystemBreak(before: measureID) else {
            return false
        }
        if usesPaperMeasureLayout { return insertPaperSystemBreak(before: measureID) }

        var forcedBreakStartIDs = currentForcedSystemBreakStartIDs()
        forcedBreakStartIDs.insert(measureID)
        rebuildSystems(using: measures, forcedBreakStartIDsOverride: forcedBreakStartIDs)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func removeSystemBreak(before measureID: UUID) -> Bool {
        guard canRemoveSystemBreak(before: measureID) else {
            return false
        }
        if usesPaperMeasureLayout { return removePaperSystemBreak(before: measureID) }

        var forcedBreakStartIDs = currentForcedSystemBreakStartIDs()
        forcedBreakStartIDs.remove(measureID)
        rebuildSystems(using: measures, forcedBreakStartIDsOverride: forcedBreakStartIDs)
        updatedAt = .now
        return true
    }

    func canInsertSimpleSystemBreak(before measureID: UUID) -> Bool {
        layoutStyle == .simpleChordSheet
            && canInsertSystemBreak(before: measureID)
    }

    func canRemoveSimpleSystemBreak(before measureID: UUID) -> Bool {
        layoutStyle == .simpleChordSheet
            && canRemoveSystemBreak(before: measureID)
    }

    @discardableResult
    mutating func insertSimpleSystemBreak(before measureID: UUID) -> Bool {
        guard layoutStyle == .simpleChordSheet else {
            return false
        }

        return insertSystemBreak(before: measureID)
    }

    @discardableResult
    mutating func removeSimpleSystemBreak(before measureID: UUID) -> Bool {
        guard layoutStyle == .simpleChordSheet else {
            return false
        }

        return removeSystemBreak(before: measureID)
    }

    @discardableResult
    mutating func applyMeterChange(
        _ meter: Meter,
        after measureID: UUID,
        scope: TimeSignatureApplicationScope
    ) -> UUID? {
        applyingMeterChangePreservingLegacyArticulationBeats { chart in
            chart.applyMeterChangeAfterMeasure(meter, measureID: measureID, scope: scope)
        }
    }

    private mutating func applyMeterChangeAfterMeasure(
        _ meter: Meter,
        measureID: UUID,
        scope: TimeSignatureApplicationScope
    ) -> UUID? {
        guard let location = measureLocation(id: measureID) else {
            return nil
        }

        let sourceIndex = flattenedMeasureIndex(for: location)
        let requiredFollowingMeasures: Int
        switch scope {
        case .fixedMeasureCount(let additionalMeasureCount):
            requiredFollowingMeasures = max(1, additionalMeasureCount + 1)
        case .toEndOfPiece, .toNextTimeSignature:
            requiredFollowingMeasures = 1
        }

        ensureMeasuresExist(afterMeasureAt: sourceIndex, count: requiredFollowingMeasures)

        let refreshedMeasures = measures
        guard refreshedMeasures.indices.contains(sourceIndex + 1) else {
            return nil
        }

        let sourceMeasureID = refreshedMeasures[sourceIndex].id
        let sourceMeter = effectiveMeter(for: refreshedMeasures[sourceIndex])

        setTimeSignatureChange(after: sourceMeasureID, meter: meter)

        switch scope {
        case .toNextTimeSignature:
            break
        case .toEndOfPiece:
            removeTimeSignatureChanges(afterMeasureIndexGreaterThan: sourceIndex)
        case .fixedMeasureCount(let additionalMeasureCount):
            let lastAffectedIndex = min(sourceIndex + additionalMeasureCount + 1, measures.count - 1)
            removeTimeSignatureChanges(afterMeasureIndexIn: (sourceIndex + 1)..<lastAffectedIndex)

            let lastAffectedMeasureID = measures[lastAffectedIndex].id
            let existingBoundaryChange = timeSignatureChange(after: lastAffectedMeasureID)
            if existingBoundaryChange?.meter == meter || existingBoundaryChange == nil {
                setTimeSignatureChange(after: lastAffectedMeasureID, meter: sourceMeter)
            }
        }

        rebuildSystems(using: measures)
        updatedAt = .now
        let changedMeasureIndex = sourceIndex + 1
        return measures.indices.contains(changedMeasureIndex)
            ? measures[changedMeasureIndex].id
            : nil
    }

    @discardableResult
    mutating func applyMeterChange(
        _ meter: Meter,
        startingAt measureID: UUID,
        scope: TimeSignatureApplicationScope
    ) -> UUID? {
        guard let location = measureLocation(id: measureID) else {
            return nil
        }

        let selectedIndex = flattenedMeasureIndex(for: location)
        guard selectedIndex > 0 else {
            return applyingMeterChangePreservingLegacyArticulationBeats { chart in
                chart.applyMeterChangeStartingAtFirstMeasure(meter, scope: scope)
            }
        }

        let refreshedMeasures = measures
        let previousMeasureID = refreshedMeasures[selectedIndex - 1].id
        return applyMeterChange(meter, after: previousMeasureID, scope: scope)
    }

    func canApplyMeterToFreeInkArticulations(
        _ meter: Meter,
        startingAt measureID: UUID,
        scope: TimeSignatureApplicationScope
    ) -> Bool {
        guard freeInkArticulations.contains(where: { $0.legacyBeatIndex != nil }),
              measure(id: measureID) != nil else { return true }
        var candidate = self
        return candidate.applyMeterChange(meter, startingAt: measureID, scope: scope) != nil
    }

    private mutating func applyingMeterChangePreservingLegacyArticulationBeats(
        _ edit: (inout Chart) -> UUID?
    ) -> UUID? {
        let legacyMarks = freeInkArticulations.filter { $0.legacyBeatIndex != nil }
        guard !legacyMarks.isEmpty else { return edit(&self) }
        var candidate = self
        guard let changedMeasureID = edit(&candidate),
              legacyMarks.allSatisfy({ articulation in
                  guard let measureID = articulation.measureID,
                        let beatIndex = articulation.legacyBeatIndex,
                        let newMeasure = candidate.measure(id: measureID) else { return true }
                  let newMeter = newMeasure.resolvedMeter(defaultMeter: candidate.defaultMeter)
                  if beatIndex >= 0, beatIndex < newMeter.numerator {
                      return true
                  }
                  let oldMeter = measure(id: measureID)?.resolvedMeter(defaultMeter: defaultMeter)
                  return oldMeter == newMeter
              }) else {
            return nil
        }
        self = candidate
        return changedMeasureID
    }

    @discardableResult
    private mutating func applyMeterChangeStartingAtFirstMeasure(
        _ meter: Meter,
        scope: TimeSignatureApplicationScope
    ) -> UUID? {
        let sourceMeter = defaultMeter
        let requiredAffectedMeasures: Int
        switch scope {
        case .fixedMeasureCount(let additionalMeasureCount):
            requiredAffectedMeasures = max(1, additionalMeasureCount + 1)
        case .toEndOfPiece, .toNextTimeSignature:
            requiredAffectedMeasures = 1
        }

        ensureMeasuresExist(startingAtFirstMeasureWithCount: requiredAffectedMeasures)
        guard !measures.isEmpty else {
            return nil
        }

        defaultMeter = meter

        switch scope {
        case .toNextTimeSignature:
            break
        case .toEndOfPiece:
            timeSignatureChanges.removeAll()
        case .fixedMeasureCount(let additionalMeasureCount):
            let lastAffectedIndex = min(additionalMeasureCount, measures.count - 1)
            removeTimeSignatureChanges(afterMeasureIndexIn: 0..<lastAffectedIndex)

            let lastAffectedMeasureID = measures[lastAffectedIndex].id
            let existingBoundaryChange = timeSignatureChange(after: lastAffectedMeasureID)
            if existingBoundaryChange?.meter == meter || existingBoundaryChange == nil {
                setTimeSignatureChange(after: lastAffectedMeasureID, meter: sourceMeter)
            }
        }

        rebuildSystems(using: measures)
        updatedAt = .now
        return measures.first?.id
    }

    @discardableResult
    mutating func appendMeasure(
        authoringState: MeasureAuthoringState = .committed,
        barlineAfter: BarlineType = .single
    ) -> UUID {
        if usesPaperMeasureLayout,
           let target = measures.last(where: { $0.authoringState == .committed || !$0.chordEvents.isEmpty })
                ?? measures.first,
           let inserted = insertPaperMeasures(after: target.id, count: 1, barlineAfter: barlineAfter)?.first {
            return inserted
        }
        let newMeasure = Self.makeMeasure(
            index: measures.count + 1,
            authoringState: authoringState,
            barlineAfter: barlineAfter,
            beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
        )
        appendPreparedMeasure(newMeasure)
        updatedAt = .now
        return newMeasure.id
    }

    @discardableResult
    mutating func insertMeasure(
        inRhythmRow measureIDs: [UUID],
        availableWidth: CGFloat,
        after measureID: UUID? = nil,
        barlineAfter: BarlineType = .single
    ) -> UUID? {
        guard layoutStyle == .rhythmSectionSheet, let rowStartID = measureIDs.first else {
            return nil
        }

        var candidate = self
        var row = measureIDs
        let insertedMeasureID: UUID
        if usesPaperMeasureLayout, let measureID {
            return insertPaperMeasures(after: measureID, count: 1, barlineAfter: barlineAfter)?.first
        }
        if let measureID {
            guard let offset = row.firstIndex(of: measureID),
                  let target = candidate.measure(id: measureID) else { return nil }
            let inserted = target.authoringState == .open
                ? candidate.commitOpenMeasure(barlineAfter: barlineAfter, explicitlyAddsNextMeasure: true)
                : candidate.insertMeasure(after: measureID, barlineAfter: barlineAfter)
            guard let inserted else { return nil }
            insertedMeasureID = inserted
            row.insert(inserted, at: offset + 1)
        } else {
            guard candidate.measures.first?.id == rowStartID else { return nil }
            insertedMeasureID = candidate.insertMeasureAtBeginning(barlineAfter: barlineAfter)
            row.insert(insertedMeasureID, at: 0)
        }
        guard candidate.fitRhythmMeasureRows([row], availableWidths: [availableWidth]) else { return nil }
        self = candidate
        return insertedMeasureID
    }

    @discardableResult
    mutating func insertOneMeasureAfterForEditing(
        _ measureID: UUID,
        barlineAfter: BarlineType = .single,
        extendingRepeat repeatID: UUID? = nil,
        rhythmRow: (measureIDs: [UUID], availableWidth: CGFloat)? = nil
    ) -> UUID? {
        guard let target = measure(id: measureID) else { return nil }
        var candidate = self
        let insertedID: UUID?
        if usesPaperMeasureLayout {
            insertedID = candidate.insertPaperMeasures(after: measureID, count: 1, barlineAfter: barlineAfter)?.first
        } else if let rhythmRow, layoutStyle == .rhythmSectionSheet {
            insertedID = candidate.insertMeasure(inRhythmRow: rhythmRow.measureIDs,
                availableWidth: rhythmRow.availableWidth, after: measureID, barlineAfter: barlineAfter)
        } else if target.authoringState == .open {
            insertedID = candidate.commitOpenMeasure(
                barlineAfter: barlineAfter, explicitlyAddsNextMeasure: true)
        } else {
            insertedID = candidate.insertMeasure(after: measureID, barlineAfter: barlineAfter)
        }
        guard let insertedID,
              candidate.extendClosingRepeat(repeatID, from: measureID, through: insertedID) else {
            return nil
        }
        self = candidate
        return insertedID
    }

    @discardableResult
    mutating func insertMeasureStackAfterForEditing(
        _ measureID: UUID,
        count: Int,
        extendingRepeat repeatID: UUID? = nil
    ) -> [UUID]? {
        guard count > 0, let target = measure(id: measureID) else { return nil }
        var candidate = self
        if usesPaperMeasureLayout {
            guard let insertedIDs = candidate.insertPaperMeasures(after: measureID, count: count, barlineAfter: .single),
                  let lastID = insertedIDs.last,
                  candidate.extendClosingRepeat(repeatID, from: measureID, through: lastID) else { return nil }
            self = candidate
            return insertedIDs
        }
        if target.authoringState == .open, candidate.commitOpenMeasure() == nil {
            return nil
        }
        guard let insertedIDs = candidate.insertMeasures(after: measureID, count: count),
              let lastID = insertedIDs.last,
              candidate.extendClosingRepeat(repeatID, from: measureID, through: lastID) else {
            return nil
        }
        self = candidate
        return insertedIDs
    }

    // Moving an inner endpoint past an outer repeat would make the ranges cross.
    // When several repeats share this boundary, only the outermost can extend alone.
    private mutating func extendClosingRepeat(
        _ repeatID: UUID?,
        from oldEnd: UUID,
        through newEnd: UUID
    ) -> Bool {
        guard let repeatID else { return true }
        guard let outermost = closingRepeatSpans(at: oldEnd).first, outermost.id == repeatID else {
            return false
        }
        return updateRepeatSpan(repeatID, startMeasureID: outermost.startMeasureID, endMeasureID: newEnd)
    }

    @discardableResult
    mutating func insertMeasureAtBeginning(
        authoringState: MeasureAuthoringState = .committed,
        barlineAfter: BarlineType = .single
    ) -> UUID {
        let newMeasure = Self.makeMeasure(
            index: 1,
            authoringState: authoringState,
            barlineAfter: barlineAfter,
            beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
        )
        insertPreparedMeasure(newMeasure, at: 0)
        updatedAt = .now
        return newMeasure.id
    }

    @discardableResult
    mutating func insertMeasure(
        after measureID: UUID,
        authoringState: MeasureAuthoringState = .committed,
        barlineAfter: BarlineType = .single
    ) -> UUID? {
        if usesPaperMeasureLayout {
            return insertPaperMeasures(after: measureID, count: 1, barlineAfter: barlineAfter)?.first
        }
        guard let targetLocation = measureLocation(id: measureID) else {
            return nil
        }

        let newMeasure = Self.makeMeasure(
            index: flattenedMeasureIndex(for: targetLocation) + 2,
            authoringState: authoringState,
            barlineAfter: barlineAfter,
            beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
        )
        insertPreparedMeasure(newMeasure, after: targetLocation)
        updatedAt = .now
        return newMeasure.id
    }

    @discardableResult
    mutating func insertMeasures(
        after measureID: UUID,
        count: Int,
        authoringState: MeasureAuthoringState = .committed,
        barlineAfter: BarlineType = .single
    ) -> [UUID]? {
        if usesPaperMeasureLayout {
            return insertPaperMeasures(after: measureID, count: count, barlineAfter: barlineAfter)
        }
        guard count > 0,
              let targetLocation = measureLocation(id: measureID) else {
            return nil
        }

        let insertionIndex = flattenedMeasureIndex(for: targetLocation) + 1
        let newMeasures = (0..<count).map { offset in
            Self.makeMeasure(
                index: insertionIndex + offset + 1,
                authoringState: authoringState,
                barlineAfter: barlineAfter,
                beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
            )
        }
        insertPreparedMeasures(newMeasures, at: insertionIndex)
        updatedAt = .now
        return newMeasures.map(\.id)
    }

    @discardableResult
    mutating func appendPage() -> UUID? {
        guard hasCompletedInitialSetup else {
            return nil
        }
        if usesPaperMeasureLayout { return appendPaperWritingRows(count: 8) }

        let measureDefaults = layoutStyle.profile.measureDefaults
        let addedMeasureCount = measureDefaults.addedPageMeasureCount
        let insertionIndex = measures.count
        let newMeasures = (0..<addedMeasureCount).map { offset in
            Self.makeMeasure(
                index: insertionIndex + offset + 1,
                authoringState: .committed,
                barlineAfter: offset == addedMeasureCount - 1 ? .double : .single,
                beatGridPreset: measureDefaults.beatGridPreset
            )
        }
        guard let firstNewMeasureID = newMeasures.first?.id else {
            return nil
        }

        var flattenedMeasures = measures
        if let lastIndex = flattenedMeasures.indices.last,
           flattenedMeasures[lastIndex].authoringState == .open {
            flattenedMeasures[lastIndex].authoringState = .committed
        }
        flattenedMeasures.append(contentsOf: newMeasures)

        var forcedBreakStartIDs = currentForcedSystemBreakStartIDs()
        forcedBreakStartIDs.formUnion(keyChangeSystemBreakMeasureIDs)
        var pageBreakStartIDs = currentPageBreakStartIDs()
        pageBreakStartIDs.insert(firstNewMeasureID)
        forcedBreakStartIDs.insert(firstNewMeasureID)

        rebuildSystems(
            using: flattenedMeasures,
            forcedBreakStartIDsOverride: forcedBreakStartIDs,
            pageBreakStartIDsOverride: pageBreakStartIDs
        )
        updatedAt = .now
        return firstNewMeasureID
    }

    func deletingMeasureResetsBarline(id measureID: UUID) -> Bool {
        guard let location = measureLocation(id: measureID) else { return false }
        return canClearFirstMeasureTrailingBarline(at: location)
    }

    func canDeleteMeasure(id measureID: UUID) -> Bool {
        guard let location = measureLocation(id: measureID) else {
            return false
        }

        let hasDeletableMeasure = usesPaperMeasureLayout
            ? canDeleteFinalPaperMeasures(in: [measureID]) : measures.count > 1
        return canClearFirstMeasureTrailingBarline(at: location)
            || (hasDeletableMeasure
                && (layoutStyle == .simpleChordSheet || !hasFreeInkArticulations(in: [measureID])))
    }

    func canDeleteMeasures(from startMeasureID: UUID, through endMeasureID: UUID) -> Bool {
        guard let deletionRange = deletionRange(from: startMeasureID, through: endMeasureID) else {
            return false
        }

        let flattenedMeasures = measures
        let removedMeasureIDs = Set(flattenedMeasures[deletionRange].map(\.id))
        let hasDeletableRange = usesPaperMeasureLayout
            ? canDeleteFinalPaperMeasures(in: removedMeasureIDs) : deletionRange.count < flattenedMeasures.count
        return hasDeletableRange
            && (layoutStyle == .simpleChordSheet || !hasFreeInkArticulations(in: removedMeasureIDs))
    }

    func hasFreeInkArticulations(in measureIDs: Set<UUID>) -> Bool {
        freeInkArticulations.contains { articulation in
            let targetMeasureID: UUID?
            if case let .chord(id) = articulation.attachment {
                targetMeasureID = measureContainingChordEvent(id: id)?.id
            } else {
                targetMeasureID = articulation.measureID
            }
            if let targetMeasureID, measureIDs.contains(targetMeasureID) {
                return true
            }
            return articulation.sourceCoordinateSpace?.measureAnchors?.contains {
                measureIDs.contains($0.measureID)
            } == true
        }
    }

    private mutating func preserveSimpleArticulationSourcesBeforeEditing(measureIDs: Set<UUID>) {
        guard layoutStyle == .simpleChordSheet else { return }
        for index in freeInkArticulations.indices {
            var mark = freeInkArticulations[index]
            let sourceTouchesEdit = mark.sourceCoordinateSpace?.measureAnchors?.contains {
                measureIDs.contains($0.measureID)
            } == true || mark.sourceCoordinateSpace?.chordAnchors?.contains {
                measureIDs.contains($0.measureID)
            } == true
            let targetTouchesEdit = mark.measureID.map(measureIDs.contains) == true
                || {
                    guard case .chord(let chordID) = mark.attachment,
                          let owner = measureContainingChordEvent(id: chordID) else { return false }
                    return measureIDs.contains(owner.id)
                }()
            guard sourceTouchesEdit || targetTouchesEdit else { continue }
            if mark.sourcePagePoint == nil {
                mark.sourcePagePoint = legacySimpleArticulationRestorePoint(mark)
            }
            // Simple archives belong to paper, independently of a mark's
            // current chord. Retire stale geometric anchors only after a
            // usable paper restoration point has been retained.
            if mark.sourcePagePoint != nil, var source = mark.sourceCoordinateSpace {
                source.measureAnchors = nil
                source.chordAnchors = nil
                mark.sourceCoordinateSpace = source
            }
            freeInkArticulations[index] = mark
        }
    }

    private func legacySimpleArticulationRestorePoint(_ mark: FreeInkArticulation) -> FreeInkArticulationPagePoint? {
        #if canImport(UIKit) && canImport(PencilKit)
        guard let originalSpace = mark.sourceCoordinateSpace,
              let width = LeadSheetPageLayoutEngine.canvasWidth(forPageWritingWidth: CGFloat(originalSpace.width),
                layoutStyle: .simpleChordSheet),
              let archive = try? PKDrawing(data: mark.sourceInkData), !archive.strokes.isEmpty else { return nil }
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: self,
            pageSize: CGSize(width: width, height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight))
        let frame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        guard var destination = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: layout,
            relativeTo: frame) else { return nil }
        var source = originalSpace
        source.measureAnchors = source.measureAnchors?.map { anchor in
            var anchor = anchor
            anchor.staffFrame = nil
            return anchor
        }
        destination.measureAnchors = destination.measureAnchors?.map { anchor in
            var anchor = anchor
            anchor.staffFrame = nil
            return anchor
        }
        let restored: PKDrawing
        if let aligned = FreeInkArticulationSourceInk.restore(archive, source: source, destination: destination) {
            // A legacy record without an authored paper point retains its
            // existing pre-edit Restore Ink destination before that measure
            // can be split, merged or deleted.
            restored = aligned
        } else if source.measureAnchors?.isEmpty != false,
                  source.width == destination.width, source.height == destination.height {
            restored = archive
        } else { return nil }
        return FreeInkArticulationPlacement.pagePoint(at:
            CGPoint(x: restored.bounds.midX + frame.minX, y: restored.bounds.midY + frame.minY),
            pageLayout: layout)
        #else
        return nil
        #endif
    }

    private mutating func detachSimpleArticulations(chordIDs: Set<UUID>, measureIDs: Set<UUID>) {
        guard layoutStyle == .simpleChordSheet else { return }
        for index in freeInkArticulations.indices {
            var mark = freeInkArticulations[index]
            let removesTarget: Bool
            if case .chord(let id) = mark.attachment {
                removesTarget = chordIDs.contains(id)
            } else {
                removesTarget = mark.measureID.map(measureIDs.contains) == true
            }
            guard removesTarget else { continue }
            mark.pagePoint = mark.pagePoint ?? mark.sourcePagePoint
            mark.attachment = nil
            mark.measureID = nil
            mark.beatIndex = nil
            freeInkArticulations[index] = mark
        }
    }

    private mutating func reanchorSimpleArticulationsToExistingChords() {
        guard layoutStyle == .simpleChordSheet else { return }
        for index in freeInkArticulations.indices {
            guard case .chord(let id) = freeInkArticulations[index].attachment else { continue }
            if let owner = measureContainingChordEvent(id: id) {
                freeInkArticulations[index].measureID = owner.id
            } else {
                var mark = freeInkArticulations[index]
                mark.pagePoint = mark.pagePoint ?? mark.sourcePagePoint
                mark.attachment = nil
                mark.measureID = nil
                mark.beatIndex = nil
                freeInkArticulations[index] = mark
            }
        }
    }

    @discardableResult
    mutating func deleteMeasure(id measureID: UUID) -> Bool {
        guard let location = measureLocation(id: measureID),
              canDeleteMeasure(id: measureID) else {
            return false
        }

        if canClearFirstMeasureTrailingBarline(at: location) {
            systems[location.systemIndex].measures[location.measureIndex].barlineAfter = .single
            updatedAt = .now
            return true
        }

        removeMeasure(at: location)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func deleteMeasures(from startMeasureID: UUID, through endMeasureID: UUID) -> Bool {
        guard canDeleteMeasures(from: startMeasureID, through: endMeasureID),
              let deletionRange = deletionRange(from: startMeasureID, through: endMeasureID) else {
            return false
        }

        removeMeasures(in: deletionRange)
        updatedAt = .now
        return true
    }

    /// Only the printed edge changes. In particular this does not join measures
    /// or rebuild the system, even when the boundary has ink or a meter change.
    func canMakeBarlineSingle(measureID: UUID, edge: DoubleBarlineEdge) -> Bool {
        guard layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet,
              let location = measureLocation(id: measureID) else { return false }
        let row = systems[location.systemIndex].measures
        let i = location.measureIndex
        let measure = row[i]
        switch edge {
        case .leading:
            guard !roadmapObjects.contains(where: {
                $0.type == .repeatSpan && $0.startMeasureID == measureID
            }) else { return false }
            if usesPaperMeasureLayout {
                guard let paper = measure.paperLayout, paper.leadingBarline == .double else { return false }
                // The left measure owns a shared boundary.
                if i > 0, row[i - 1].authoringState == .committed,
                   let previous = row[i - 1].paperLayout, previous.rowIndex == paper.rowIndex,
                   abs(previous.endFraction - paper.startFraction) <= 0.0001 { return false }
                return true
            }
            return (measure.leadingBarlineOverride ?? (measure.index == 1 ? .double : .single)) == .double
        case .trailing:
            guard measure.authoringState == .committed, measure.barlineAfter == .double else { return false }
            let nextID = row.indices.contains(i + 1) ? row[i + 1].id : nil
            return !roadmapObjects.contains {
                $0.type == .repeatSpan && ($0.endMeasureID == measureID || $0.startMeasureID == nextID)
            }
        }
    }

    @discardableResult
    mutating func makeBarlineSingle(measureID: UUID, edge: DoubleBarlineEdge) -> Bool {
        guard canMakeBarlineSingle(measureID: measureID, edge: edge),
              let (row, i) = measureLocation(id: measureID) else { return false }
        switch edge {
        case .leading:
            if usesPaperMeasureLayout {
                systems[row].measures[i].paperLayout?.leadingBarline = .single
            } else {
                systems[row].measures[i].leadingBarlineOverride = .single
            }
        case .trailing:
            systems[row].measures[i].barlineAfter = .single
            // Paper measures store both sides of a shared boundary. Leave
            // independent opening bars across a gap or a row break alone.
            if usesPaperMeasureLayout, systems[row].measures.indices.contains(i + 1),
               let left = systems[row].measures[i].paperLayout,
               let right = systems[row].measures[i + 1].paperLayout, left.rowIndex == right.rowIndex,
               abs(left.endFraction - right.startFraction) <= 0.0001, right.leadingBarline == .double {
                systems[row].measures[i + 1].paperLayout?.leadingBarline = .single
            }
        }
        updatedAt = .now
        return true
    }

    func canDeleteCommittedSimpleChordBarline(after measureID: UUID) -> Bool {
        layoutStyle == .simpleChordSheet && canDeleteCommittedChordBarline(after: measureID)
    }

    func canDeleteCommittedChordBarline(after measureID: UUID) -> Bool {
        canJoinMeasure(after: measureID)
    }

    func canJoinMeasure(after measureID: UUID) -> Bool {
        guard layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet,
              let leftLocation = measureLocation(id: measureID) else {
            return false
        }

        let leftIndex = flattenedMeasureIndex(for: leftLocation)
        let flattenedMeasures = measures
        guard flattenedMeasures.indices.contains(leftIndex),
              flattenedMeasures.indices.contains(leftIndex + 1) else {
            return false
        }

        let leftMeasure = flattenedMeasures[leftIndex]
        let rightMeasure = flattenedMeasures[leftIndex + 1]
        if usesPaperMeasureLayout,
           leftMeasure.paperLayout?.rowIndex != rightMeasure.paperLayout?.rowIndex { return false }
        guard leftMeasure.authoringState == .committed,
              leftMeasure.barlineAfter == .single,
              keyChange(atStartOf: rightMeasure.id) == nil,
              effectiveMeter(for: leftMeasure) == effectiveMeter(for: rightMeasure),
              (layoutStyle == .simpleChordSheet || !hasFreeInkArticulations(in: [leftMeasure.id, rightMeasure.id])) else {
            return false
        }

        if layoutStyle == .rhythmSectionSheet,
           let rightLocation = measureLocation(id: rightMeasure.id),
           rightLocation.systemIndex != leftLocation.systemIndex {
            // Joining must not silently erase a user-authored row or page boundary.
            return false
        }

        guard layoutStyle == .rhythmSectionSheet else {
            return true
        }

        // A Rhythm measure currently has one meter-length timing map. Until the
        // model can represent a two-measure map inside one measure, refuse any
        // join that would have to discard or reinterpret rhythmic notation.
        let carriesUnsupportedRhythmContent: (Measure) -> Bool = { measure in
            measure.rhythmMap != nil
                || !measure.pitchedNoteEvents.isEmpty
                || measure.handwrittenRhythmicNotationData != nil
                || measure.handwrittenRhythmicNotationCoordinateSpace != nil
                || measure.chordEvents.contains { $0.mappedRhythmSlotIndex != nil }
        }
        let hasRightAnchoredFreehand = freehandSymbols.contains {
            $0.anchorMeasureID == rightMeasure.id
        }
        if let pageInk = pageHandwrittenNotationData, !pageInk.isEmpty {
            // Joining distinct sizing units can change the global automatic
            // staff width and reflow ink in unrelated measures. Only a pair
            // created by splitting one original sizing unit can undo that
            // boundary while page staff ink is retained. The cached policy
            // below still protects any handwriting owned by the pair itself.
            // Empty drawings normalize to nil in the authoring setter; unknown
            // nonempty legacy archives remain conservatively protected here.
            guard let groupID = leftMeasure.rhythmSectionSplitLayoutSource?.groupID,
                  rightMeasure.rhythmSectionSplitLayoutSource?.groupID == groupID else {
                return false
            }
        }
        return leftMeasure.beatGridPreset == rightMeasure.beatGridPreset
            && !carriesUnsupportedRhythmContent(leftMeasure)
            && !carriesUnsupportedRhythmContent(rightMeasure)
            && !hasRightAnchoredFreehand
            && !RhythmChordMeasureJoinInkPolicy.preventsJoin(
                drawingData: pageHandwrittenNotationData,
                sourceCoordinateSpace: pageHandwrittenNotationCoordinateSpace,
                measureIDs: [leftMeasure.id, rightMeasure.id])
    }

    @discardableResult
    mutating func deleteCommittedSimpleChordBarline(after measureID: UUID) -> Bool {
        guard layoutStyle == .simpleChordSheet else {
            return false
        }

        return joinMeasure(after: measureID)
    }

    @discardableResult
    mutating func deleteCommittedChordBarline(
        after measureID: UUID, sourceMeasureWidths: [UUID: Double] = [:]
    ) -> Bool {
        joinMeasure(after: measureID, sourceMeasureWidths: sourceMeasureWidths)
    }

    @discardableResult
    mutating func joinMeasure(after measureID: UUID, sourceMeasureWidths: [UUID: Double] = [:]) -> Bool {
        guard canJoinMeasure(after: measureID),
              let leftLocation = measureLocation(id: measureID) else {
            return false
        }

        var flattenedMeasures = measures
        let leftIndex = flattenedMeasureIndex(for: leftLocation)
        let rightIndex = leftIndex + 1
        guard flattenedMeasures.indices.contains(leftIndex),
              flattenedMeasures.indices.contains(rightIndex) else {
            return false
        }

        var leftMeasure = flattenedMeasures[leftIndex]
        let rightMeasure = flattenedMeasures[rightIndex]
        preserveSimpleArticulationSourcesBeforeEditing(measureIDs: [leftMeasure.id, rightMeasure.id])
        let weights = measureJoinWidths(left: leftMeasure, right: rightMeasure, source: sourceMeasureWidths)
        let leftWeight = weights.left
        let rightWeight = weights.right
        let totalWeight = max(0.0001, leftWeight + rightWeight)
        let leftScale = leftWeight / totalWeight
        let rightScale = rightWeight / totalWeight
        let mergedMeter = leftMeasure.resolvedMeter(defaultMeter: defaultMeter)

        func positionedForJoin(_ event: ChordEvent, fraction: Double) -> ChordEvent {
            // Joining chord-only measures changes their local onset, not the
            // archived handwriting, duration, tie, spelling or display intent.
            // A visual override is independent of its old musical insertion
            // slot and must follow the same piecewise measure transform.
            var positioned = event
            positioned.startPosition = simpleChordLanePrecisePosition(for: fraction, meter: mergedMeter)
            positioned.manualLaneFraction = clampedLaneFraction(fraction)
            positioned.mappedRhythmSlotIndex = nil
            positioned.anchorsToMeasureStart = false
            return positioned
        }
        func joinFraction(_ event: ChordEvent, scale: Double, offset: Double) -> ChordEvent {
            let fraction = simpleChordLaneFraction(for: event, meter: mergedMeter) * scale + offset
            var positioned = positionedForJoin(event, fraction: fraction)
            positioned.manualVisualLaneFraction = event.manualVisualLaneFraction.map {
                clampedLaneFraction($0 * scale + offset)
            }
            return positioned
        }
        let mergedChordEvents = (
            leftMeasure.chordEvents.map { event in
                joinFraction(event, scale: leftScale, offset: 0)
            } + rightMeasure.chordEvents.map { event in
                joinFraction(event, scale: rightScale, offset: leftScale)
            }
        )
            .enumerated()
            .sorted { lhs, rhs in
                let lhsFraction = simpleChordLaneFraction(for: lhs.element, meter: mergedMeter)
                let rhsFraction = simpleChordLaneFraction(for: rhs.element, meter: mergedMeter)
                if abs(lhsFraction - rhsFraction) > 0.0001 {
                    return lhsFraction < rhsFraction
                }

                return lhs.offset < rhs.offset
            }
            .map { $0.element }

        for cueTextIndex in cueTexts.indices {
            if let placement = cueTexts[cueTextIndex].horizontalPlacement {
                // Margin placement belongs to the surviving row. It keeps its
                // margin fraction while the existing reference anchor is joined.
                guard placement.region == .measure else { continue }
                if cueTexts[cueTextIndex].anchorMeasureID == leftMeasure.id {
                    cueTexts[cueTextIndex].horizontalPlacement = CueTextHorizontalPlacement(
                        region: .measure, fraction: placement.fraction * leftScale, wrapWidth: placement.wrapWidth)
                } else if cueTexts[cueTextIndex].anchorMeasureID == rightMeasure.id {
                    cueTexts[cueTextIndex].horizontalPlacement = CueTextHorizontalPlacement(
                        region: .measure, fraction: leftScale + placement.fraction * rightScale, wrapWidth: placement.wrapWidth)
                }
            }
            guard let beatFraction = cueTexts[cueTextIndex].beatFraction else {
                continue
            }

            if cueTexts[cueTextIndex].anchorMeasureID == leftMeasure.id {
                cueTexts[cueTextIndex].beatFraction = CueText.clampedBeatFraction(beatFraction * leftScale)
            } else if cueTexts[cueTextIndex].anchorMeasureID == rightMeasure.id {
                cueTexts[cueTextIndex].beatFraction = CueText.clampedBeatFraction(
                    leftScale + beatFraction * rightScale
                )
            }
        }

        for roadmapObjectIndex in roadmapObjects.indices {
            guard let horizontalOffset = roadmapObjects[roadmapObjectIndex].horizontalOffsetWithinMeasure else {
                continue
            }

            if roadmapObjects[roadmapObjectIndex].startMeasureID == leftMeasure.id {
                roadmapObjects[roadmapObjectIndex].horizontalOffsetWithinMeasure =
                    RoadmapObject.clampedHorizontalOffset(horizontalOffset * leftScale)
            } else if roadmapObjects[roadmapObjectIndex].startMeasureID == rightMeasure.id {
                roadmapObjects[roadmapObjectIndex].horizontalOffsetWithinMeasure =
                    RoadmapObject.clampedHorizontalOffset(leftScale + horizontalOffset * rightScale)
            }
        }

        leftMeasure.chordEvents = mergedChordEvents
        if leftMeasure.rhythmSectionSplitLayoutSource?.groupID != rightMeasure.rhythmSectionSplitLayoutSource?.groupID {
            // Joining distinct sizing units establishes a new single unit.
            // Joining siblings of one drawn subdivision restores that unit.
            leftMeasure.rhythmSectionSplitLayoutSource = nil
        }
        leftMeasure.barlineAfter = rightMeasure.barlineAfter
        if let leftPlacement = leftMeasure.paperLayout, let rightPlacement = rightMeasure.paperLayout,
           leftPlacement.rowIndex == rightPlacement.rowIndex {
            leftMeasure.paperLayout?.endFraction = rightPlacement.endFraction
            leftMeasure.paperLayout?.needsSystemFit = false
        }
        leftMeasure.authoringState = rightMeasure.authoringState == .open ? .open : .committed
        leftMeasure.cueTextIDs.append(contentsOf: rightMeasure.cueTextIDs.filter { !leftMeasure.cueTextIDs.contains($0) })
        leftMeasure.roadmapObjectIDs.append(contentsOf: rightMeasure.roadmapObjectIDs.filter {
            !leftMeasure.roadmapObjectIDs.contains($0)
        })
        if let fittedRowID = leftMeasure.rhythmFittedRowID,
           fittedRowID == rightMeasure.rhythmFittedRowID,
           let leftFittedWeight = leftMeasure.manualLayoutWidth,
           let rightFittedWeight = rightMeasure.manualLayoutWidth,
           leftFittedWeight.isFinite, leftFittedWeight > 0,
           rightFittedWeight.isFinite, rightFittedWeight > 0,
           (leftFittedWeight + rightFittedWeight).isFinite {
            // A fitted row stores relative widths. Keep its total weight
            // so joining a pair does not move the rest of the barlines.
            leftMeasure.manualLayoutWidth = leftFittedWeight + rightFittedWeight
        } else if leftMeasure.manualLayoutWidth != nil || rightMeasure.manualLayoutWidth != nil {
            leftMeasure.manualLayoutWidth = Double(
                Measure.clampedManualLayoutWidth(CGFloat(leftWeight + rightWeight))
            )
        }

        // The right measure's outer boundary becomes the merged measure's
        // outer boundary. Retain any following meter-change receipt there.
        for index in timeSignatureChanges.indices where timeSignatureChanges[index].afterMeasureID == rightMeasure.id {
            timeSignatureChanges[index].afterMeasureID = leftMeasure.id
        }
        reanchorAnnotations(from: rightMeasure.id, to: leftMeasure.id)
        if layoutStyle == .rhythmSectionSheet {
            // canJoinMeasure proved that no retained page strokes use these
            // source frames. Retire their empty registrations so a later
            // engraving change cannot retain the removed measure's identity.
            pageHandwrittenNotationCoordinateSpace?.measureAnchors?.removeAll {
                $0.measureID == leftMeasure.id || $0.measureID == rightMeasure.id
            }
            pageHandwrittenNotationCoordinateSpace?.chordAnchors?.removeAll {
                $0.measureID == leftMeasure.id || $0.measureID == rightMeasure.id
            }
        }
        flattenedMeasures[leftIndex] = leftMeasure
        flattenedMeasures.remove(at: rightIndex)
        rebuildSystems(using: flattenedMeasures)
        anchorLoneChordsToMeasureStart(in: [leftMeasure.id])
        reanchorSimpleArticulationsToExistingChords()
        updatedAt = .now
        return true
    }

    private func measureJoinWidths(
        left: Measure, right: Measure, source: [UUID: Double]
    ) -> (left: Double, right: Double) {
        func valid(_ value: Double?) -> Double? {
            guard let value, value.isFinite, value > 0 else { return nil }
            return value
        }
        if let lhs = valid(source[left.id]), let rhs = valid(source[right.id]) { return (lhs, rhs) }
        if let lhs = valid(left.manualLayoutWidth), let rhs = valid(right.manualLayoutWidth) { return (lhs, rhs) }
        if left.manualLayoutWidth == nil, right.manualLayoutWidth == nil { return (1, 1) }

        // Manual widths are points while an automatic measure's old fallback
        // was the unit weight 1. Resolve both sides in the same physical space
        // instead of collapsing the automatic side of a mixed-width pair.
        let width = LeadSheetFreeInkDocumentLayoutPolicy.savedCanvasWidth(for: self)
            ?? LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: self,
            pageSize: CGSize(width: width, height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight))
        let rendered = Dictionary(layout.systems.flatMap(\.measures).compactMap { measure -> (UUID, Double)? in
            guard let id = measure.sourceMeasureID else { return nil }
            return (id, Double(layoutStyle == .simpleChordSheet ? measure.frame.width : measure.staffFrame.width))
        }, uniquingKeysWith: { first, _ in first })
        if let lhs = valid(rendered[left.id]), let rhs = valid(rendered[right.id]) { return (lhs, rhs) }
        // Corrupt/unrenderable layout cannot justify a points-versus-unit
        // ratio. An equal pair is the non-collapsing last-resort default.
        return (1, 1)
    }

    @discardableResult
    mutating func splitSimpleChordMeasure(
        _ measureID: UUID,
        atFraction fraction: Double,
        barlineAfter: BarlineType = .single,
        normalizeSingleChordToMeasureStart: Bool = true
    ) -> UUID? {
        guard layoutStyle == .simpleChordSheet,
              let location = measureLocation(id: measureID) else {
            return nil
        }

        let flattenedIndex = flattenedMeasureIndex(for: location)
        var flattenedMeasures = measures
        guard flattenedMeasures.indices.contains(flattenedIndex) else {
            return nil
        }

        let originalMeasure = flattenedMeasures[flattenedIndex]
        guard originalMeasure.rhythmMap == nil else {
            return nil
        }
        preserveSimpleArticulationSourcesBeforeEditing(measureIDs: [originalMeasure.id])

        let splitFraction = min(max(fraction, 0.0001), 0.9999)
        let meter = originalMeasure.resolvedMeter(defaultMeter: defaultMeter)
        var leftMeasure = originalMeasure
        var rightMeasure = originalMeasure
        rightMeasure.id = UUID()
        rightMeasure.leadingBarlineOverride = nil
        rightMeasure.index = originalMeasure.index + 1
        rightMeasure.isExplicitlyAddedOpenMeasure = false
        rightMeasure.chordEvents = []
        rightMeasure.cueTextIDs = []
        rightMeasure.roadmapObjectIDs = []
        rightMeasure.handwrittenRhythmicNotationData = nil
        rightMeasure.handwrittenRhythmicNotationCoordinateSpace = nil

        leftMeasure.barlineAfter = barlineAfter
        splitPaperLayout(originalMeasure.paperLayout, fraction: splitFraction,
            barlineAfter: barlineAfter, left: &leftMeasure, right: &rightMeasure)
        if originalMeasure.authoringState == .open {
            leftMeasure.authoringState = .committed
            rightMeasure.authoringState = .open
        } else {
            leftMeasure.authoringState = .committed
            rightMeasure.authoringState = .committed
        }

        leftMeasure.chordEvents = []
        for event in originalMeasure.chordEvents {
            // Automatic rendering keeps a precise visual fraction independent
            // of its provisional musical insertion slot. A subsequently drawn
            // boundary follows the visible glyph, not that older beat slot.
            let sourceFraction = event.manualVisualLaneFraction.map(ChordEvent.clampedManualLaneFraction)
                ?? simpleChordLaneFraction(for: event, meter: meter)
            let localFraction = sourceFraction < splitFraction
                ? sourceFraction / splitFraction
                : (sourceFraction - splitFraction) / max(0.0001, 1 - splitFraction)
            let positioned: ChordEvent
            if event.manualVisualLaneFraction != nil {
                var visuallyPositioned = event
                visuallyPositioned.manualVisualLaneFraction = clampedLaneFraction(localFraction)
                positioned = visuallyPositioned
            } else {
                positioned = simpleChordLanePositionedChordEvent(event, at: localFraction, meter: meter)
            }
            if sourceFraction < splitFraction {
                leftMeasure.chordEvents.append(positioned)
            } else {
                rightMeasure.chordEvents.append(positioned)
            }
        }

        if let manualLayoutWidth = originalMeasure.manualLayoutWidth {
            leftMeasure.manualLayoutWidth = Double(max(1, CGFloat(manualLayoutWidth) * CGFloat(splitFraction)))
            rightMeasure.manualLayoutWidth = Double(max(1, CGFloat(manualLayoutWidth) * CGFloat(1 - splitFraction)))
        }

        redistributeExplicitCuePlacementsAcrossSplit(from: originalMeasure.id,
            fraction: splitFraction, left: &leftMeasure, right: &rightMeasure)

        // The following meter still begins after all of the original measure's
        // material. Move its existing receipt before rebuilding meter overrides
        // so the inserted right segment does not adopt the next meter early.
        for index in timeSignatureChanges.indices where timeSignatureChanges[index].afterMeasureID == originalMeasure.id {
            timeSignatureChanges[index].afterMeasureID = rightMeasure.id
        }
        flattenedMeasures[flattenedIndex] = leftMeasure
        flattenedMeasures.insert(rightMeasure, at: flattenedIndex + 1)
        rebuildSystems(using: flattenedMeasures)
        if normalizeSingleChordToMeasureStart {
            anchorLoneChordsToMeasureStart(in: [originalMeasure.id, rightMeasure.id])
        }
        extendRangeEndpointsAcrossSplit(from: originalMeasure.id, through: rightMeasure.id)
        reanchorSimpleArticulationsToExistingChords()
        if usesPaperMeasureLayout {
            splitPersistentInkAnchors(from: originalMeasure.id, through: rightMeasure.id,
                fraction: splitFraction, rightChordIDs: Set(rightMeasure.chordEvents.map(\.id)))
        }
        updatedAt = .now
        return rightMeasure.id
    }

    /// A range which ended after the original measure still covers all of its
    /// musical material after that measure becomes two segments. Point markers
    /// remain anchored to the original left segment.
    private mutating func extendRangeEndpointsAcrossSplit(from originalMeasureID: UUID, through rightMeasureID: UUID) {
        for index in roadmapObjects.indices where
            (roadmapObjects[index].type == .repeatSpan || roadmapObjects[index].type.isEnding)
                && roadmapObjects[index].endMeasureID == originalMeasureID
                && canPreserveRangeEndpointAcrossSplit(roadmapObjects[index]) {
            let id = roadmapObjects[index].id
            let startID = roadmapObjects[index].startMeasureID
            roadmapObjects[index].endMeasureID = rightMeasureID
            removeRoadmapObjectIDFromMeasures(id)
            attachRoadmapObject(id, to: startID)
            attachRoadmapObject(id, to: rightMeasureID)
        }
    }

    @discardableResult
    mutating func setPageHandwrittenNotationDrawing(
        _ drawingData: Data?,
        coordinateSpace: PersistentInkCoordinateSpace? = nil,
        assumesNormalizedPersistentInk: Bool = false
    ) -> Bool {
        let normalizedData = assumesNormalizedPersistentInk
            ? normalizedNonemptyPersistentInkData(drawingData)
            : normalizedPersistentInkDrawingData(drawingData)
        let savedSpace = LeadSheetFreeInkDocumentLayoutPolicy.savedPageCoordinateSpace(for: self)
        let requestedSpace = normalizedData == nil
            ? savedSpace ?? coordinateSpace : coordinateSpace ?? savedSpace
        let normalizedCoordinateSpace = LeadSheetFreeInkDocumentLayoutPolicy.retainedPageCoordinateSpace(
            requestedSpace, drawingData: normalizedData, legacyArticulations: freeInkArticulations)
        guard pageHandwrittenNotationData != normalizedData
            || pageHandwrittenNotationCoordinateSpace != normalizedCoordinateSpace else {
            return false
        }

        pageHandwrittenNotationData = normalizedData
        pageHandwrittenNotationCoordinateSpace = normalizedCoordinateSpace
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setPageHandwrittenHeaderDrawing(
        _ drawingData: Data?,
        coordinateSpace: PersistentInkCoordinateSpace? = nil,
        assumesNormalizedPersistentInk: Bool = false
    ) -> Bool {
        let normalizedData = assumesNormalizedPersistentInk
            ? normalizedNonemptyPersistentInkData(drawingData)
            : normalizedPersistentInkDrawingData(drawingData)
        let normalizedCoordinateSpace = persistentInkCoordinateSpace(coordinateSpace, for: normalizedData)
        guard pageHandwrittenHeaderData != normalizedData
            || pageHandwrittenHeaderCoordinateSpace != normalizedCoordinateSpace else {
            return false
        }

        pageHandwrittenHeaderData = normalizedData
        pageHandwrittenHeaderCoordinateSpace = normalizedCoordinateSpace
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setPageHandwrittenChordDrawing(
        _ drawingData: Data?,
        coordinateSpace: PersistentInkCoordinateSpace? = nil,
        assumesNormalizedPersistentInk: Bool = false
    ) -> Bool {
        let normalizedData = assumesNormalizedPersistentInk
            ? normalizedNonemptyPersistentInkData(drawingData)
            : normalizedPersistentInkDrawingData(drawingData)
        let normalizedCoordinateSpace = persistentInkCoordinateSpace(coordinateSpace, for: normalizedData)
        guard pageHandwrittenChordData != normalizedData
            || pageHandwrittenChordCoordinateSpace != normalizedCoordinateSpace else {
            return false
        }

        pageHandwrittenChordData = normalizedData
        pageHandwrittenChordCoordinateSpace = normalizedCoordinateSpace
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setMeasureHandwrittenRhythmicNotationDrawing(
        _ drawingData: Data?,
        coordinateSpace: PersistentInkCoordinateSpace? = nil,
        for measureID: UUID,
        assumesNormalizedPersistentInk: Bool = false
    ) -> Bool {
        guard let location = measureLocation(id: measureID) else {
            return false
        }

        let normalizedData = assumesNormalizedPersistentInk
            ? normalizedNonemptyPersistentInkData(drawingData)
            : normalizedPersistentInkDrawingData(drawingData)
        let normalizedCoordinateSpace = persistentInkCoordinateSpace(coordinateSpace, for: normalizedData)
        guard systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationData != normalizedData
            || systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationCoordinateSpace != normalizedCoordinateSpace else {
            return false
        }

        systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationData = normalizedData
        systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationCoordinateSpace = normalizedCoordinateSpace
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setMeasureRhythmMap(
        _ values: [RhythmValue]?,
        drawingData: Data? = nil,
        drawingCoordinateSpace: PersistentInkCoordinateSpace? = nil,
        tieOutSlotIndices: Set<Int> = [],
        for measureID: UUID
    ) -> Bool {
        guard let location = measureLocation(id: measureID) else {
            return false
        }

        let normalizedData = normalizedPersistentInkDrawingData(drawingData)
        let normalizedMap = values.map {
            MeasureRhythmMap(
                values: $0,
                drawingData: normalizedData,
                drawingCoordinateSpace: drawingCoordinateSpace,
                tieOutSlotIndices: tieOutSlotIndices
            )
        }
        guard systems[location.systemIndex].measures[location.measureIndex].rhythmMap != normalizedMap else {
            return false
        }

        systems[location.systemIndex].measures[location.measureIndex].rhythmMap = normalizedMap
        systems[location.systemIndex].measures[location.measureIndex]
            .clearInvalidRhythmSlotAssignments(defaultMeter: defaultMeter)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setLeadSheetPitchedNotes(
        _ notes: [LeadSheetPitchedNoteInput],
        for measureID: UUID
    ) -> Bool {
        guard !notes.isEmpty,
              notes.allSatisfy({ $0.rhythmValue.supportsPitchedLeadSheetNote }) else {
            return false
        }

        let values = notes.map(\.rhythmValue)
        let slotInputs = notes.enumerated().map { index, note in
            LeadSheetPitchedNoteSlotInput(
                rhythmSlotIndex: index,
                staffPosition: note.staffPosition,
                sourceInkData: note.sourceInkData
            )
        }
        return setLeadSheetRhythmMap(values, pitchedNotes: slotInputs, for: measureID)
    }

    @discardableResult
    mutating func setLeadSheetRhythmMap(
        _ values: [RhythmValue],
        pitchedNotes: [LeadSheetPitchedNoteSlotInput],
        tieOutSlotIndices: Set<Int> = [],
        for measureID: UUID
    ) -> Bool {
        guard layoutStyle == .leadSheet,
              !values.isEmpty,
              let location = measureLocation(id: measureID) else {
            return false
        }

        var measure = systems[location.systemIndex].measures[location.measureIndex]
        let meter = measure.resolvedMeter(defaultMeter: defaultMeter)
        let rhythmMap = MeasureRhythmMap(
            values: values,
            tieOutSlotIndices: tieOutSlotIndices
        )
        guard RhythmicNotationCompendium.accepts(values, in: meter),
              let slots = rhythmMap.resolvedSlots(for: meter) else {
            return false
        }
        let uniqueSlotIndices = Set(pitchedNotes.map(\.rhythmSlotIndex))
        let noteSlotIndices = Set(slots.indices.filter {
            slots[$0].duration.supportsPitchedLeadSheetNote
        })
        guard uniqueSlotIndices.count == pitchedNotes.count,
              uniqueSlotIndices == noteSlotIndices,
              pitchedNotes.allSatisfy({ input in
                slots.indices.contains(input.rhythmSlotIndex)
                    && slots[input.rhythmSlotIndex].duration.supportsPitchedLeadSheetNote
              }) else {
            return false
        }

        let pitchedNoteEvents = pitchedNotes
            .sorted { $0.rhythmSlotIndex < $1.rhythmSlotIndex }
            .map { note in
            LeadSheetPitchedNoteEvent(
                rhythmSlotIndex: note.rhythmSlotIndex,
                staffPosition: note.staffPosition,
                sourceInkData: normalizedPersistentInkDrawingData(note.sourceInkData)
            )
        }
        guard measure.rhythmMap != rhythmMap || measure.pitchedNoteEvents != pitchedNoteEvents else {
            return false
        }

        measure.rhythmMap = rhythmMap
        measure.pitchedNoteEvents = pitchedNoteEvents
        measure.handwrittenRhythmicNotationData = nil
        measure.handwrittenRhythmicNotationCoordinateSpace = nil
        measure.clearInvalidRhythmSlotAssignments(defaultMeter: defaultMeter)
        systems[location.systemIndex].measures[location.measureIndex] = measure
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func replaceMeasureRhythmValue(
        _ rhythmValue: RhythmValue,
        at noteIndex: Int,
        in measureID: UUID
    ) -> MeasureRhythmReplacementResult {
        guard RhythmValue.singularEditPalette.contains(rhythmValue) else {
            return .unsupportedRhythmValue
        }

        guard let location = measureLocation(id: measureID) else {
            return .missingMeasure
        }

        var measure = systems[location.systemIndex].measures[location.measureIndex]
        guard var values = measure.rhythmMap?.values else {
            return .missingRhythmMap
        }

        guard values.indices.contains(noteIndex) else {
            return .invalidNoteIndex
        }

        values[noteIndex] = rhythmValue
        let validTieOutSlotIndices = measure.rhythmMap?.tieOutSlotIndices.filter { index in
            values.indices.contains(index)
                && values.indices.contains(index + 1)
                && values[index].supportsPitchedLeadSheetNote
                && values[index + 1].supportsPitchedLeadSheetNote
        } ?? []
        let replacementMap = MeasureRhythmMap(
            values: values,
            tieOutSlotIndices: Set(validTieOutSlotIndices)
        )
        let meter = measure.resolvedMeter(defaultMeter: defaultMeter)
        let replacementStatus = replacementMap.status(for: meter)

        guard case .exact = replacementStatus else {
            return .invalidMeterFit(replacementStatus)
        }

        guard replacementMap.resolvedSlots(for: meter) != nil else {
            return .invalidMeterFit(.invalidSubdivision)
        }

        guard measure.rhythmMap != replacementMap else {
            return .unchanged
        }

        measure.rhythmMap = replacementMap
        measure.clearInvalidRhythmSlotAssignments(defaultMeter: defaultMeter)
        systems[location.systemIndex].measures[location.measureIndex] = measure
        updatedAt = .now
        return .applied
    }

    @discardableResult
    mutating func appendRecognizedChord(
        _ symbol: ChordSymbol,
        rawInput: String?,
        to measureID: UUID,
        atFraction fraction: Double?,
        sourceInkData: Data? = nil,
        sourceCandidateSignature: [String] = [],
        sourceRecognitionPipelineVersion: String? = nil,
        spellingIntent: ChordSpellingIntent? = nil
    ) -> Bool {
        appendRecognizedChordEvent(
            symbol,
            rawInput: rawInput,
            to: measureID,
            atFraction: fraction,
            sourceInkData: sourceInkData,
            sourceCandidateSignature: sourceCandidateSignature,
            sourceRecognitionPipelineVersion: sourceRecognitionPipelineVersion,
            spellingIntent: spellingIntent
        ) != nil
    }

    @discardableResult
    mutating func appendRecognizedChordEvent(
        _ symbol: ChordSymbol,
        rawInput: String?,
        to measureID: UUID,
        atFraction fraction: Double?,
        sourceInkData: Data? = nil,
        sourceCandidateSignature: [String] = [],
        sourceRecognitionPipelineVersion: String? = nil,
        spellingIntent: ChordSpellingIntent? = nil
    ) -> UUID? {
        guard let location = measureLocation(id: measureID) else {
            return nil
        }

        var measure = systems[location.systemIndex].measures[location.measureIndex]
        let resolvedSpellingIntent = spellingIntent ?? .automatic
        let anchorsToMeasureStart = layoutStyle == .rhythmSectionSheet && measure.chordEvents.isEmpty
        let suggestion = anchorsToMeasureStart
            ? measure.suggestedChordInsertionAtMeasureStart(defaultMeter: defaultMeter)
            : chordInsertionSuggestion(for: measure, atFraction: fraction, excluding: nil, mode: .append)
        let resolvedRecognitionPipelineVersion = sourceRecognitionPipelineVersion
            ?? (sourceInkData == nil ? nil : ChordInkRecognitionPipelineIdentity.version)
        let chordEventID = measure.appendChordEvent(
            symbol: symbol,
            spellingIntent: resolvedSpellingIntent,
            rawInput: rawInput,
            suggestion: suggestion,
            anchorsToMeasureStart: anchorsToMeasureStart,
            sourceInkData: sourceInkData,
            sourceCandidateSignature: sourceCandidateSignature,
            sourceRecognitionPipelineVersion: resolvedRecognitionPipelineVersion
        )
        if resolvedSpellingIntent == .explicit,
           let eventIndex = measure.chordEvents.firstIndex(where: { $0.id == chordEventID }) {
            measure.chordEvents[eventIndex].spellingOverrideKey = effectiveKey(forMeasureID: measureID)
        }
        systems[location.systemIndex].measures[location.measureIndex] = measure
        updatedAt = .now
        return chordEventID
    }

    @discardableResult
    mutating func commitRecognizedChordInk(
        _ symbol: ChordSymbol,
        rawInput: String?,
        to measureID: UUID,
        atFraction fraction: Double?,
        sourceInkData: Data,
        sourceCandidateSignature: [String] = [],
        sourceRecognitionPipelineVersion: String? = nil,
        spellingIntent: ChordSpellingIntent? = nil
    ) -> UUID? {
        guard let chordEventID = appendRecognizedChordEvent(
            symbol,
            rawInput: rawInput,
            to: measureID,
            atFraction: fraction,
            sourceInkData: sourceInkData,
            sourceCandidateSignature: sourceCandidateSignature,
            sourceRecognitionPipelineVersion: sourceRecognitionPipelineVersion,
            spellingIntent: spellingIntent
        ) else {
            return nil
        }

        _ = setPageHandwrittenChordDrawing(nil)
        return chordEventID
    }

    @discardableResult
    mutating func replaceDisplayedChordEvent(
        _ chordEventID: UUID,
        with symbol: ChordSymbol,
        rawInput: String?,
        spellingIntent: ChordSpellingIntent = .explicit
    ) -> Bool {
        guard let location = chordEventLocation(id: chordEventID) else { return false }
        let measureID = systems[location.systemIndex].measures[location.measureIndex].id
        let concertKey = effectiveKey(forMeasureID: measureID)
        let displayedKey = concertKey.transposed(for: defaultTranspositionView)
        let semitones = defaultTranspositionView.semitoneOffsetFromConcert + chordTranspositionSemitones
        let concertSymbol = symbol.transposedForChartDisplay(by: -semitones,
            from: displayedKey, to: concertKey, preservingSpelling: true)
        return replaceChordEvent(chordEventID, with: concertSymbol,
            rawInput: semitones == 0 ? rawInput : concertSymbol.displayText,
            spellingIntent: spellingIntent)
    }

    @discardableResult
    mutating func replaceChordEvent(
        _ chordEventID: UUID,
        with symbol: ChordSymbol,
        rawInput: String?,
        spellingIntent: ChordSpellingIntent = .explicit
    ) -> Bool {
        guard let location = chordEventLocation(id: chordEventID) else {
            return false
        }

        let overrideKey = spellingIntent == .explicit
            ? effectiveKey(forMeasureID: systems[location.systemIndex].measures[location.measureIndex].id) : nil
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .symbol = symbol
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .spellingIntent = spellingIntent
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .spellingOverrideSource = spellingIntent == .explicit ? .userSelection : nil
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .spellingOverrideKey = overrideKey
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .rawInput = rawInput
        updatedAt = .now
        return true
    }

    func chordEvent(id chordEventID: UUID) -> ChordEvent? {
        chordEventLocation(id: chordEventID).map {
            systems[$0.systemIndex].measures[$0.measureIndex].chordEvents[$0.chordIndex]
        }
    }

    func measureContainingChordEvent(id chordEventID: UUID) -> Measure? {
        chordEventLocation(id: chordEventID).map {
            systems[$0.systemIndex].measures[$0.measureIndex]
        }
    }

    @discardableResult
    mutating func setChordEventManualDisplayWidth(_ width: Double?, for chordEventID: UUID) -> Double? {
        guard let location = chordEventLocation(id: chordEventID) else {
            return nil
        }

        let normalizedWidth = width.map(ChordEvent.clampedManualDisplayWidth)
        guard systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayWidth != normalizedWidth else {
            return normalizedWidth
        }

        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayWidth = normalizedWidth
        updatedAt = .now
        return normalizedWidth
    }

    @discardableResult
    mutating func setChordEventManualDisplayScale(_ scale: Double?, for chordEventID: UUID) -> Double? {
        guard let location = chordEventLocation(id: chordEventID) else {
            return nil
        }

        let normalizedScale = scale.map(ChordEvent.clampedManualDisplayScale)
        let chord = systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
        guard chord.manualDisplayScale != normalizedScale || chord.manualDisplayWidth != nil else {
            return normalizedScale
        }

        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayScale = normalizedScale
        // Reading an old chart never migrates its authored width. Only a new
        // explicit size edit (including reset to the default) replaces it.
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayWidth = nil
        updatedAt = .now
        return normalizedScale
    }

    @discardableResult
    mutating func setChordEventManualHorizontalScale(_ scale: Double?, for chordEventID: UUID) -> Double? {
        guard let location = chordEventLocation(id: chordEventID) else {
            return nil
        }

        let normalizedScale = scale.map(ChordEvent.clampedManualHorizontalScale)
        let chord = systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
        guard chord.manualHorizontalScale != normalizedScale
                || chord.manualDisplayWidth != nil
                || chord.manualDisplayScale != nil else {
            return normalizedScale
        }

        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualHorizontalScale = normalizedScale
        // Do not migrate persisted sizing while reading a chart. A deliberate
        // width edit (including reset) alone replaces the older sizing choices.
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayWidth = nil
        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualDisplayScale = nil
        updatedAt = .now
        return normalizedScale
    }

    @discardableResult
    mutating func setChordEventManualLaneFraction(_ fraction: Double?, for chordEventID: UUID) -> Double? {
        guard let location = chordEventLocation(id: chordEventID) else {
            return nil
        }

        let normalizedFraction = fraction.map(ChordEvent.clampedManualLaneFraction)
        guard systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualLaneFraction != normalizedFraction else {
            return normalizedFraction
        }

        systems[location.systemIndex]
            .measures[location.measureIndex]
            .chordEvents[location.chordIndex]
            .manualLaneFraction = normalizedFraction
        updatedAt = .now
        return normalizedFraction
    }

    @discardableResult
    mutating func deleteChordEvent(_ chordEventID: UUID) -> Bool {
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                guard let chordIndex = systems[systemIndex].measures[measureIndex].chordEvents.firstIndex(where: { $0.id == chordEventID }) else {
                    continue
                }

                preserveSimpleArticulationSourcesBeforeEditing(measureIDs: [systems[systemIndex].measures[measureIndex].id])
                detachSimpleArticulations(chordIDs: [chordEventID], measureIDs: [])
                systems[systemIndex].measures[measureIndex].chordEvents.remove(at: chordIndex)
                updatedAt = .now
                return true
            }
        }

        return false
    }

    @discardableResult
    mutating func moveChordEvent(
        _ chordEventID: UUID,
        to targetMeasureID: UUID,
        atFraction fraction: Double?
    ) -> Bool {
        guard let sourceLocation = chordEventLocation(id: chordEventID),
              let targetLocation = measureLocation(id: targetMeasureID) else {
            return false
        }

        var chordEvent = systems[sourceLocation.systemIndex]
            .measures[sourceLocation.measureIndex]
            .chordEvents[sourceLocation.chordIndex]
        chordEvent.manualVisualLaneFraction = nil
        chordEvent.manualVisualAllowsLeadingInset = nil

        if sourceLocation.systemIndex == targetLocation.systemIndex,
           sourceLocation.measureIndex == targetLocation.measureIndex {
            var measure = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
            let suggestion = chordInsertionSuggestion(
                for: measure,
                atFraction: fraction,
                excluding: chordEventID,
                mode: .move
            )
            chordEvent.apply(suggestion: suggestion)
            measure.chordEvents[sourceLocation.chordIndex] = chordEvent
            systems[targetLocation.systemIndex].measures[targetLocation.measureIndex] = measure
            updatedAt = .now
            return true
        }

        systems[sourceLocation.systemIndex]
            .measures[sourceLocation.measureIndex]
            .chordEvents
            .remove(at: sourceLocation.chordIndex)

        var targetMeasure = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
        let suggestion = chordInsertionSuggestion(
            for: targetMeasure,
            atFraction: fraction,
            excluding: nil,
            mode: .move
        )
        chordEvent.apply(suggestion: suggestion)
        targetMeasure.chordEvents.append(chordEvent)
        systems[targetLocation.systemIndex].measures[targetLocation.measureIndex] = targetMeasure
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func moveChordEventInCommittedChordLane(
        _ chordEventID: UUID,
        to targetMeasureID: UUID,
        atFraction fraction: Double?,
        visualFraction: Double? = nil,
        preserveMusicalPlacement: Bool = false,
        allowsLeadingVisualInset: Bool? = nil
    ) -> Bool {
        guard let visualSourceLocation = chordEventLocation(id: chordEventID),
              let visualTargetLocation = measureLocation(id: targetMeasureID) else { return false }
        let normalizedVisualFraction = visualFraction.map(ChordEvent.clampedManualLaneFraction)
        let leadingInsetIntent = allowsLeadingVisualInset
            ?? (systems[visualSourceLocation.systemIndex].measures[visualSourceLocation.measureIndex]
                .chordEvents[visualSourceLocation.chordIndex].manualVisualAllowsLeadingInset == true)
        let normalizedLeadingInsetIntent: Bool? = normalizedVisualFraction != nil && leadingInsetIntent ? true : nil
        if preserveMusicalPlacement,
           visualSourceLocation.systemIndex == visualTargetLocation.systemIndex,
           visualSourceLocation.measureIndex == visualTargetLocation.measureIndex {
            guard let normalizedVisualFraction else { return false }
            systems[visualSourceLocation.systemIndex]
                .measures[visualSourceLocation.measureIndex]
                .chordEvents[visualSourceLocation.chordIndex]
                .manualVisualLaneFraction = normalizedVisualFraction
            systems[visualSourceLocation.systemIndex]
                .measures[visualSourceLocation.measureIndex]
                .chordEvents[visualSourceLocation.chordIndex]
                .manualVisualAllowsLeadingInset = normalizedLeadingInsetIntent
            updatedAt = .now
            return true
        }
        // Musical moves clear any previous override, then attach the exact
        // visual result only when the caller explicitly supplies one.
        defer {
            if let movedLocation = chordEventLocation(id: chordEventID) {
                systems[movedLocation.systemIndex]
                    .measures[movedLocation.measureIndex]
                    .chordEvents[movedLocation.chordIndex]
                    .manualVisualLaneFraction = normalizedVisualFraction
                systems[movedLocation.systemIndex]
                    .measures[movedLocation.measureIndex]
                    .chordEvents[movedLocation.chordIndex]
                    .manualVisualAllowsLeadingInset = normalizedLeadingInsetIntent
            }
        }
        guard layoutStyle == .simpleChordSheet,
              let sourceLocation = chordEventLocation(id: chordEventID),
              let targetLocation = measureLocation(id: targetMeasureID),
              systems[targetLocation.systemIndex].measures[targetLocation.measureIndex].rhythmMap == nil else {
            return moveChordEvent(chordEventID, to: targetMeasureID, atFraction: fraction)
        }

        let targetMeter = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
            .resolvedMeter(defaultMeter: defaultMeter)
        var movedChord = systems[sourceLocation.systemIndex]
            .measures[sourceLocation.measureIndex]
            .chordEvents[sourceLocation.chordIndex]
        let targetFraction = clampedLaneFraction(
            fraction ?? simpleChordLaneFraction(for: movedChord, meter: targetMeter)
        )

        if sourceLocation.systemIndex == targetLocation.systemIndex,
           sourceLocation.measureIndex == targetLocation.measureIndex {
            var measure = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
            measure.chordEvents.remove(at: sourceLocation.chordIndex)
            measure.chordEvents = simpleChordLaneOrderedChordEvents(
                existingEvents: measure.chordEvents,
                movedEvent: movedChord,
                movedFraction: targetFraction,
                meter: targetMeter
            )
            systems[targetLocation.systemIndex].measures[targetLocation.measureIndex] = measure
            updatedAt = .now
            return true
        }

        systems[sourceLocation.systemIndex]
            .measures[sourceLocation.measureIndex]
            .chordEvents
            .remove(at: sourceLocation.chordIndex)

        movedChord.mappedRhythmSlotIndex = nil
        var targetMeasure = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
        targetMeasure.chordEvents = simpleChordLaneOrderedChordEvents(
            existingEvents: targetMeasure.chordEvents,
            movedEvent: movedChord,
            movedFraction: targetFraction,
            meter: targetMeter
        )
        systems[targetLocation.systemIndex].measures[targetLocation.measureIndex] = targetMeasure
        updatedAt = .now
        return true
    }

    private struct SimpleChordLaneOrderingEntry {
        var event: ChordEvent
        var fraction: Double
        var originalIndex: Int
        var isMovedEvent: Bool
    }

    private static let simpleChordLaneEdgeInsertionTolerance = 0.035

    private func simpleChordLaneOrderedChordEvents(
        existingEvents: [ChordEvent],
        movedEvent: ChordEvent,
        movedFraction: Double,
        meter: Meter
    ) -> [ChordEvent] {
        let positionedMovedEvent = simpleChordLanePositionedChordEvent(
            movedEvent,
            at: movedFraction,
            meter: meter
        )

        let entries = (
            existingEvents.enumerated().map { index, event in
                SimpleChordLaneOrderingEntry(
                    event: event,
                    fraction: simpleChordLaneFraction(for: event, meter: meter),
                    originalIndex: index,
                    isMovedEvent: false
                )
            } + [
                SimpleChordLaneOrderingEntry(
                    event: positionedMovedEvent,
                    fraction: movedFraction,
                    originalIndex: existingEvents.count,
                    isMovedEvent: true
                )
            ]
        )
            .sorted { lhs, rhs in
                if lhs.isMovedEvent != rhs.isMovedEvent {
                    if movedFraction <= Self.simpleChordLaneEdgeInsertionTolerance,
                       lhs.fraction <= Self.simpleChordLaneEdgeInsertionTolerance
                            || rhs.fraction <= Self.simpleChordLaneEdgeInsertionTolerance {
                        return lhs.isMovedEvent
                    }

                    if movedFraction >= 1 - Self.simpleChordLaneEdgeInsertionTolerance,
                       lhs.fraction >= 1 - Self.simpleChordLaneEdgeInsertionTolerance
                            || rhs.fraction >= 1 - Self.simpleChordLaneEdgeInsertionTolerance {
                        return !lhs.isMovedEvent
                    }
                }

                if abs(lhs.fraction - rhs.fraction) > 0.0001 {
                    return lhs.fraction < rhs.fraction
                }

                if lhs.isMovedEvent != rhs.isMovedEvent {
                    return !lhs.isMovedEvent
                }

                return lhs.originalIndex < rhs.originalIndex
            }

        return entries.map(\.event)
    }

    private func simpleChordLanePositionedChordEvent(
        _ event: ChordEvent,
        at fraction: Double,
        meter: Meter
    ) -> ChordEvent {
        let normalizedFraction = clampedLaneFraction(fraction)
        var event = event
        event.apply(
            suggestion: MeasureChordInsertionSuggestion(
                startPosition: simpleChordLanePrecisePosition(for: normalizedFraction, meter: meter),
                duration: .quarter,
                mappedRhythmSlotIndex: nil
            )
        )
        event.manualLaneFraction = normalizedFraction
        return event
    }

    private func simpleChordLanePrecisePosition(for fraction: Double, meter: Meter) -> BeatPosition {
        let beatCount = max(1, meter.numerator)
        let subdivisionsPerBeat = 64
        let slotCount = beatCount * subdivisionsPerBeat
        let slot = min(
            max(0, Int((clampedLaneFraction(fraction) * Double(slotCount)).rounded())),
            slotCount - 1
        )
        return BeatPosition(
            beat: min(beatCount, slot / subdivisionsPerBeat + 1),
            subdivision: slot % subdivisionsPerBeat,
            subdivisionsPerBeat: subdivisionsPerBeat
        )
    }

    private func simpleChordLaneFraction(for event: ChordEvent, meter: Meter) -> Double {
        if let manualLaneFraction = event.manualLaneFraction {
            return ChordEvent.clampedManualLaneFraction(manualLaneFraction)
        }

        guard let startOffset = event.startPosition.startOffset(in: meter),
              meter.measureLengthInWholeNotes > 0 else {
            return 0
        }

        return clampedLaneFraction(startOffset / meter.measureLengthInWholeNotes)
    }

    private func clampedLaneFraction(_ fraction: Double?) -> Double {
        guard let fraction,
              fraction.isFinite else {
            return 0
        }

        return min(max(fraction, 0), 0.9999)
    }

    private enum ChordInsertionMode: Equatable {
        case append
        case move
    }

    private func chordInsertionSuggestion(
        for measure: Measure,
        atFraction fraction: Double?,
        excluding chordEventID: UUID?,
        mode: ChordInsertionMode
    ) -> MeasureChordInsertionSuggestion {
        guard layoutStyle == .simpleChordSheet,
              measure.rhythmMap == nil,
              mode == .append else {
            return measure.suggestedChordInsertion(
                atFraction: fraction,
                defaultMeter: defaultMeter,
                excluding: chordEventID
            )
        }

        return simpleChordSheetAutomaticChordInsertionSuggestion(
            for: measure,
            atFraction: fraction,
            excluding: chordEventID
        )
    }

    private func simpleChordSheetAutomaticChordInsertionSuggestion(
        for measure: Measure,
        atFraction fraction: Double?,
        excluding chordEventID: UUID?
    ) -> MeasureChordInsertionSuggestion {
        let meter = measure.resolvedMeter(defaultMeter: defaultMeter)
        let beatCount = max(1, meter.numerator)
        let occupiedBeats = Set<Int>(
            measure.chordEvents.compactMap { event in
                guard event.id != chordEventID else {
                    return nil
                }

                return event.startPosition.beat
            }
        )
        let availableBeats = (1...beatCount).filter { !occupiedBeats.contains($0) }
        let preferredBeatOrder = simpleChordSheetPreferredBeatOrder(for: meter)

        guard !occupiedBeats.isEmpty else {
            return simpleChordSheetChordInsertionSuggestion(onBeat: 1)
        }

        if let fraction,
           let locationBeat = simpleChordSheetLocationBeat(for: fraction, meter: meter) {
            if !occupiedBeats.contains(locationBeat) {
                return simpleChordSheetChordInsertionSuggestion(onBeat: locationBeat)
            }

            if occupiedBeats == [1],
               let midpointBeat = preferredBeatOrder.dropFirst().first(where: { !occupiedBeats.contains($0) }) {
                return simpleChordSheetChordInsertionSuggestion(onBeat: midpointBeat)
            }

            let writesAfterOccupiedBeat = fraction >= simpleChordSheetAttackFraction(
                forBeat: locationBeat,
                meter: meter
            )
            let directionalBeats = writesAfterOccupiedBeat
                ? availableBeats.filter { $0 > locationBeat }
                : Array(availableBeats.filter { $0 < locationBeat }.reversed())

            if let directionalBeat = directionalBeats.first {
                return simpleChordSheetChordInsertionSuggestion(onBeat: directionalBeat)
            }

            if let nearestBeat = availableBeats.min(by: { lhs, rhs in
                abs(lhs - locationBeat) < abs(rhs - locationBeat)
            }) {
                return simpleChordSheetChordInsertionSuggestion(onBeat: nearestBeat)
            }
        }

        let preferredBeat = simpleChordSheetPreferredBeatOrder(for: meter)
            .first { !occupiedBeats.contains($0) }
            ?? 1

        return simpleChordSheetChordInsertionSuggestion(onBeat: preferredBeat)
    }

    private func simpleChordSheetChordInsertionSuggestion(onBeat beat: Int) -> MeasureChordInsertionSuggestion {
        MeasureChordInsertionSuggestion(
            startPosition: BeatPosition(beat: beat, subdivision: 0, subdivisionsPerBeat: 1),
            duration: .quarter,
            mappedRhythmSlotIndex: nil
        )
    }

    private func simpleChordSheetLocationBeat(for fraction: Double, meter: Meter) -> Int? {
        let beatCount = max(1, meter.numerator)
        guard beatCount > 0 else {
            return nil
        }

        let clampedFraction = min(max(fraction, 0), 0.9999)
        let rawBeatIndex = Int((clampedFraction * Double(beatCount)).rounded())
        return min(max(0, rawBeatIndex), beatCount - 1) + 1
    }

    private func simpleChordSheetAttackFraction(forBeat beat: Int, meter: Meter) -> Double {
        let beatCount = max(1, meter.numerator)
        return Double(min(max(1, beat), beatCount) - 1) / Double(beatCount)
    }

    private func simpleChordSheetPreferredBeatOrder(for meter: Meter) -> [Int] {
        let beatCount = max(1, meter.numerator)
        let midpointBeat = min(beatCount, max(1, beatCount / 2 + 1))
        var orderedBeats = [1]
        if midpointBeat != 1 {
            orderedBeats.append(midpointBeat)
        }

        orderedBeats.append(
            contentsOf: (1...beatCount).filter { beat in
                !orderedBeats.contains(beat)
            }
        )
        return orderedBeats
    }

    @discardableResult
    mutating func clearMeasureRhythmicNotation(
        for measureID: UUID,
        clearRhythmMap: Bool
    ) -> Bool {
        guard let location = measureLocation(id: measureID) else {
            return false
        }

        var didChange = false
        if systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationData != nil
            || systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationCoordinateSpace != nil {
            systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationData = nil
            systems[location.systemIndex].measures[location.measureIndex].handwrittenRhythmicNotationCoordinateSpace = nil
            didChange = true
        }

        if clearRhythmMap,
           systems[location.systemIndex].measures[location.measureIndex].rhythmMap != nil {
            systems[location.systemIndex].measures[location.measureIndex].rhythmMap = nil
            systems[location.systemIndex].measures[location.measureIndex]
                .clearInvalidRhythmSlotAssignments(defaultMeter: defaultMeter)
            didChange = true
        }

        if didChange {
            updatedAt = .now
        }

        return didChange
    }

    @discardableResult
    mutating func commitOpenMeasure(
        barlineAfter: BarlineType? = nil,
        normalizeSingleChordToMeasureStart: Bool = true,
        explicitlyAddsNextMeasure: Bool = false
    ) -> UUID? {
        guard let location = openMeasureLocation() else {
            return nil
        }

        let closingMeasureID = systems[location.systemIndex].measures[location.measureIndex].id
        preserveSimpleArticulationSourcesBeforeEditing(measureIDs: [closingMeasureID])
        systems[location.systemIndex].measures[location.measureIndex].authoringState = .committed
        if let barlineAfter {
            systems[location.systemIndex].measures[location.measureIndex].barlineAfter = barlineAfter
        }
        var newMeasure = Self.makeMeasure(
            index: measures.count + 1,
            authoringState: .open,
            beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
        )
        newMeasure.isExplicitlyAddedOpenMeasure = explicitlyAddsNextMeasure
        insertPreparedMeasure(newMeasure, after: location)
        if normalizeSingleChordToMeasureStart {
            anchorLoneChordsToMeasureStart(in: [closingMeasureID])
        }
        updatedAt = .now
        return newMeasure.id
    }

    @discardableResult
    mutating func splitCommittedRhythmSectionMeasure(
        _ measureID: UUID,
        atFraction fraction: Double,
        barlineAfter: BarlineType = .single,
        visualChordFractions: [UUID: Double] = [:],
        sourceWidth: Double? = nil,
        musicalSplitFraction: Double? = nil,
        normalizeSingleChordToMeasureStart: Bool = true
    ) -> UUID? {
        guard layoutStyle == .rhythmSectionSheet,
              fraction.isFinite, fraction > 0, fraction < 1,
              let location = measureLocation(id: measureID) else { return nil }
        let flattenedIndex = flattenedMeasureIndex(for: location)
        var flattenedMeasures = measures
        let original = flattenedMeasures[flattenedIndex]
        // A visual divider must never duplicate a full-measure rhythm map or
        // silently reinterpret notation whose timing cannot be partitioned.
        guard original.authoringState == .committed,
              original.handwrittenRhythmicNotationData == nil,
              original.handwrittenRhythmicNotationCoordinateSpace == nil else { return nil }

        let meter = original.resolvedMeter(defaultMeter: defaultMeter)
        var rhythmSplitIndex: Int?
        var originalSlots = [MeasureRhythmSlot]()
        var chordSlotIndices = [UUID: Int]()
        var leftRhythmMap: MeasureRhythmMap?
        var rightRhythmMap: MeasureRhythmMap?
        if let map = original.rhythmMap {
            let timingFraction = musicalSplitFraction ?? fraction
            guard timingFraction.isFinite, timingFraction > 0, timingFraction < 1 else { return nil }
            let onsetTolerance = sourceWidth.flatMap { $0.isFinite && $0 > 0 ? 9 / $0 : nil } ?? 0.0001
            guard map.drawingData == nil, map.drawingCoordinateSpace == nil,
                  !map.values.contains(.measureRepeat), !map.values.contains(.tiedContinuation),
                  let slots = map.resolvedSlots(for: meter),
                  let split = slots.filter({ $0.index > 0 }).min(by: {
                      let lhs = $0.startPosition.startOffset(in: meter) ?? .infinity
                      let rhs = $1.startPosition.startOffset(in: meter) ?? .infinity
                      return abs(lhs / meter.measureLengthInWholeNotes - timingFraction)
                          < abs(rhs / meter.measureLengthInWholeNotes - timingFraction)
                  }), let splitOffset = split.startPosition.startOffset(in: meter),
                  abs(splitOffset / meter.measureLengthInWholeNotes - timingFraction) <= onsetTolerance,
                  !map.tieOutSlotIndices.contains(split.index - 1),
                  map.tieOutSlotIndices.allSatisfy({ $0 >= 0 && $0 < slots.count - 1 }),
                  original.pitchedNoteEvents.allSatisfy({ slots.indices.contains($0.rhythmSlotIndex) })
            else { return nil }
            let placements = original.renderedChordPlacements(defaultMeter: defaultMeter)
            for placement in placements {
                guard let slot = placement.resolvedRhythmSlotIndex,
                      slots.indices.contains(slot),
                      placement.chordEvent.mappedRhythmSlotIndex.map({ $0 == slot }) ?? true
                else { return nil }
                chordSlotIndices[placement.id] = slot
            }
            func paddedMap(_ values: [RhythmValue], ties: Set<Int>) -> MeasureRhythmMap? {
                var padded = values
                let length = values.reduce(0) { $0 + $1.wholeNoteLength(in: meter) }
                let remainder = (meter.measureLengthInWholeNotes - length) * 16
                guard remainder >= -0.0001, abs(remainder - remainder.rounded()) < 0.0001 else { return nil }
                var units = Int(remainder.rounded())
                for (value, count) in [(RhythmValue.wholeRest, 16), (.halfRest, 8), (.dottedQuarterRest, 6),
                                       (.quarterRest, 4), (.eighthRest, 2), (.sixteenthRest, 1)] {
                    while units >= count { padded.append(value); units -= count }
                }
                let result = MeasureRhythmMap(values: padded, tieOutSlotIndices: ties)
                return result.fitsExactly(in: meter) ? result : nil
            }
            guard let lhs = paddedMap(Array(map.values.prefix(split.index)),
                    ties: Set(map.tieOutSlotIndices.filter { $0 < split.index })),
                  let rhs = paddedMap(Array(map.values.dropFirst(split.index)),
                    ties: Set(map.tieOutSlotIndices.filter { $0 >= split.index }.map { $0 - split.index }))
            else { return nil }
            rhythmSplitIndex = split.index
            originalSlots = slots
            leftRhythmMap = lhs
            rightRhythmMap = rhs
        } else {
            guard original.pitchedNoteEvents.isEmpty,
                  original.chordEvents.allSatisfy({ $0.mappedRhythmSlotIndex == nil }) else { return nil }
        }
        func sourceFraction(_ event: ChordEvent) -> Double {
            visualChordFractions[event.id]
                ?? event.manualVisualLaneFraction
                ?? simpleChordLaneFraction(for: event, meter: meter)
        }
        if let split = rhythmSplitIndex,
           original.chordEvents.contains(where: {
               guard let slot = chordSlotIndices[$0.id] else { return true }
               return (sourceFraction($0) >= fraction) != (slot >= split)
           }) { return nil }
        let rightEvents = original.chordEvents.filter { sourceFraction($0) >= fraction }
        let rightStart = rightEvents.compactMap { $0.startPosition.startOffset(in: meter) }.min() ?? 0
        // Validate before mutating chart-wide anchors. Durations, ties, source
        // receipts and event identity stay intact; right-hand onsets become
        // relative to their new measure's first onset.
        var left = original
        var right = original
        let layoutSource = original.rhythmSectionSplitLayoutSource ?? RhythmSectionSplitLayoutSource(
            groupID: original.id, manualLayoutWidth: original.manualLayoutWidth, authoringState: original.authoringState)
        left.rhythmSectionSplitLayoutSource = layoutSource
        right.rhythmSectionSplitLayoutSource = layoutSource
        right.id = UUID()
        right.leadingBarlineOverride = nil
        right.index += 1
        left.barlineAfter = barlineAfter
        left.chordEvents = []
        right.chordEvents = []
        right.cueTextIDs = []
        right.roadmapObjectIDs = []
        if let split = rhythmSplitIndex {
            left.rhythmMap = leftRhythmMap
            right.rhythmMap = rightRhythmMap
            left.pitchedNoteEvents = original.pitchedNoteEvents.filter { $0.rhythmSlotIndex < split }
            right.pitchedNoteEvents = original.pitchedNoteEvents.filter { $0.rhythmSlotIndex >= split }.map {
                var note = $0
                note.rhythmSlotIndex -= split
                return note
            }
        }
        for event in original.chordEvents {
            var positioned = event
            let isRight = sourceFraction(event) >= fraction
            let localFraction = isRight
                ? (sourceFraction(event) - fraction) / (1 - fraction)
                : sourceFraction(event) / fraction
            positioned.manualVisualLaneFraction = clampedLaneFraction(localFraction)
            if let split = rhythmSplitIndex, let slot = chordSlotIndices[event.id] {
                let localSlot = isRight ? slot - split : slot
                positioned.mappedRhythmSlotIndex = localSlot
                let slots = isRight ? rightRhythmMap?.resolvedSlots(for: meter) : leftRhythmMap?.resolvedSlots(for: meter)
                guard let slots, slots.indices.contains(localSlot) else { return nil }
                positioned.startPosition = slots[localSlot].startPosition
            }
            if isRight {
                if rhythmSplitIndex == nil {
                    guard let offset = event.startPosition.startOffset(in: meter),
                          let position = BeatPosition(offsetInWholeNotes: max(0, offset - rightStart), meter: meter)
                    else { return nil }
                    positioned.startPosition = position
                }
                positioned.manualLaneFraction = event.manualLaneFraction.map { _ in clampedLaneFraction(localFraction) }
                right.chordEvents.append(positioned)
            } else {
                positioned.manualLaneFraction = event.manualLaneFraction.map { _ in clampedLaneFraction(localFraction) }
                left.chordEvents.append(positioned)
            }
        }
        if let width = original.manualLayoutWidth {
            left.manualLayoutWidth = width * fraction
            right.manualLayoutWidth = width * (1 - fraction)
            left.usesDrawnRhythmTailWidth = true
            right.usesDrawnRhythmTailWidth = true
        }

        redistributeExplicitCuePlacementsAcrossSplit(from: measureID,
            fraction: fraction, left: &left, right: &right)
        for index in cueTexts.indices where cueTexts[index].anchorMeasureID == measureID
            && cueTexts[index].horizontalPlacement == nil {
            if cueTexts[index].position == .leadingEdge { continue }
            if cueTexts[index].position == .trailingEdge {
                cueTexts[index].anchorMeasureID = right.id
                left.cueTextIDs.removeAll { $0 == cueTexts[index].id }
                right.cueTextIDs.append(cueTexts[index].id)
                continue
            }
            guard let x = cueTexts[index].beatFraction else { continue }
            if x >= fraction {
                cueTexts[index].anchorMeasureID = right.id
                cueTexts[index].beatFraction = CueText.clampedBeatFraction((x - fraction) / (1 - fraction))
                left.cueTextIDs.removeAll { $0 == cueTexts[index].id }
                right.cueTextIDs.append(cueTexts[index].id)
            } else {
                cueTexts[index].beatFraction = CueText.clampedBeatFraction(x / fraction)
            }
        }
        for index in roadmapObjects.indices where roadmapObjects[index].startMeasureID == measureID {
            guard roadmapObjects[index].type != .repeatSpan, !roadmapObjects[index].type.isEnding,
                  let x = roadmapObjects[index].horizontalOffsetWithinMeasure else { continue }
            if x >= fraction {
                roadmapObjects[index].startMeasureID = right.id
                roadmapObjects[index].horizontalOffsetWithinMeasure = RoadmapObject.clampedHorizontalOffset((x - fraction) / (1 - fraction))
                left.roadmapObjectIDs.removeAll { $0 == roadmapObjects[index].id }
                right.roadmapObjectIDs.append(roadmapObjects[index].id)
            } else {
                roadmapObjects[index].horizontalOffsetWithinMeasure = RoadmapObject.clampedHorizontalOffset(x / fraction)
            }
        }
        // A meter change after the original still follows all of its content.
        for index in timeSignatureChanges.indices where timeSignatureChanges[index].afterMeasureID == measureID {
            timeSignatureChanges[index].afterMeasureID = right.id
        }
        let rightChordIDs = Set(right.chordEvents.map(\.id))
        splitPaperLayout(original.paperLayout, fraction: fraction,
            barlineAfter: barlineAfter, left: &left, right: &right)
        for index in freeInkArticulations.indices where freeInkArticulations[index].measureID == measureID {
            switch freeInkArticulations[index].attachment {
            case .chord(let id):
                if rightChordIDs.contains(id) { freeInkArticulations[index].measureID = right.id }
            case .staff(let x, let y):
                let isRight = x >= fraction
                freeInkArticulations[index].measureID = isRight ? right.id : measureID
                freeInkArticulations[index].attachment = .staff(
                    xFraction: isRight ? (x - fraction) / (1 - fraction) : x / fraction,
                    yFraction: y)
            case .note(let beat, let subdivision):
                if let split = rhythmSplitIndex,
                   let originalSlot = originalSlots.first(where: {
                       $0.startPosition.beat == beat && $0.startPosition.subdivision == subdivision
                   }), originalSlot.index >= split,
                   let slots = rightRhythmMap?.resolvedSlots(for: meter),
                   slots.indices.contains(originalSlot.index - split) {
                    let position = slots[originalSlot.index - split].startPosition
                    freeInkArticulations[index].measureID = right.id
                    freeInkArticulations[index].attachment = .note(beat: position.beat, subdivision: position.subdivision)
                }
            case .none:
                if let beat = freeInkArticulations[index].legacyBeatIndex,
                   Double(beat) / Double(max(1, meter.numerator)) >= fraction {
                    freeInkArticulations[index].measureID = right.id
                    freeInkArticulations[index].beatIndex = max(0, beat - Int((fraction * Double(meter.numerator)).rounded()))
                }
            }
        }
        for index in freehandSymbols.indices where freehandSymbols[index].anchorMeasureID == measureID {
            let x = freehandSymbols[index].normalizedFrame.x
            let isRight = x >= fraction
            freehandSymbols[index].anchorMeasureID = isRight ? right.id : measureID
            freehandSymbols[index].normalizedFrame.x = isRight ? (x - fraction) / (1 - fraction) : x / fraction
            freehandSymbols[index].normalizedFrame.width /= isRight ? (1 - fraction) : fraction
            if isRight, let width = original.manualLayoutWidth {
                freehandSymbols[index].measureRelativeFrame?.offsetX -= width * fraction
            }
        }

        flattenedMeasures[flattenedIndex] = left
        flattenedMeasures.insert(right, at: flattenedIndex + 1)
        rebuildSystems(using: flattenedMeasures)
        if normalizeSingleChordToMeasureStart {
            anchorLoneChordsToMeasureStart(in: [original.id, right.id])
        }
        extendRangeEndpointsAcrossSplit(from: original.id, through: right.id)
        splitPersistentInkAnchors(from: original.id, through: right.id, fraction: fraction,
            rightChordIDs: rightChordIDs)
        updatedAt = .now
        return right.id
    }

    private mutating func splitPersistentInkAnchors(
        from leftID: UUID, through rightID: UUID, fraction: Double, rightChordIDs: Set<UUID>
    ) {
        func split(_ original: PersistentInkCoordinateSpace?) -> PersistentInkCoordinateSpace? {
            guard var space = original else { return nil }
            space.measureAnchors = space.measureAnchors?.flatMap { anchor in
                guard anchor.measureID == leftID else { return [anchor] }
                let reference = anchor.staffFrame?.rect ?? anchor.frame.rect
                let x = reference.minX + reference.width * CGFloat(fraction)
                func portion(_ frame: CGRect, right: Bool) -> CGRect {
                    let cut = min(max(x, frame.minX), frame.maxX)
                    return CGRect(x: right ? cut : frame.minX, y: frame.minY,
                        width: right ? frame.maxX - cut : cut - frame.minX, height: frame.height)
                }
                guard let left = PersistentInkMeasureAnchor(measureID: leftID,
                    frame: portion(anchor.frame.rect, right: false),
                    staffFrame: anchor.staffFrame.map { portion($0.rect, right: false) }),
                      let right = PersistentInkMeasureAnchor(measureID: rightID,
                    frame: portion(anchor.frame.rect, right: true),
                    staffFrame: anchor.staffFrame.map { portion($0.rect, right: true) }) else { return [anchor] }
                return [left, right]
            }
            space.chordAnchors = space.chordAnchors?.map { anchor in
                var result = anchor
                if result.measureID == leftID, rightChordIDs.contains(result.chordID) { result.measureID = rightID }
                return result
            }
            return space
        }
        pageHandwrittenNotationCoordinateSpace = split(pageHandwrittenNotationCoordinateSpace)
        pageHandwrittenHeaderCoordinateSpace = split(pageHandwrittenHeaderCoordinateSpace)
        pageHandwrittenChordCoordinateSpace = split(pageHandwrittenChordCoordinateSpace)
        for index in freeInkArticulations.indices {
            let original = freeInkArticulations[index].sourceCoordinateSpace
            var adjusted = split(original)
            if let anchors = original?.measureAnchors, anchors.count == 1,
               let anchor = anchors.first, anchor.measureID == leftID {
                var ownerID = freeInkArticulations[index].measureID == rightID ? rightID : leftID
                #if canImport(PencilKit)
                // Restore Ink projects each articulation from one source
                // measure. Its archive can be on a different side than its
                // current attachment after the user has dragged the mark.
                if let drawing = try? PKDrawing(data: freeInkArticulations[index].sourceInkData),
                   !drawing.strokes.isEmpty {
                    let reference = anchor.staffFrame?.rect ?? anchor.frame.rect
                    ownerID = drawing.bounds.midX >= reference.minX + reference.width * CGFloat(fraction)
                        ? rightID : leftID
                }
                #endif
                let owningAnchors = adjusted?.measureAnchors?.filter { $0.measureID == ownerID }
                adjusted?.measureAnchors = owningAnchors
            }
            freeInkArticulations[index].sourceCoordinateSpace = adjusted
        }
    }

    @discardableResult
    mutating func splitOpenRhythmSectionMeasure(
        _ measureID: UUID,
        atFraction fraction: Double,
        barlineAfter: BarlineType = .single,
        normalizeSingleChordToMeasureStart: Bool = true
    ) -> UUID? {
        guard layoutStyle == .rhythmSectionSheet,
              let location = measureLocation(id: measureID) else {
            return nil
        }

        let flattenedIndex = flattenedMeasureIndex(for: location)
        var flattenedMeasures = measures
        guard flattenedMeasures.indices.contains(flattenedIndex) else {
            return nil
        }

        let originalMeasure = flattenedMeasures[flattenedIndex]
        guard originalMeasure.authoringState == .open,
              originalMeasure.meterOverride == nil,
              originalMeasure.chordEvents.allSatisfy({ $0.mappedRhythmSlotIndex == nil }),
              originalMeasure.rhythmMap == nil,
              originalMeasure.pitchedNoteEvents.isEmpty,
              originalMeasure.handwrittenRhythmicNotationData == nil,
              originalMeasure.handwrittenRhythmicNotationCoordinateSpace == nil,
              originalMeasure.cueTextIDs.isEmpty,
              originalMeasure.roadmapObjectIDs.allSatisfy({ id in
                  let matches = roadmapObjects.filter { $0.id == id }
                  return matches.count == 1 && matches.allSatisfy {
                      ($0.startMeasureID == measureID || $0.endMeasureID == measureID)
                          && canPreserveRangeEndpointAcrossSplit($0)
                  }
              }),
              !hasAttachmentsBlockingOpenRhythmSectionSplit(for: originalMeasure.id) else {
            return nil
        }

        let splitFraction = min(max(fraction, 0.0001), 0.9999)
        var leftMeasure = originalMeasure
        var rightMeasure = originalMeasure
        rightMeasure.id = UUID()
        rightMeasure.leadingBarlineOverride = nil
        rightMeasure.index = originalMeasure.index + 1
        rightMeasure.isExplicitlyAddedOpenMeasure = false
        rightMeasure.roadmapObjectIDs = []

        leftMeasure.authoringState = .committed
        leftMeasure.barlineAfter = barlineAfter
        rightMeasure.authoringState = .open
        rightMeasure.barlineAfter = .single
        splitPaperLayout(originalMeasure.paperLayout, fraction: splitFraction,
            barlineAfter: barlineAfter, left: &leftMeasure, right: &rightMeasure)

        let meter = originalMeasure.resolvedMeter(defaultMeter: defaultMeter)
        leftMeasure.chordEvents = []
        rightMeasure.chordEvents = []
        for event in originalMeasure.chordEvents {
            let sourceFraction = event.manualVisualLaneFraction.map(ChordEvent.clampedManualLaneFraction)
                ?? simpleChordLaneFraction(for: event, meter: meter)
            let localFraction = sourceFraction < splitFraction
                ? sourceFraction / splitFraction
                : (sourceFraction - splitFraction) / max(0.0001, 1 - splitFraction)
            var positioned = event
            if event.manualVisualLaneFraction != nil {
                // Preserve the independent musical slot/duration while the
                // authoring boundary redistributes its source-based position.
                positioned.manualVisualLaneFraction = clampedLaneFraction(localFraction)
            } else {
                // Unpinned free chords retain the same positional fallback as
                // Simple Chart splits, without replacing duration/tie intent.
                positioned.startPosition = simpleChordLanePrecisePosition(for: localFraction, meter: meter)
                positioned.manualLaneFraction = clampedLaneFraction(localFraction)
            }
            if sourceFraction < splitFraction { leftMeasure.chordEvents.append(positioned) }
            else { rightMeasure.chordEvents.append(positioned) }
        }

        if let manualLayoutWidth = originalMeasure.manualLayoutWidth {
            leftMeasure.manualLayoutWidth = Double(max(1, CGFloat(manualLayoutWidth) * CGFloat(splitFraction)))
            rightMeasure.manualLayoutWidth = Double(max(1, CGFloat(manualLayoutWidth) * CGFloat(1 - splitFraction)))
        }

        flattenedMeasures[flattenedIndex] = leftMeasure
        flattenedMeasures.insert(rightMeasure, at: flattenedIndex + 1)
        rebuildSystems(using: flattenedMeasures)
        if normalizeSingleChordToMeasureStart {
            anchorLoneChordsToMeasureStart(in: [originalMeasure.id, rightMeasure.id])
        }
        extendRangeEndpointsAcrossSplit(from: originalMeasure.id, through: rightMeasure.id)
        if usesPaperMeasureLayout {
            splitPersistentInkAnchors(from: originalMeasure.id, through: rightMeasure.id,
                fraction: splitFraction, rightChordIDs: Set(rightMeasure.chordEvents.map(\.id)))
        }
        updatedAt = .now
        return rightMeasure.id
    }

    /// A new boundary establishes the downbeat for an already-rendered lone
    /// chord. Run after all boundaries and chord insertions in a transaction so
    /// moving the glyph cannot change which later segment owns its source.
    mutating func anchorLoneChordsToMeasureStart(
        in measureIDs: Set<UUID>, eligibleChordIDs: Set<UUID>? = nil
    ) {
        guard layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet else { return }
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                let measure = systems[systemIndex].measures[measureIndex]
                guard measureIDs.contains(measure.id), measure.chordEvents.count == 1,
                      let chord = measure.chordEvents.first,
                      eligibleChordIDs.map({ $0.contains(chord.id) }) ?? true else { continue }
                let start = measure.suggestedChordInsertionAtMeasureStart(defaultMeter: defaultMeter)
                // Preserve duration, ties, spelling and all source receipts.
                // An opening rest remains a rest; only harmony moves.
                var positioned = chord
                positioned.startPosition = BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 1)
                positioned.anchorsToMeasureStart = true
                positioned.mappedRhythmSlotIndex = start.mappedRhythmSlotIndex
                positioned.manualLaneFraction = nil
                positioned.manualVisualLaneFraction = nil
                positioned.manualVisualAllowsLeadingInset = nil
                systems[systemIndex].measures[measureIndex].chordEvents[0] = positioned
            }
        }
    }

    private func canPreserveRangeEndpointAcrossSplit(_ object: RoadmapObject) -> Bool {
        guard object.type == .repeatSpan || object.type.isEnding,
              let endID = object.endMeasureID,
              roadmapObjects.filter({ $0.id == object.id }).count == 1,
              let start = measureLocation(id: object.startMeasureID),
              let end = measureLocation(id: endID) else { return false }
        return flattenedMeasureIndex(for: start) <= flattenedMeasureIndex(for: end)
    }

    private func hasAttachmentsBlockingOpenRhythmSectionSplit(for measureID: UUID) -> Bool {
        keyChanges.contains { $0.measureID == measureID }
            || timeSignatureChanges.contains { $0.afterMeasureID == measureID }
            || sectionLabels.contains { $0.anchorMeasureID == measureID }
            || cueTexts.contains { $0.anchorMeasureID == measureID }
            || roadmapObjects.contains {
                ($0.startMeasureID == measureID || $0.endMeasureID == measureID)
                    && !canPreserveRangeEndpointAcrossSplit($0)
            }
            || freehandSymbols.contains { $0.anchorMeasureID == measureID }
            || hasFreeInkArticulations(in: [measureID])
    }

    @discardableResult
    mutating func positionOpenMeasure(after measureID: UUID) -> UUID? {
        guard let targetLocation = measureLocation(id: measureID) else {
            return nil
        }

        if systems[targetLocation.systemIndex].measures[targetLocation.measureIndex].authoringState == .open {
            return commitOpenMeasure()
        }

        let openMeasure: Measure
        if let openLocation = openMeasureLocation() {
            if flattenedMeasureIndex(for: openLocation) == flattenedMeasureIndex(for: targetLocation) + 1 {
                return systems[openLocation.systemIndex].measures[openLocation.measureIndex].id
            }

            guard isBlankOpenMeasure(at: openLocation) else {
                return systems[openLocation.systemIndex].measures[openLocation.measureIndex].id
            }

            openMeasure = systems[openLocation.systemIndex].measures[openLocation.measureIndex]
            removeMeasure(at: openLocation)
        } else {
            openMeasure = Self.makeMeasure(
                index: measures.count + 1,
                authoringState: .open,
                beatGridPreset: layoutStyle.profile.measureDefaults.beatGridPreset
            )
        }

        guard let refreshedTargetLocation = measureLocation(id: measureID) else {
            return nil
        }

        insertPreparedMeasure(openMeasure, after: refreshedTargetLocation)
        updatedAt = .now
        return openMeasure.id
    }

    mutating func addSectionLabel(text: String, type: SectionLabelType = .sectionName) {
        guard let firstSystem = systems.first,
              let firstMeasure = firstSystem.measures.first else {
            return
        }

        sectionLabels.append(
            SectionLabel(
                id: UUID(),
                text: text,
                type: type,
                anchorMeasureID: firstMeasure.id,
                anchorSystemID: firstSystem.id,
                rawInput: text
            )
        )

        updatedAt = .now
    }

    @discardableResult
    mutating func addCueText(
        _ text: String,
        anchorMeasureID: UUID? = nil,
        position: CuePosition = .below,
        emphasis: CueEmphasis = .normal,
        atFraction fraction: Double? = nil
    ) -> UUID? {
        let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedText.isEmpty else {
            return nil
        }

        let resolvedMeasureID = anchorMeasureID ?? systems.first?.measures.first?.id
        guard let resolvedMeasureID,
              let measure = measure(id: resolvedMeasureID),
              fraction == nil || fraction?.isFinite == true else {
            return nil
        }

        let cue = CueText(
            id: UUID(),
            text: normalizedText,
            anchorMeasureID: resolvedMeasureID,
            position: position,
            emphasis: emphasis,
            beatFraction: snappedCueTextBeatFraction(CueText.clampedBeatFraction(fraction), in: measure),
            rawInput: normalizedText
        )

        cueTexts.append(cue)
        attachCueText(cue.id, to: resolvedMeasureID)
        updatedAt = .now
        return cue.id
    }

    @discardableResult
    mutating func updateCueText(
        _ cueTextID: UUID,
        text: String? = nil,
        scale: Double? = nil,
        emphasis: CueEmphasis? = nil,
        position: CuePosition? = nil,
        verticalOffset: Double? = nil
    ) -> Bool {
        guard let cueTextIndex = cueTexts.firstIndex(where: { $0.id == cueTextID }) else {
            return false
        }

        if let text {
            let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedText.isEmpty else {
                return false
            }

            cueTexts[cueTextIndex].text = normalizedText
            cueTexts[cueTextIndex].rawInput = normalizedText
        }

        if let scale {
            cueTexts[cueTextIndex].scale = CueText.clampedScale(scale)
        }

        if let emphasis {
            cueTexts[cueTextIndex].emphasis = emphasis
        }

        if let position {
            cueTexts[cueTextIndex].position = position
        }

        if let verticalOffset {
            cueTexts[cueTextIndex].verticalOffset = CueText.clampedVerticalOffset(verticalOffset)
            cueTexts[cueTextIndex].manualVerticalOffset = nil
        }

        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setCueTextFormatting(_ cueTextID: UUID, to formatting: CueTextFormatting?) -> Bool {
        guard let index = cueTexts.firstIndex(where: { $0.id == cueTextID }),
              measure(id: cueTexts[index].anchorMeasureID) != nil else { return false }
        cueTexts[index].formatting = formatting
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func resizeCueText(_ cueTextID: UUID, byScaleDelta delta: Double) -> Bool {
        guard let cueText = cueText(id: cueTextID) else {
            return false
        }

        return updateCueText(cueTextID, scale: cueText.scale + delta)
    }

    @discardableResult
    mutating func setCueTextVerticalOffset(_ cueTextID: UUID, to offset: Double) -> Bool {
        guard offset.isFinite,
              let index = cueTexts.firstIndex(where: { $0.id == cueTextID }),
              measureLocation(id: cueTexts[index].anchorMeasureID) != nil else {
            return false
        }

        let clampedOffset = CueText.clampedVerticalOffset(offset)
        guard cueTexts[index].verticalOffset != clampedOffset || cueTexts[index].manualVerticalOffset != nil else { return false }

        cueTexts[index].verticalOffset = clampedOffset
        cueTexts[index].manualVerticalOffset = nil
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setCueTextManualVerticalOffset(_ cueTextID: UUID, to offset: Double) -> Bool {
        guard offset.isFinite,
              let index = cueTexts.firstIndex(where: { $0.id == cueTextID }),
              measureLocation(id: cueTexts[index].anchorMeasureID) != nil else { return false }
        let fallback = CueText.clampedVerticalOffset(offset)
        guard cueTexts[index].manualVerticalOffset != offset || cueTexts[index].verticalOffset != fallback else { return false }
        cueTexts[index].manualVerticalOffset = offset
        cueTexts[index].verticalOffset = fallback
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func moveCueText(
        _ cueTextID: UUID,
        to targetMeasureID: UUID,
        atFraction fraction: Double?,
        verticalOffset: Double? = nil,
        horizontalPlacement: CueTextHorizontalPlacement? = nil,
        manualVerticalOffset: Double? = nil
    ) -> Bool {
        guard manualVerticalOffset == nil || manualVerticalOffset?.isFinite == true,
              let cueTextIndex = cueTexts.firstIndex(where: { $0.id == cueTextID }),
              let targetLocation = measureLocation(id: targetMeasureID) else {
            return false
        }

        let targetMeasure = systems[targetLocation.systemIndex].measures[targetLocation.measureIndex]
        let snappedFraction = snappedCueTextBeatFraction(
            CueText.clampedBeatFraction(fraction),
            in: targetMeasure
        )
        let previousMeasureID = cueTexts[cueTextIndex].anchorMeasureID

        cueTexts[cueTextIndex].anchorMeasureID = targetMeasureID
        cueTexts[cueTextIndex].beatFraction = snappedFraction
        cueTexts[cueTextIndex].horizontalPlacement = horizontalPlacement
        if let manualVerticalOffset {
            cueTexts[cueTextIndex].manualVerticalOffset = manualVerticalOffset
            cueTexts[cueTextIndex].verticalOffset = CueText.clampedVerticalOffset(manualVerticalOffset)
        } else if let verticalOffset {
            cueTexts[cueTextIndex].verticalOffset = CueText.clampedVerticalOffset(verticalOffset)
            cueTexts[cueTextIndex].manualVerticalOffset = nil
        }

        if previousMeasureID != targetMeasureID {
            removeCueTextIDFromMeasures(cueTextID)
            attachCueText(cueTextID, to: targetMeasureID)
        }

        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func deleteCueText(_ cueTextID: UUID) -> Bool {
        guard let cueTextIndex = cueTexts.firstIndex(where: { $0.id == cueTextID }) else {
            return false
        }

        cueTexts.remove(at: cueTextIndex)
        removeCueTextIDFromMeasures(cueTextID)
        updatedAt = .now
        return true
    }

    func cueText(id cueTextID: UUID) -> CueText? {
        cueTexts.first { $0.id == cueTextID }
    }

    func cueTextIDs(attachedTo measureID: UUID) -> [UUID] {
        cueTexts
            .filter { $0.anchorMeasureID == measureID }
            .map(\.id)
    }

    private func snappedCueTextBeatFraction(_ fraction: Double?, in measure: Measure) -> Double? {
        guard let fraction else {
            return nil
        }

        let meter = measure.resolvedMeter(defaultMeter: defaultMeter)
        return MeasurePlacementGrid.snappedFraction(fraction, in: meter)
    }

    private mutating func redistributeExplicitCuePlacementsAcrossSplit(
        from measureID: UUID, fraction: Double, left: inout Measure, right: inout Measure
    ) {
        for index in cueTexts.indices where cueTexts[index].anchorMeasureID == measureID {
            guard let placement = cueTexts[index].horizontalPlacement else { continue }
            let movesRight: Bool
            switch placement.region {
            case .leadingMargin:
                continue
            case .trailingMargin:
                movesRight = true
            case .measure:
                movesRight = placement.fraction >= fraction
                let localFraction = movesRight
                    ? (placement.fraction - fraction) / (1 - fraction)
                    : placement.fraction / fraction
                cueTexts[index].horizontalPlacement = CueTextHorizontalPlacement(
                    region: .measure, fraction: localFraction, wrapWidth: placement.wrapWidth)
                if let legacyFraction = cueTexts[index].beatFraction {
                    cueTexts[index].beatFraction = CueText.clampedBeatFraction(movesRight
                        ? (legacyFraction - fraction) / (1 - fraction)
                        : legacyFraction / fraction)
                }
            }
            if movesRight {
                cueTexts[index].anchorMeasureID = right.id
                left.cueTextIDs.removeAll { $0 == cueTexts[index].id }
                if !right.cueTextIDs.contains(cueTexts[index].id) { right.cueTextIDs.append(cueTexts[index].id) }
            }
        }
    }

    @discardableResult
    mutating func deleteCueTexts(attachedTo measureID: UUID) -> Int {
        let cueTextIDs = cueTextIDs(attachedTo: measureID)
        guard !cueTextIDs.isEmpty else {
            return 0
        }

        let cueTextIDSet = Set(cueTextIDs)
        cueTexts.removeAll { cueTextIDSet.contains($0.id) }
        for cueTextID in cueTextIDs {
            removeCueTextIDFromMeasures(cueTextID)
        }
        updatedAt = .now
        return cueTextIDs.count
    }

    mutating func addRoadmapObject(_ type: RoadmapType, displayText: String? = nil) {
        guard !systems.isEmpty, !systems[0].measures.isEmpty else {
            return
        }

        if type.isPointMarker {
            _ = addPointRoadmapMarker(
                type,
                anchorMeasureID: systems[0].measures[0].id,
                displayText: displayText
            )
            return
        }

        let roadmap = RoadmapObject(
            id: UUID(),
            type: type,
            startMeasureID: systems[0].measures[0].id,
            endMeasureID: nil,
            anchorSystemID: systems[0].id,
            placement: .floatingTop,
            displayText: displayText,
            count: nil,
            linkedTargetID: nil,
            rawInput: displayText ?? type.defaultDisplayText
        )
        roadmapObjects.append(roadmap)
        systems[0].measures[0].roadmapObjectIDs.append(roadmap.id)

        updatedAt = .now
    }

    @discardableResult
    mutating func addPointRoadmapMarker(
        _ type: RoadmapType,
        anchorMeasureID: UUID? = nil,
        displayText: String? = nil,
        count: Int? = nil
    ) -> UUID? {
        let normalizedDisplayText = displayText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedDisplayText = normalizedDisplayText?.isEmpty == false ? normalizedDisplayText : nil
        guard type.isPointMarker,
              let resolvedMeasureID = anchorMeasureID ?? systems.first?.measures.first?.id,
              let location = measureLocation(id: resolvedMeasureID) else {
            return nil
        }

        if let existingMarker = roadmapObjects.first(where: {
            $0.type == type
                && $0.startMeasureID == resolvedMeasureID
                && $0.endMeasureID == nil
                && $0.displayText == resolvedDisplayText
                && $0.count == count
        }) {
            if existingMarker.linkedTargetID == nil {
                _ = linkRoadmapObjectToSuggestedTarget(existingMarker.id)
            }
            return existingMarker.id
        }

        var marker = RoadmapObject(
            id: UUID(),
            type: type,
            startMeasureID: resolvedMeasureID,
            endMeasureID: nil,
            anchorSystemID: systems[location.systemIndex].id,
            placement: .snappedTop,
            displayText: resolvedDisplayText,
            count: count,
            linkedTargetID: nil,
            rawInput: resolvedDisplayText ?? type.defaultDisplayText
        )
        marker.linkedTargetID = suggestedRoadmapTargetID(for: marker)

        roadmapObjects.append(marker)
        attachRoadmapObject(marker.id, to: resolvedMeasureID)
        updatedAt = .now
        return marker.id
    }

    func roadmapObject(id roadmapObjectID: UUID) -> RoadmapObject? {
        roadmapObjects.first { $0.id == roadmapObjectID }
    }

    func canLinkRoadmapObject(_ sourceID: UUID, to targetID: UUID) -> Bool {
        guard let source = roadmapObject(id: sourceID),
              let target = roadmapObject(id: targetID) else {
            return false
        }

        return canLinkRoadmapObject(source, to: target)
    }

    func suggestedRoadmapTargetID(for roadmapObjectID: UUID) -> UUID? {
        guard let source = roadmapObject(id: roadmapObjectID) else {
            return nil
        }

        return suggestedRoadmapTargetID(for: source)
    }

    @discardableResult
    mutating func linkRoadmapObject(_ sourceID: UUID, to targetID: UUID) -> Bool {
        guard let sourceIndex = roadmapObjects.firstIndex(where: { $0.id == sourceID }),
              canLinkRoadmapObject(roadmapObjects[sourceIndex], to: targetID) else {
            return false
        }

        guard roadmapObjects[sourceIndex].linkedTargetID != targetID else {
            return false
        }

        roadmapObjects[sourceIndex].linkedTargetID = targetID
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func linkRoadmapObjectToSuggestedTarget(_ sourceID: UUID) -> Bool {
        guard let targetID = suggestedRoadmapTargetID(for: sourceID) else {
            return false
        }

        return linkRoadmapObject(sourceID, to: targetID)
    }

    @discardableResult
    mutating func linkPointRoadmapMarkers(attachedTo measureID: UUID) -> Int {
        let markerIDs = pointRoadmapMarkerIDs(attachedTo: measureID)
        var linkedCount = 0

        for markerID in markerIDs where linkRoadmapObjectToSuggestedTarget(markerID) {
            linkedCount += 1
        }

        return linkedCount
    }

    @discardableResult
    mutating func clearRoadmapLink(_ sourceID: UUID) -> Bool {
        guard let sourceIndex = roadmapObjects.firstIndex(where: { $0.id == sourceID }),
              roadmapObjects[sourceIndex].linkedTargetID != nil else {
            return false
        }

        roadmapObjects[sourceIndex].linkedTargetID = nil
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func clearRoadmapLinks(attachedTo measureID: UUID) -> Int {
        let markerIDs = pointRoadmapMarkerIDs(attachedTo: measureID)
        var clearedCount = 0

        for markerID in markerIDs where clearRoadmapLink(markerID) {
            clearedCount += 1
        }

        return clearedCount
    }

    @discardableResult
    mutating func addRepeatSpan(startMeasureID: UUID, endMeasureID: UUID) -> UUID? {
        guard let startLocation = measureLocation(id: startMeasureID),
              let endLocation = measureLocation(id: endMeasureID),
              flattenedMeasureIndex(for: startLocation) <= flattenedMeasureIndex(for: endLocation) else {
            return nil
        }

        if let existingRepeatSpan = roadmapObjects.first(where: {
            $0.type == .repeatSpan
                && $0.startMeasureID == startMeasureID
                && $0.endMeasureID == endMeasureID
        }) {
            return existingRepeatSpan.id
        }

        let repeatSpan = RoadmapObject(
            id: UUID(),
            type: .repeatSpan,
            startMeasureID: startMeasureID,
            endMeasureID: endMeasureID,
            anchorSystemID: systems[startLocation.systemIndex].id,
            placement: .snappedTop,
            displayText: nil,
            count: nil,
            linkedTargetID: nil,
            rawInput: RoadmapType.repeatSpan.defaultDisplayText
        )

        roadmapObjects.append(repeatSpan)
        attachRoadmapObject(repeatSpan.id, to: startMeasureID)
        attachRoadmapObject(repeatSpan.id, to: endMeasureID)
        updatedAt = .now
        return repeatSpan.id
    }

    @discardableResult
    mutating func addEndingSpan(
        _ type: RoadmapType,
        startMeasureID: UUID,
        endMeasureID: UUID,
        displayText: String? = nil,
        endStyle: EndingEndStyle? = nil
    ) -> UUID? {
        guard type.isEnding,
              let startLocation = measureLocation(id: startMeasureID),
              let endLocation = measureLocation(id: endMeasureID),
              flattenedMeasureIndex(for: startLocation) <= flattenedMeasureIndex(for: endLocation) else {
            return nil
        }

        let normalizedText = RoadmapObject.normalizedEndingDisplayText(displayText)
        let effectiveText = normalizedText ?? type.compactEndingDisplayText ?? type.defaultDisplayText
        let effectiveEndStyle = endStyle ?? .closed
        if let existingEndingSpan = roadmapObjects.first(where: {
            $0.type.isEnding
                && $0.startMeasureID == startMeasureID
                && $0.endMeasureID == endMeasureID
                && $0.resolvedEndingDisplayText == effectiveText
                && $0.resolvedEndingEndStyle == effectiveEndStyle
        }) {
            return existingEndingSpan.id
        }

        let endingSpan = RoadmapObject(
            id: UUID(),
            type: type,
            startMeasureID: startMeasureID,
            endMeasureID: endMeasureID,
            anchorSystemID: systems[startLocation.systemIndex].id,
            placement: .snappedTop,
            displayText: normalizedText,
            count: nil,
            linkedTargetID: nil,
            rawInput: normalizedText ?? type.defaultDisplayText,
            endingEndStyle: endStyle
        )

        roadmapObjects.append(endingSpan)
        attachRoadmapObject(endingSpan.id, to: startMeasureID)
        attachRoadmapObject(endingSpan.id, to: endMeasureID)
        updatedAt = .now
        return endingSpan.id
    }

    @discardableResult
    mutating func updateRepeatSpan(
        _ roadmapObjectID: UUID,
        startMeasureID: UUID,
        endMeasureID: UUID
    ) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type == .repeatSpan,
              let startLocation = measureLocation(id: startMeasureID),
              let endLocation = measureLocation(id: endMeasureID),
              flattenedMeasureIndex(for: startLocation) <= flattenedMeasureIndex(for: endLocation) else {
            return false
        }

        var repeatSpan = roadmapObjects[roadmapObjectIndex]
        guard repeatSpan.startMeasureID != startMeasureID
            || repeatSpan.endMeasureID != endMeasureID
            || repeatSpan.anchorSystemID != systems[startLocation.systemIndex].id else {
            return false
        }

        repeatSpan.startMeasureID = startMeasureID
        repeatSpan.endMeasureID = endMeasureID
        repeatSpan.anchorSystemID = systems[startLocation.systemIndex].id
        roadmapObjects[roadmapObjectIndex] = repeatSpan
        removeRoadmapObjectIDFromMeasures(roadmapObjectID)
        attachRoadmapObject(roadmapObjectID, to: startMeasureID)
        attachRoadmapObject(roadmapObjectID, to: endMeasureID)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func updateEndingSpan(
        _ roadmapObjectID: UUID,
        startMeasureID: UUID,
        endMeasureID: UUID
    ) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type.isEnding,
              let startLocation = measureLocation(id: startMeasureID),
              let endLocation = measureLocation(id: endMeasureID),
              flattenedMeasureIndex(for: startLocation) <= flattenedMeasureIndex(for: endLocation) else {
            return false
        }

        var endingSpan = roadmapObjects[roadmapObjectIndex]
        guard endingSpan.startMeasureID != startMeasureID
            || endingSpan.endMeasureID != endMeasureID
            || endingSpan.anchorSystemID != systems[startLocation.systemIndex].id else {
            return false
        }

        endingSpan.startMeasureID = startMeasureID
        endingSpan.endMeasureID = endMeasureID
        endingSpan.anchorSystemID = systems[startLocation.systemIndex].id
        roadmapObjects[roadmapObjectIndex] = endingSpan
        removeRoadmapObjectIDFromMeasures(roadmapObjectID)
        attachRoadmapObject(roadmapObjectID, to: startMeasureID)
        attachRoadmapObject(roadmapObjectID, to: endMeasureID)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func updateEndingDetails(
        _ roadmapObjectID: UUID,
        startMeasureID: UUID,
        endMeasureID: UUID,
        displayText: String?,
        endStyle: EndingEndStyle
    ) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type.isEnding,
              let startLocation = measureLocation(id: startMeasureID),
              let endLocation = measureLocation(id: endMeasureID),
              flattenedMeasureIndex(for: startLocation) <= flattenedMeasureIndex(for: endLocation) else {
            return false
        }

        let original = roadmapObjects[roadmapObjectIndex]
        var endingSpan = original
        endingSpan.startMeasureID = startMeasureID
        endingSpan.endMeasureID = endMeasureID
        endingSpan.anchorSystemID = systems[startLocation.systemIndex].id
        endingSpan.displayText = RoadmapObject.normalizedEndingDisplayText(displayText)
        endingSpan.endingEndStyle = endStyle
        let boundariesChanged = original.startMeasureID != startMeasureID || original.endMeasureID != endMeasureID
        let labelChanged = original.resolvedEndingDisplayText != endingSpan.resolvedEndingDisplayText
        let styleChanged = original.resolvedEndingEndStyle != endingSpan.resolvedEndingEndStyle
        guard boundariesChanged
            || original.anchorSystemID != endingSpan.anchorSystemID
            || labelChanged || styleChanged else {
            return false
        }

        if labelChanged {
            endingSpan.rawInput = endingSpan.displayText ?? endingSpan.type.defaultDisplayText
        } else {
            endingSpan.displayText = original.displayText
        }
        if !styleChanged {
            endingSpan.endingEndStyle = original.endingEndStyle
        }
        roadmapObjects[roadmapObjectIndex] = endingSpan
        if boundariesChanged {
            removeRoadmapObjectIDFromMeasures(roadmapObjectID)
            attachRoadmapObject(roadmapObjectID, to: startMeasureID)
            attachRoadmapObject(roadmapObjectID, to: endMeasureID)
        }
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func deleteRoadmapObject(_ roadmapObjectID: UUID) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }) else {
            return false
        }

        roadmapObjects.remove(at: roadmapObjectIndex)
        removeRoadmapObjectIDFromMeasures(roadmapObjectID)
        clearRoadmapLinks(toDeletedRoadmapObjectIDs: [roadmapObjectID])
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func movePointRoadmapMarker(_ roadmapObjectID: UUID, to anchorMeasureID: UUID) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type.isPointMarker,
              roadmapObjects[roadmapObjectIndex].endMeasureID == nil,
              let location = measureLocation(id: anchorMeasureID) else {
            return false
        }

        guard roadmapObjects[roadmapObjectIndex].startMeasureID != anchorMeasureID else {
            return false
        }

        roadmapObjects[roadmapObjectIndex].startMeasureID = anchorMeasureID
        roadmapObjects[roadmapObjectIndex].anchorSystemID = systems[location.systemIndex].id
        roadmapObjects[roadmapObjectIndex].placement = .snappedTop
        roadmapObjects[roadmapObjectIndex].linkedTargetID = suggestedRoadmapTargetID(
            for: roadmapObjects[roadmapObjectIndex]
        )
        removeRoadmapObjectIDFromMeasures(roadmapObjectID)
        attachRoadmapObject(roadmapObjectID, to: anchorMeasureID)
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func movePointRoadmapMarkerHorizontally(
        _ roadmapObjectID: UUID,
        toNormalizedOffset offset: Double
    ) -> Bool {
        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type.isPointMarker,
              roadmapObjects[roadmapObjectIndex].endMeasureID == nil,
              measureLocation(id: roadmapObjects[roadmapObjectIndex].startMeasureID) != nil else {
            return false
        }

        let clampedOffset = RoadmapObject.clampedHorizontalOffset(offset)
        guard roadmapObjects[roadmapObjectIndex].resolvedHorizontalOffsetWithinMeasure != clampedOffset else {
            return false
        }

        roadmapObjects[roadmapObjectIndex].horizontalOffsetWithinMeasure = clampedOffset
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func setRoadmapAnnotationVerticalOffset(_ roadmapObjectID: UUID, to offset: Double) -> Bool {
        guard offset.isFinite,
              let index = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              let start = measureLocation(id: roadmapObjects[index].startMeasureID) else {
            return false
        }

        let object = roadmapObjects[index]
        if object.type.isEnding {
            guard let endMeasureID = object.endMeasureID,
                  let end = measureLocation(id: endMeasureID),
                  flattenedMeasureIndex(for: start) <= flattenedMeasureIndex(for: end) else {
                return false
            }
        } else if !object.type.isPointMarker || object.endMeasureID != nil {
            return false
        }

        let clampedOffset = CueText.clampedVerticalOffset(offset)
        let storedOffset = clampedOffset == 0 ? nil : clampedOffset
        guard object.verticalOffset != storedOffset else { return false }

        roadmapObjects[index].verticalOffset = storedOffset
        updatedAt = .now
        return true
    }

    @discardableResult
    mutating func resizePointRoadmapMarker(_ roadmapObjectID: UUID, byScaleDelta delta: Double) -> Bool {
        guard delta.isFinite else {
            return false
        }

        guard let roadmapObjectIndex = roadmapObjects.firstIndex(where: { $0.id == roadmapObjectID }),
              roadmapObjects[roadmapObjectIndex].type.isPointMarker,
              roadmapObjects[roadmapObjectIndex].endMeasureID == nil,
              measureLocation(id: roadmapObjects[roadmapObjectIndex].startMeasureID) != nil else {
            return false
        }

        let currentScale = roadmapObjects[roadmapObjectIndex].resolvedScale
        let clampedScale = RoadmapObject.clampedScale(currentScale + delta)
        guard currentScale != clampedScale else {
            return false
        }

        roadmapObjects[roadmapObjectIndex].scale = clampedScale
        updatedAt = .now
        return true
    }

    func closingRepeatSpans(at measureID: UUID) -> [RoadmapObject] {
        guard let endIndex = flattenedMeasureIndex(id: measureID) else { return [] }
        return roadmapObjects.compactMap { object -> (span: RoadmapObject, startIndex: Int)? in
            guard object.type == .repeatSpan, object.endMeasureID == measureID,
                  let startIndex = flattenedMeasureIndex(id: object.startMeasureID),
                  startIndex <= endIndex else { return nil }
            return (object, startIndex)
        }.sorted {
            ($0.startIndex, $0.span.id.uuidString) < ($1.startIndex, $1.span.id.uuidString)
        }.map(\.span)
    }

    func repeatSpanIDs(attachedTo measureID: UUID) -> [UUID] {
        roadmapObjects
            .filter {
                $0.type == .repeatSpan
                    && ($0.startMeasureID == measureID || $0.endMeasureID == measureID)
            }
            .map(\.id)
    }

    func endingSpanIDs(attachedTo measureID: UUID) -> [UUID] {
        roadmapObjects
            .filter {
                $0.type.isEnding
                    && ($0.startMeasureID == measureID || $0.endMeasureID == measureID)
            }
            .map(\.id)
    }

    func pointRoadmapMarkerIDs(attachedTo measureID: UUID) -> [UUID] {
        roadmapObjects
            .filter {
                $0.type.isPointMarker
                    && $0.startMeasureID == measureID
                    && $0.endMeasureID == nil
            }
            .map(\.id)
    }

    @discardableResult
    mutating func deleteRepeatSpans(attachedTo measureID: UUID) -> Int {
        let repeatSpanIDs = repeatSpanIDs(attachedTo: measureID)
        guard !repeatSpanIDs.isEmpty else {
            return 0
        }

        let repeatSpanIDSet = Set(repeatSpanIDs)
        roadmapObjects.removeAll { repeatSpanIDSet.contains($0.id) }
        for repeatSpanID in repeatSpanIDs {
            removeRoadmapObjectIDFromMeasures(repeatSpanID)
        }
        clearRoadmapLinks(toDeletedRoadmapObjectIDs: repeatSpanIDSet)
        updatedAt = .now
        return repeatSpanIDs.count
    }

    @discardableResult
    mutating func deleteEndingSpans(attachedTo measureID: UUID) -> Int {
        let endingSpanIDs = endingSpanIDs(attachedTo: measureID)
        guard !endingSpanIDs.isEmpty else {
            return 0
        }

        let endingSpanIDSet = Set(endingSpanIDs)
        roadmapObjects.removeAll { endingSpanIDSet.contains($0.id) }
        for endingSpanID in endingSpanIDs {
            removeRoadmapObjectIDFromMeasures(endingSpanID)
        }
        clearRoadmapLinks(toDeletedRoadmapObjectIDs: endingSpanIDSet)
        updatedAt = .now
        return endingSpanIDs.count
    }

    @discardableResult
    mutating func deletePointRoadmapMarkers(attachedTo measureID: UUID) -> Int {
        let markerIDs = pointRoadmapMarkerIDs(attachedTo: measureID)
        guard !markerIDs.isEmpty else {
            return 0
        }

        let markerIDSet = Set(markerIDs)
        roadmapObjects.removeAll { markerIDSet.contains($0.id) }
        for markerID in markerIDs {
            removeRoadmapObjectIDFromMeasures(markerID)
        }
        clearRoadmapLinks(toDeletedRoadmapObjectIDs: markerIDSet)
        updatedAt = .now
        return markerIDs.count
    }

    func measure(id: UUID) -> Measure? {
        measureLocation(id: id).map { systems[$0.systemIndex].measures[$0.measureIndex] }
    }

    func measureLocation(id: UUID) -> (systemIndex: Int, measureIndex: Int)? {
        for (systemIndex, system) in systems.enumerated() {
            if let measureIndex = system.measures.firstIndex(where: { $0.id == id }) {
                return (systemIndex, measureIndex)
            }
        }

        return nil
    }

    private func chordEventLocation(id: UUID) -> (systemIndex: Int, measureIndex: Int, chordIndex: Int)? {
        for (systemIndex, system) in systems.enumerated() {
            for (measureIndex, measure) in system.measures.enumerated() {
                if let chordIndex = measure.chordEvents.firstIndex(where: { $0.id == id }) {
                    return (systemIndex, measureIndex, chordIndex)
                }
            }
        }

        return nil
    }

    private mutating func ensureInitialSystem() {
        guard systems.isEmpty else {
            return
        }

        systems = [
            ChartSystem(
                id: UUID(),
                index: 0,
                spacingMode: .automatic,
                lineBreakRule: .automatic,
                measures: []
            )
        ]
    }

    private static func makeMeasure(
        index: Int,
        authoringState: MeasureAuthoringState,
        barlineAfter: BarlineType = .single,
        beatGridPreset: BeatGridPreset = .simple
    ) -> Measure {
        Measure(
            id: UUID(),
            index: index,
            meterOverride: nil,
            beatGridPreset: beatGridPreset,
            barlineAfter: barlineAfter,
            chordEvents: [],
            cueTextIDs: [],
            roadmapObjectIDs: [],
            authoringState: authoringState
        )
    }

    private static func makeInitialMeasures(
        count: Int,
        measureDefaults: ChartLayoutMeasureDefaults
    ) -> [Measure] {
        let normalizedCount = max(1, count)
        return (1...normalizedCount).map { index in
            Self.makeMeasure(
                index: index,
                authoringState: index == normalizedCount ? .open : .committed,
                beatGridPreset: measureDefaults.beatGridPreset
            )
        }
    }

    private func openMeasureLocation() -> (systemIndex: Int, measureIndex: Int)? {
        for systemIndex in systems.indices.reversed() {
            if let measureIndex = systems[systemIndex].measures.lastIndex(where: { $0.authoringState == .open }) {
                return (systemIndex, measureIndex)
            }
        }

        return nil
    }

    private func lastMeasureLocation() -> (systemIndex: Int, measureIndex: Int)? {
        guard let systemIndex = systems.indices.last,
              let measureIndex = systems[systemIndex].measures.indices.last else {
            return nil
        }

        return (systemIndex, measureIndex)
    }

    private func isBlankOpenMeasure(
        at location: (systemIndex: Int, measureIndex: Int)
    ) -> Bool {
        let measure = systems[location.systemIndex].measures[location.measureIndex]
        guard measure.authoringState == .open else {
            return false
        }

        return !measure.isExplicitlyAddedOpenMeasure
            && measure.chordEvents.isEmpty
            && measure.rhythmMap == nil
            && measure.handwrittenRhythmicNotationData == nil
            && measure.cueTextIDs.isEmpty
            && measure.roadmapObjectIDs.isEmpty
            && !hasFreeInkArticulations(in: [measure.id])
    }

    private var simpleSystemMeasureCap: Int {
        layoutStyle.profile.measureDefaults.maximumMeasuresPerSystem ?? Int.max
    }

    private var supportsManualSystemBreaks: Bool {
        layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet
    }

    private func currentForcedSystemBreakStartIDs() -> Set<UUID> {
        Set(
            systems
                .dropFirst()
                .filter { $0.lineBreakRule == .forced }
                .compactMap(\.measures.first?.id)
        )
    }

    private func currentPageBreakStartIDs() -> Set<UUID> {
        Set(
            systems
                .dropFirst()
                .filter(\.startsNewPage)
                .compactMap(\.measures.first?.id)
        )
    }

    private mutating func removeMeasure(
        at location: (systemIndex: Int, measureIndex: Int)
    ) {
        let removalIndex = flattenedMeasureIndex(for: location)
        removeMeasures(in: removalIndex..<(removalIndex + 1))
    }

    private func canClearFirstMeasureTrailingBarline(
        at location: (systemIndex: Int, measureIndex: Int)
    ) -> Bool {
        !usesPaperMeasureLayout && flattenedMeasureIndex(for: location) == 0
            && systems[location.systemIndex].measures[location.measureIndex].barlineAfter != .single
    }

    private mutating func removeMeasures(in removalRange: Range<Int>) {
        var flattenedMeasures = measures
        let clampedLowerBound = min(max(removalRange.lowerBound, 0), flattenedMeasures.count)
        let clampedUpperBound = min(max(removalRange.upperBound, clampedLowerBound), flattenedMeasures.count)
        guard clampedLowerBound < clampedUpperBound else {
            return
        }

        let removedMeasures = Array(flattenedMeasures[clampedLowerBound..<clampedUpperBound])
        let removedIDs = Set(removedMeasures.map(\.id))
        preserveSimpleArticulationSourcesBeforeEditing(measureIDs: removedIDs)
        detachSimpleArticulations(chordIDs: Set(removedMeasures.flatMap(\.chordEvents).map(\.id)),
            measureIDs: removedIDs)
        flattenedMeasures.removeSubrange(clampedLowerBound..<clampedUpperBound)
        for removedMeasure in removedMeasures {
            removeAnnotations(attachedTo: removedMeasure, fromRemainingMeasures: &flattenedMeasures)
        }
        flattenedMeasures = paperMeasuresClosingDeletedIntervals(flattenedMeasures, removing: removedIDs)
        rebuildSystems(using: flattenedMeasures)
        reanchorSimpleArticulationsToExistingChords()
    }

    private mutating func normalizeSystemIndices() {
        for systemIndex in systems.indices {
            systems[systemIndex].index = systemIndex
        }
    }

    private mutating func appendPreparedMeasure(_ newMeasure: Measure) {
        insertPreparedMeasure(newMeasure, after: lastMeasureLocation())
    }

    private mutating func insertPreparedMeasure(_ newMeasure: Measure, at insertionIndex: Int) {
        ensureInitialSystem()
        var flattenedMeasures = measures
        let clampedIndex = min(max(insertionIndex, 0), flattenedMeasures.count)
        flattenedMeasures.insert(newMeasure, at: clampedIndex)
        rebuildSystems(using: flattenedMeasures)
    }

    private mutating func insertPreparedMeasures(_ newMeasures: [Measure], at insertionIndex: Int) {
        guard !newMeasures.isEmpty else {
            return
        }

        ensureInitialSystem()
        var flattenedMeasures = measures
        let clampedIndex = min(max(insertionIndex, 0), flattenedMeasures.count)
        flattenedMeasures.insert(contentsOf: newMeasures, at: clampedIndex)
        rebuildSystems(using: flattenedMeasures)
    }

    private mutating func insertPreparedMeasure(
        _ newMeasure: Measure,
        after location: (systemIndex: Int, measureIndex: Int)?
    ) {
        ensureInitialSystem()
        let insertionIndex = location.map { flattenedMeasureIndex(for: $0) + 1 } ?? measures.count
        var flattenedMeasures = measures
        flattenedMeasures.insert(newMeasure, at: min(max(insertionIndex, 0), flattenedMeasures.count))
        rebuildSystems(using: flattenedMeasures)
    }

    private func flattenedMeasureIndex(
        for location: (systemIndex: Int, measureIndex: Int)
    ) -> Int {
        let precedingMeasureCount = systems[..<location.systemIndex]
            .reduce(into: 0) { partialResult, system in
                partialResult += system.measures.count
            }

        return precedingMeasureCount + location.measureIndex
    }

    private func flattenedMeasureIndex(id measureID: UUID) -> Int? {
        measureLocation(id: measureID).map { flattenedMeasureIndex(for: $0) }
    }

    private func deletionRange(from startMeasureID: UUID, through endMeasureID: UUID) -> Range<Int>? {
        guard let startIndex = flattenedMeasureIndex(id: startMeasureID),
              let endIndex = flattenedMeasureIndex(id: endMeasureID) else {
            return nil
        }

        let lowerBound = min(startIndex, endIndex)
        let upperBound = max(startIndex, endIndex) + 1
        return lowerBound..<upperBound
    }

    private mutating func attachCueText(_ cueTextID: UUID, to measureID: UUID) {
        guard let location = measureLocation(id: measureID),
              !systems[location.systemIndex].measures[location.measureIndex].cueTextIDs.contains(cueTextID) else {
            return
        }

        systems[location.systemIndex].measures[location.measureIndex].cueTextIDs.append(cueTextID)
    }

    private mutating func removeCueTextIDFromMeasures(_ cueTextID: UUID) {
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                systems[systemIndex].measures[measureIndex].cueTextIDs.removeAll { $0 == cueTextID }
            }
        }
    }

    private mutating func attachRoadmapObject(_ roadmapObjectID: UUID, to measureID: UUID) {
        guard let location = measureLocation(id: measureID),
              !systems[location.systemIndex].measures[location.measureIndex].roadmapObjectIDs.contains(roadmapObjectID) else {
            return
        }

        systems[location.systemIndex].measures[location.measureIndex].roadmapObjectIDs.append(roadmapObjectID)
    }

    private mutating func removeRoadmapObjectIDFromMeasures(_ roadmapObjectID: UUID) {
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                systems[systemIndex].measures[measureIndex].roadmapObjectIDs.removeAll { $0 == roadmapObjectID }
            }
        }
    }

    private func canLinkRoadmapObject(_ source: RoadmapObject, to targetID: UUID) -> Bool {
        guard let target = roadmapObject(id: targetID) else {
            return false
        }

        return canLinkRoadmapObject(source, to: target)
    }

    private func canLinkRoadmapObject(_ source: RoadmapObject, to target: RoadmapObject) -> Bool {
        source.id != target.id
            && source.type.isPointMarker
            && target.type.isPointMarker
            && source.endMeasureID == nil
            && target.endMeasureID == nil
            && source.type.linkTargetTypes.contains(target.type)
    }

    private func suggestedRoadmapTargetID(for source: RoadmapObject) -> UUID? {
        guard source.type.isPointMarker,
              !source.type.linkTargetTypes.isEmpty,
              let sourceLocation = measureLocation(id: source.startMeasureID) else {
            return nil
        }

        let sourceMeasureIndex = flattenedMeasureIndex(for: sourceLocation)
        let candidates = roadmapObjects.compactMap { candidate -> (id: UUID, distance: Int, isPreferredDirection: Bool)? in
            guard canLinkRoadmapObject(source, to: candidate),
                  let targetLocation = measureLocation(id: candidate.startMeasureID) else {
                return nil
            }

            let targetMeasureIndex = flattenedMeasureIndex(for: targetLocation)
            let distance = abs(targetMeasureIndex - sourceMeasureIndex)
            let isPreferredDirection: Bool
            switch source.type.linkTargetSearchDirection {
            case .before:
                isPreferredDirection = targetMeasureIndex < sourceMeasureIndex
            case .after:
                isPreferredDirection = targetMeasureIndex > sourceMeasureIndex
            case .nearest:
                isPreferredDirection = true
            }

            return (candidate.id, distance, isPreferredDirection)
        }

        return candidates
            .sorted {
                if $0.isPreferredDirection != $1.isPreferredDirection {
                    return $0.isPreferredDirection && !$1.isPreferredDirection
                }

                return $0.distance < $1.distance
            }
            .first?
            .id
    }

    private mutating func clearRoadmapLinks(toDeletedRoadmapObjectIDs deletedIDs: Set<UUID>) {
        guard !deletedIDs.isEmpty else {
            return
        }

        for roadmapObjectIndex in roadmapObjects.indices
            where roadmapObjects[roadmapObjectIndex].linkedTargetID.map(deletedIDs.contains) == true {
            roadmapObjects[roadmapObjectIndex].linkedTargetID = nil
        }
    }

    private mutating func removeAnnotations(
        attachedTo removedMeasure: Measure,
        fromRemainingMeasures remainingMeasures: inout [Measure]
    ) {
        let removedMeasureID = removedMeasure.id
        var removedCueTextIDs = Set(removedMeasure.cueTextIDs)
        removedCueTextIDs.formUnion(
            cueTexts
                .filter { $0.anchorMeasureID == removedMeasureID }
                .map(\.id)
        )

        var removedRoadmapObjectIDs = Set(removedMeasure.roadmapObjectIDs)
        removedRoadmapObjectIDs.formUnion(
            roadmapObjects
                .filter {
                    $0.startMeasureID == removedMeasureID
                        || $0.endMeasureID == removedMeasureID
                }
                .map(\.id)
        )

        sectionLabels.removeAll { $0.anchorMeasureID == removedMeasureID }
        cueTexts.removeAll {
            $0.anchorMeasureID == removedMeasureID || removedCueTextIDs.contains($0.id)
        }
        roadmapObjects.removeAll { removedRoadmapObjectIDs.contains($0.id) }
        clearRoadmapLinks(toDeletedRoadmapObjectIDs: removedRoadmapObjectIDs)

        for measureIndex in remainingMeasures.indices {
            remainingMeasures[measureIndex].cueTextIDs.removeAll { removedCueTextIDs.contains($0) }
            remainingMeasures[measureIndex].roadmapObjectIDs.removeAll { removedRoadmapObjectIDs.contains($0) }
        }
    }

    private mutating func reanchorAnnotations(from sourceMeasureID: UUID, to targetMeasureID: UUID) {
        for sectionLabelIndex in sectionLabels.indices
            where sectionLabels[sectionLabelIndex].anchorMeasureID == sourceMeasureID {
            sectionLabels[sectionLabelIndex].anchorMeasureID = targetMeasureID
        }

        for cueTextIndex in cueTexts.indices where cueTexts[cueTextIndex].anchorMeasureID == sourceMeasureID {
            cueTexts[cueTextIndex].anchorMeasureID = targetMeasureID
        }

        for roadmapObjectIndex in roadmapObjects.indices {
            if roadmapObjects[roadmapObjectIndex].startMeasureID == sourceMeasureID {
                roadmapObjects[roadmapObjectIndex].startMeasureID = targetMeasureID
            }
            if roadmapObjects[roadmapObjectIndex].endMeasureID == sourceMeasureID {
                roadmapObjects[roadmapObjectIndex].endMeasureID = targetMeasureID
            }
        }

        for freehandSymbolIndex in freehandSymbols.indices
            where freehandSymbols[freehandSymbolIndex].anchorMeasureID == sourceMeasureID {
            freehandSymbols[freehandSymbolIndex].anchorMeasureID = targetMeasureID
        }
    }

    private func effectiveMeter(for measure: Measure) -> Meter {
        measure.meterOverride ?? defaultMeter
    }

    private mutating func transposeKeyChanges(by semitones: Int) {
        let normalizedSemitones = Self.normalizedChordTranspositionSemitones(semitones)
        guard normalizedSemitones != 0 else {
            return
        }

        for keyChangeIndex in keyChanges.indices {
            keyChanges[keyChangeIndex].key = keyChanges[keyChangeIndex].key.transposed(by: normalizedSemitones)
        }
        keyChanges = normalizedKeyChanges(for: measures)
    }

    private mutating func transposeChordEvents(
        by semitones: Int,
        in measureIndices: Range<Int>,
        sourceKeys: [UUID: DocumentKey]
    ) {
        let normalizedSemitones = Self.normalizedChordTranspositionSemitones(semitones)
        guard !measureIndices.isEmpty else {
            return
        }

        let targetKeys = Self.effectiveKeysByMeasureID(in: systems,
            documentKey: documentKey, keyChanges: keyChanges)

        var flattenedMeasureIndex = 0
        for systemIndex in systems.indices {
            for measureIndex in systems[systemIndex].measures.indices {
                defer {
                    flattenedMeasureIndex += 1
                }

                guard measureIndices.contains(flattenedMeasureIndex) else {
                    continue
                }

                let measureID = systems[systemIndex].measures[measureIndex].id
                let targetKey = targetKeys[measureID] ?? documentKey
                let sourceKey = sourceKeys[measureID] ?? targetKey
                guard normalizedSemitones != 0 || sourceKey != targetKey else { continue }
                for chordIndex in systems[systemIndex].measures[measureIndex].chordEvents.indices {
                    let transposedSymbol = systems[systemIndex]
                        .measures[measureIndex]
                        .chordEvents[chordIndex]
                        .symbol
                        .transposedForChartDisplay(by: normalizedSemitones, from: sourceKey, to: targetKey)
                    systems[systemIndex]
                        .measures[measureIndex]
                        .chordEvents[chordIndex]
                        .symbol = transposedSymbol
                    systems[systemIndex]
                        .measures[measureIndex]
                        .chordEvents[chordIndex]
                        .rawInput = transposedSymbol.displayText
                    systems[systemIndex]
                        .measures[measureIndex]
                        .chordEvents[chordIndex]
                        .spellingOverrideKey = nil
                }
            }
        }
    }

    private func keyChangeMeasureIndex(after measureIndex: Int) -> Int? {
        let indexByMeasureID = Dictionary(
            uniqueKeysWithValues: measures.enumerated().map { ($0.element.id, $0.offset) }
        )
        return keyChanges
            .compactMap { indexByMeasureID[$0.measureID] }
            .filter { $0 > measureIndex }
            .min()
    }

    /// Capture provenance before a structural rebuild. Positional templates
    /// cannot carry this intent: an inserted/deleted row can shift their index.
    private struct ImportedFullRowWidthInheritance {
        var sourceRowByMeasureID: [UUID: UUID] = [:]
        var importedSourceRowIDs: Set<UUID> = []
        var paperTrailingInsetBySourceRowID: [UUID: Double] = [:]

        init(systems: [ChartSystem]) {
            for system in systems {
                if system.usesImportedFullRowWidth == true { importedSourceRowIDs.insert(system.id) }
                if let inset = system.paperTrailingInset { paperTrailingInsetBySourceRowID[system.id] = inset }
                for measure in system.measures { sourceRowByMeasureID[measure.id] = system.id }
            }
        }

        func paperTrailingInset(for measures: [Measure]) -> Double? {
            let owners = Set(measures.compactMap { sourceRowByMeasureID[$0.id] })
            guard !owners.isEmpty else { return nil }
            let values = Set(owners.compactMap { paperTrailingInsetBySourceRowID[$0] })
            guard values.count == 1, owners.allSatisfy({ paperTrailingInsetBySourceRowID[$0] != nil }) else {
                return nil
            }
            return values.first
        }

        func intent(for measures: [Measure]) -> Bool? {
            var sourceRowID: UUID?
            for measure in measures {
                // Newly inserted measures can join their existing imported row.
                // A wholly new row has no known owner and remains unmarked.
                guard let owner = sourceRowByMeasureID[measure.id] else { continue }
                guard importedSourceRowIDs.contains(owner),
                      sourceRowID == nil || sourceRowID == owner else { return nil }
                sourceRowID = owner
            }
            return sourceRowID == nil ? nil : true
        }
    }

    private mutating func rebuildSystems(
        using flattenedMeasures: [Measure],
        forcedBreakStartIDsOverride: Set<UUID>? = nil,
        pageBreakStartIDsOverride: Set<UUID>? = nil
    ) {
        ensureInitialSystem()
        let importedRowWidthInheritance = ImportedFullRowWidthInheritance(systems: systems)

        let systemTemplates = systems.map {
            (
                id: $0.id,
                spacingMode: $0.spacingMode,
                lineBreakRule: $0.lineBreakRule,
                startsNewPage: $0.startsNewPage
            )
        }
        keyChanges = normalizedKeyChanges(for: flattenedMeasures)
        let keyChangeMeasureIDs = Set(keyChanges.map(\.measureID))
        keyChangeSystemBreakMeasureIDs.formIntersection(keyChangeMeasureIDs)
        timeSignatureChanges = normalizedTimeSignatureChanges(for: flattenedMeasures)

        var normalizedMeasures = synchronizedMeterOverrides(in: flattenedMeasures)
        for measureIndex in normalizedMeasures.indices {
            normalizedMeasures[measureIndex].index = measureIndex + 1
        }
        if usesPaperMeasureLayout {
            rebuildPaperMeasureSystems(using: normalizedMeasures)
            normalizeAnchorsToSystems()
            return
        }
        if supportsManualSystemBreaks {
            let pageBreakStartIDs = pageBreakStartIDsOverride
                ?? currentPageBreakStartIDs(in: normalizedMeasures)
            let forcedBreakStartIDs = (forcedBreakStartIDsOverride
                ?? currentForcedSystemBreakStartIDs(in: normalizedMeasures))
                .union(pageBreakStartIDs)
            rebuildManualSystemBreakSystems(
                using: normalizedMeasures,
                systemTemplates: systemTemplates,
                forcedBreakStartIDs: forcedBreakStartIDs,
                pageBreakStartIDs: pageBreakStartIDs,
                measureCap: layoutStyle == .simpleChordSheet ? simpleSystemMeasureCap : nil,
                importedRowWidthInheritance: importedRowWidthInheritance
            )
            return
        }

        if normalizedMeasures.isEmpty {
            let template = systemTemplates.first ?? (
                UUID(),
                SpacingMode.automatic,
                LineBreakRule.automatic,
                false
            )
            systems = [
                ChartSystem(
                    id: template.0,
                    index: 0,
                    spacingMode: template.1,
                    lineBreakRule: template.2,
                    startsNewPage: false,
                    measures: []
                )
            ]
            normalizeSystemIndices()
            normalizeAnchorsToSystems()
            return
        }

        let pageBreakStartIDs = pageBreakStartIDsOverride
            ?? currentPageBreakStartIDs(in: normalizedMeasures)
        let forcedBreakStartIDs = (forcedBreakStartIDsOverride ?? keyChangeSystemBreakMeasureIDs)
            .union(pageBreakStartIDs)
        var rebuiltSystems: [ChartSystem] = []
        var cursor = 0
        var systemIndex = 0
        while cursor < normalizedMeasures.count {
            var chunkEnd = min(cursor + 4, normalizedMeasures.count)
            if cursor + 1 < chunkEnd,
               let forcedBreakIndex = (cursor + 1..<chunkEnd).first(where: {
                   forcedBreakStartIDs.contains(normalizedMeasures[$0].id)
               }) {
                chunkEnd = forcedBreakIndex
            }
            let measuresChunk = Array(normalizedMeasures[cursor..<chunkEnd])
            let template = systemTemplates.indices.contains(systemIndex)
                ? systemTemplates[systemIndex]
                : (UUID(), SpacingMode.automatic, LineBreakRule.automatic, false)
            let firstMeasureID = measuresChunk.first?.id
            let lineBreakRule: LineBreakRule = {
                guard systemIndex > 0,
                      let firstMeasureID,
                      forcedBreakStartIDs.contains(firstMeasureID) else {
                    return .automatic
                }

                return .forced
            }()
            let startsNewPage = systemIndex > 0
                && firstMeasureID.map(pageBreakStartIDs.contains) == true

            rebuiltSystems.append(
                ChartSystem(
                    id: template.0,
                    index: systemIndex,
                    spacingMode: template.1,
                    lineBreakRule: lineBreakRule,
                    startsNewPage: startsNewPage,
                    measures: measuresChunk,
                    usesImportedFullRowWidth: importedRowWidthInheritance.intent(for: measuresChunk),
                    paperTrailingInset: importedRowWidthInheritance.paperTrailingInset(for: measuresChunk)
                )
            )
            cursor = chunkEnd
            systemIndex += 1
        }

        systems = rebuiltSystems
        normalizeSystemIndices()
        normalizeAnchorsToSystems()
    }

    private func currentForcedSystemBreakStartIDs(in normalizedMeasures: [Measure]) -> Set<UUID> {
        let measureIDs = Set(normalizedMeasures.map(\.id))
        return Set(
            systems
                .dropFirst()
                .filter { $0.lineBreakRule == .forced }
                .compactMap { system in
                    system.measures.first { measureIDs.contains($0.id) }?.id
                }
        )
    }

    private func currentPageBreakStartIDs(in normalizedMeasures: [Measure]) -> Set<UUID> {
        let measureIDs = Set(normalizedMeasures.map(\.id))
        return Set(
            systems
                .dropFirst()
                .filter(\.startsNewPage)
                .compactMap { system in
                    system.measures.first { measureIDs.contains($0.id) }?.id
                }
        )
    }

    private mutating func rebuildManualSystemBreakSystems(
        using normalizedMeasures: [Measure],
        systemTemplates: [
            (
                id: UUID,
                spacingMode: SpacingMode,
                lineBreakRule: LineBreakRule,
                startsNewPage: Bool
            )
        ],
        forcedBreakStartIDs: Set<UUID>,
        pageBreakStartIDs: Set<UUID>,
        measureCap: Int?,
        importedRowWidthInheritance: ImportedFullRowWidthInheritance
    ) {
        let defaultSpacingMode = layoutStyle.profile.measureDefaults.systemSpacingMode
        var rebuiltSystems: [ChartSystem] = []
        var currentMeasures: [Measure] = []
        var currentLineBreakRule: LineBreakRule = .automatic

        func flushCurrentSystem() {
            guard !currentMeasures.isEmpty else {
                return
            }

            let systemIndex = rebuiltSystems.count
            let template = systemTemplates.indices.contains(systemIndex)
                ? systemTemplates[systemIndex]
                : (UUID(), defaultSpacingMode, currentLineBreakRule, false)
            let firstMeasureID = currentMeasures.first?.id
            let startsNewPage = systemIndex > 0
                && firstMeasureID.map(pageBreakStartIDs.contains) == true
            rebuiltSystems.append(
                ChartSystem(
                    id: template.0,
                    index: systemIndex,
                    spacingMode: template.1,
                    lineBreakRule: systemIndex == 0 ? .automatic : currentLineBreakRule,
                    startsNewPage: startsNewPage,
                    measures: currentMeasures,
                    usesImportedFullRowWidth: importedRowWidthInheritance.intent(for: currentMeasures),
                    paperTrailingInset: importedRowWidthInheritance.paperTrailingInset(for: currentMeasures)
                )
            )
            currentMeasures = []
            currentLineBreakRule = .automatic
        }

        for measure in normalizedMeasures {
            if !currentMeasures.isEmpty && forcedBreakStartIDs.contains(measure.id) {
                flushCurrentSystem()
                currentLineBreakRule = .forced
            }

            if let measureCap,
               !currentMeasures.isEmpty,
               currentMeasures.count >= measureCap {
                flushCurrentSystem()
            }

            currentMeasures.append(measure)
        }

        flushCurrentSystem()

        if rebuiltSystems.isEmpty {
            let template = systemTemplates.first ?? (
                UUID(),
                defaultSpacingMode,
                LineBreakRule.automatic,
                false
            )
            rebuiltSystems = [
                ChartSystem(
                    id: template.0,
                    index: 0,
                    spacingMode: template.1,
                    lineBreakRule: .automatic,
                    startsNewPage: false,
                    measures: []
                )
            ]
        }

        systems = rebuiltSystems
        normalizeSystemIndices()
        normalizeAnchorsToSystems()
    }

    private mutating func ensureMeasuresExist(afterMeasureAt sourceIndex: Int, count requiredFollowingMeasures: Int) {
        guard requiredFollowingMeasures > 0 else {
            return
        }

        while measures.count - sourceIndex - 1 < requiredFollowingMeasures {
            if let lastMeasure = measures.last,
               lastMeasure.authoringState == .open {
                _ = commitOpenMeasure()
            } else {
                _ = appendMeasure(authoringState: .open)
            }
        }
    }

    private mutating func ensureMeasuresExist(startingAtFirstMeasureWithCount requiredMeasureCount: Int) {
        guard requiredMeasureCount > 0 else {
            return
        }

        while measures.count < requiredMeasureCount {
            if let lastMeasure = measures.last,
               lastMeasure.authoringState == .open {
                _ = commitOpenMeasure()
            } else {
                _ = appendMeasure(authoringState: .open)
            }
        }
    }

    private func timeSignatureChange(after measureID: UUID) -> TimeSignatureChange? {
        timeSignatureChanges.first(where: { $0.afterMeasureID == measureID })
    }

    private mutating func setTimeSignatureChange(after measureID: UUID, meter: Meter) {
        timeSignatureChanges.removeAll { $0.afterMeasureID == measureID }
        timeSignatureChanges.append(
            TimeSignatureChange(
                id: UUID(),
                afterMeasureID: measureID,
                meter: meter
            )
        )
    }

    private mutating func removeTimeSignatureChanges(afterMeasureIndexGreaterThan index: Int) {
        let measureIDs = Array(measures.suffix(from: max(index + 1, 0))).map(\.id)
        let measureIDSet = Set(measureIDs)
        timeSignatureChanges.removeAll { measureIDSet.contains($0.afterMeasureID) }
    }

    private mutating func removeTimeSignatureChanges(afterMeasureIndexIn range: Range<Int>) {
        guard !range.isEmpty else {
            return
        }

        let lowerBound = max(range.lowerBound, 0)
        let upperBound = min(range.upperBound, measures.count)
        guard lowerBound < upperBound else {
            return
        }

        let measureIDSet = Set(measures[lowerBound..<upperBound].map(\.id))
        timeSignatureChanges.removeAll { measureIDSet.contains($0.afterMeasureID) }
    }

    private func normalizedTimeSignatureChanges(for flattenedMeasures: [Measure]) -> [TimeSignatureChange] {
        let validMeasureIDs = Set(flattenedMeasures.map(\.id))
        var normalizedChanges: [TimeSignatureChange] = []

        for change in timeSignatureChanges where validMeasureIDs.contains(change.afterMeasureID) {
            normalizedChanges.removeAll { $0.afterMeasureID == change.afterMeasureID }
            normalizedChanges.append(change)
        }

        return normalizedChanges
    }

    private func normalizedKeyChanges(for flattenedMeasures: [Measure]) -> [KeyChange] {
        let validMeasureIDs = Set(flattenedMeasures.map(\.id))
        var normalizedChanges: [KeyChange] = []

        for change in keyChanges where validMeasureIDs.contains(change.measureID) {
            normalizedChanges.removeAll { $0.measureID == change.measureID }
            normalizedChanges.append(change)
        }

        return normalizedChanges
    }

    private func synchronizedMeterOverrides(in flattenedMeasures: [Measure]) -> [Measure] {
        guard !flattenedMeasures.isEmpty else {
            return flattenedMeasures
        }

        let meterByAnchorMeasureID = Dictionary(
            uniqueKeysWithValues: normalizedTimeSignatureChanges(for: flattenedMeasures)
                .map { ($0.afterMeasureID, $0.meter) }
        )

        var activeMeter = defaultMeter
        return flattenedMeasures.enumerated().map { measureIndex, sourceMeasure in
            if measureIndex > 0,
               let changedMeter = meterByAnchorMeasureID[flattenedMeasures[measureIndex - 1].id] {
                activeMeter = changedMeter
            }

            var measure = sourceMeasure
            measure.meterOverride = activeMeter == defaultMeter ? nil : activeMeter
            return measure
        }
    }

    mutating func normalizeAnchorsToSystems() {
        let systemIDByMeasureID = systems.reduce(into: [UUID: UUID]()) { partialResult, system in
            for measure in system.measures {
                partialResult[measure.id] = system.id
            }
        }

        for sectionLabelIndex in sectionLabels.indices {
            guard let systemID = systemIDByMeasureID[sectionLabels[sectionLabelIndex].anchorMeasureID] else {
                continue
            }

            sectionLabels[sectionLabelIndex].anchorSystemID = systemID
        }

        for roadmapObjectIndex in roadmapObjects.indices {
            let startMeasureID = roadmapObjects[roadmapObjectIndex].startMeasureID
            let endMeasureID = roadmapObjects[roadmapObjectIndex].endMeasureID
            let resolvedSystemID = systemIDByMeasureID[startMeasureID]
                ?? endMeasureID.flatMap { systemIDByMeasureID[$0] }

            guard let resolvedSystemID else {
                continue
            }

            roadmapObjects[roadmapObjectIndex].anchorSystemID = resolvedSystemID
        }
    }
}

enum MeasureRhythmReplacementResult: Hashable {
    case applied
    case unchanged
    case missingMeasure
    case missingRhythmMap
    case invalidNoteIndex
    case unsupportedRhythmValue
    case invalidMeterFit(MeasureRhythmMapStatus)

    var didApply: Bool {
        switch self {
        case .applied, .unchanged:
            return true
        case .missingMeasure, .missingRhythmMap, .invalidNoteIndex, .unsupportedRhythmValue, .invalidMeterFit:
            return false
        }
    }
}
