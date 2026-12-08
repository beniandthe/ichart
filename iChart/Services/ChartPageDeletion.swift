import CoreGraphics
import Foundation

struct ChartPageDeletionPage {
    let index: Int
    let measureCount: Int
    let canSelect: Bool
    let reasonText: String?
}

struct ChartPageDeletionReview {
    let chartSnapshot: Chart
    let pageSize: CGSize
    let pageLayout: LeadSheetPageLayout
    let pages: [ChartPageDeletionPage]
    let reasonText: String?
}

struct ChartPageDeletionAssessment {
    let plan: ChartPageDeletionPlan?
    let reasonText: String?
}

struct ChartPageDeletionPlan {
    let chartSnapshot: Chart
    let pageSize: CGSize
    let selectedPageIndices: Set<Int>
    let resultingPageCount: Int
    let removedMeasureIDs: Set<UUID>
    let confirmationText: String
    let layoutNoteText: String?
    fileprivate let candidate: Chart
}

struct ChartPageDeletionUndo {
    let before: Chart
    let expectedAfter: Chart
}

/// A reviewed, explicit deletion of page contents. Page membership comes from
/// rendered source measure IDs, never a guessed number of measures per page.
/// Preparation is pure; only execute applies the confirmed snapshot.
enum ChartPageDeletionPolicy {
    static func review(for chart: Chart, pageSize: CGSize) -> ChartPageDeletionReview {
        if let reason = validationReason(chart, pageSize: pageSize) {
            return invalidReview(chart, pageSize: pageSize, reason: reason)
        }
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        guard let ownership = pageOwnership(chart, layout: layout) else {
            return invalidReview(chart, pageSize: pageSize,
                reason: "The page's measure ownership could not be checked safely.")
        }
        let canSelect = layout.pages.count > 1
        return ChartPageDeletionReview(chartSnapshot: chart, pageSize: pageSize,
            pageLayout: layout, pages: layout.pages.map {
                ChartPageDeletionPage(index: $0.index, measureCount: ownership[$0.index]?.count ?? 0,
                    canSelect: canSelect, reasonText: canSelect ? nil : "Keep at least one page in the chart.")
            }, reasonText: nil)
    }

    static func plan(for chart: Chart, review: ChartPageDeletionReview,
                     selectedPageIndices: Set<Int>) -> ChartPageDeletionAssessment {
        func blocked(_ reason: String) -> ChartPageDeletionAssessment {
            ChartPageDeletionAssessment(plan: nil, reasonText: reason)
        }
        guard chart == review.chartSnapshot else {
            return blocked("The chart changed. Check the pages again before deleting.")
        }
        guard review.reasonText == nil else { return blocked(review.reasonText!) }
        guard !selectedPageIndices.isEmpty else { return blocked("Select the pages you want to delete.") }
        let fresh = self.review(for: chart, pageSize: review.pageSize)
        guard fresh.reasonText == nil,
              let beforeOwnership = pageOwnership(chart, layout: fresh.pageLayout),
              geometryMatches(fresh.pageLayout, review.pageLayout) else {
            return blocked(fresh.reasonText ?? "The page layout changed. Check the pages again.")
        }
        let pageIndices = Set(fresh.pages.map(\.index))
        guard selectedPageIndices.isSubset(of: pageIndices) else {
            return blocked("The selected pages changed. Check the pages again.")
        }
        guard selectedPageIndices.count < pageIndices.count else {
            return blocked("Keep at least one page in the chart.")
        }
        if let reason = displacedArtifactReason(in: fresh.pageLayout) { return blocked(reason) }
        let removed = Set(selectedPageIndices.flatMap { beforeOwnership[$0] ?? [] })
        guard removed.count < chart.measures.count else {
            return blocked("Keep a page with at least one measure in the chart.")
        }
        guard var candidate = contentCandidate(chart, layout: fresh.pageLayout,
            selected: selectedPageIndices, removed: removed) else {
            return blocked("The remaining pages do not have safe measure ownership.")
        }

        // Old page coordinates must not create phantom tail pages while the
        // retained musical geometry is being established. Keep the canonical
        // width metadata; the native remapper checks every ink scope next.
        var geometryChart = candidate
        let originalSpace = geometryChart.pageHandwrittenNotationCoordinateSpace
        geometryChart.freeInkArticulations = []
        geometryChart.pageHandwrittenNotationData = nil
        geometryChart.pageHandwrittenNotationCoordinateSpace = originalSpace
        geometryChart.pageHandwrittenChordData = nil
        var target = LeadSheetPageLayoutEngine.pageLayout(for: geometryChart, pageSize: review.pageSize)
        var stable = false
        for _ in 0..<3 {
            let mapped = ChartPageInkDeletion.remap(original: chart, candidate: candidate,
                deletedPageIndices: selectedPageIndices, before: fresh.pageLayout, after: target)
            guard let mappedChart = mapped.chart else {
                return blocked(mapped.reason ?? "The saved ink could not be moved safely. No pages were deleted.")
            }
            candidate = mappedChart
            let actual = LeadSheetPageLayoutEngine.pageLayout(for: candidate, pageSize: review.pageSize)
            if geometryMatches(actual, target) {
                target = actual
                stable = true
                break
            }
            target = actual
        }
        guard stable, !target.pages.isEmpty,
              pageOwnership(candidate, layout: target) != nil,
              validationReason(candidate, pageSize: review.pageSize) == nil else {
            return blocked("The remaining content needs another layout check. No pages were deleted.")
        }
        if let reason = displacedArtifactReason(in: target) { return blocked(reason) }
        let numbers = selectedPageIndices.sorted().map { String($0 + 1) }.joined(separator: ", ")
        let noun = selectedPageIndices.count == 1 ? "page" : "pages"
        let remainingNoun = target.pages.count == 1 ? "page" : "pages"
        let text = "Delete \(noun) \(numbers)? All music, text and ink on the selected \(noun) will be removed. "
            + "The chart title, credits, style and handwritten header are kept. "
            + "The remaining content will close up into \(target.pages.count) \(remainingNoun)."
        return ChartPageDeletionAssessment(plan: ChartPageDeletionPlan(chartSnapshot: chart,
            pageSize: review.pageSize, selectedPageIndices: selectedPageIndices,
            resultingPageCount: target.pages.count, removedMeasureIDs: removed,
            confirmationText: text,
            layoutNoteText: "The first page keeps the chart header. Remaining rows may flow onto another page to fit.",
            candidate: candidate), reasonText: nil)
    }

    static func execute(in chart: inout Chart, plan: ChartPageDeletionPlan) -> ChartPageDeletionUndo? {
        guard chart == plan.chartSnapshot else { return nil }
        // Recheck the immutable source/layout before applying a previously
        // confirmed plan. No externally supplied candidate can enter this API.
        let current = review(for: chart, pageSize: plan.pageSize)
        guard current.reasonText == nil,
              let ownership = pageOwnership(chart, layout: current.pageLayout),
              !plan.selectedPageIndices.isEmpty,
              plan.selectedPageIndices.isSubset(of: Set(current.pages.map(\.index))),
              plan.selectedPageIndices.count < current.pages.count,
              Set(plan.selectedPageIndices.flatMap { ownership[$0] ?? [] }) == plan.removedMeasureIDs else {
            return nil
        }
        let before = chart
        var after = plan.candidate
        after.updatedAt = .now
        chart = after
        return ChartPageDeletionUndo(before: before, expectedAfter: after)
    }

    static func undo(in chart: inout Chart, undo: ChartPageDeletionUndo) -> Bool {
        guard chart == undo.expectedAfter else { return false }
        chart = undo.before
        chart.updatedAt = .now
        return true
    }

    private static func contentCandidate(_ original: Chart, layout: LeadSheetPageLayout,
        selected: Set<Int>, removed: Set<UUID>) -> Chart? {
        let measures = original.measures
        let values = Dictionary(uniqueKeysWithValues: measures.map { ($0.id, $0) })
        let owners = Dictionary(uniqueKeysWithValues: original.systems.flatMap { system in
            system.measures.map { ($0.id, system) }
        })
        let rendered = Dictionary(uniqueKeysWithValues: layout.systems.map { ($0.id, $0) })
        var systems: [ChartSystem] = []
        var usedSystemIDs: Set<UUID> = []
        var retainedPageCount = 0
        for page in layout.pages where !selected.contains(page.index) {
            var firstOnPage = true
            for rowID in page.systemIDs {
                guard let row = rendered[rowID] else { return nil }
                let ids = row.measures.compactMap(\.sourceMeasureID).filter { !removed.contains($0) }
                guard !ids.isEmpty else { continue }
                guard let first = ids.first, let template = owners[first] else { return nil }
                var id = template.id
                if usedSystemIDs.contains(id) { id = first }
                guard usedSystemIDs.insert(id).inserted else { return nil }
                let rowMeasures = ids.compactMap { values[$0] }
                guard rowMeasures.count == ids.count else { return nil }
                systems.append(ChartSystem(id: id, index: systems.count,
                    spacingMode: template.spacingMode,
                    lineBreakRule: systems.isEmpty ? .automatic : .forced,
                    startsNewPage: firstOnPage && retainedPageCount > 0,
                    measures: rowMeasures,
                    usesImportedFullRowWidth: ids.allSatisfy { owners[$0]?.usesImportedFullRowWidth == true }
                        ? true : nil))
                firstOnPage = false
            }
            if !firstOnPage { retainedPageCount += 1 }
        }
        guard !systems.isEmpty else { return nil }
        var candidate = original
        candidate.systems = systems
        let retainedIDs = Set(candidate.measures.map(\.id))
        guard candidate.measures.map(\.id) == measures.filter { retainedIDs.contains($0.id) }.map(\.id),
              retainedIDs.count + removed.count == measures.count else { return nil }
        let newOwners = Dictionary(uniqueKeysWithValues: systems.flatMap { row in row.measures.map { ($0.id, row.id) } })
        candidate.sectionLabels = original.sectionLabels.compactMap { value in
            guard let systemID = newOwners[value.anchorMeasureID] else { return nil }
            var label = value
            label.anchorSystemID = systemID
            return label
        }
        candidate.cueTexts = original.cueTexts.filter { retainedIDs.contains($0.anchorMeasureID) }
        candidate.freehandSymbols = original.freehandSymbols.filter { retainedIDs.contains($0.anchorMeasureID) }
        let ordinals = Dictionary(uniqueKeysWithValues: measures.enumerated().map { ($0.element.id, $0.offset) })
        candidate.roadmapObjects = original.roadmapObjects.compactMap { value in
            var object = value
            let ranged = object.type == .repeatSpan || object.type.isEnding
            if ranged, let end = object.endMeasureID,
               let startIndex = ordinals[object.startMeasureID], let endIndex = ordinals[end] {
                let survivors = measures[startIndex...endIndex].filter { retainedIDs.contains($0.id) }
                guard let first = survivors.first, let last = survivors.last else { return nil }
                object.startMeasureID = first.id
                object.endMeasureID = last.id
            } else if !retainedIDs.contains(object.startMeasureID) { return nil }
            if let end = object.endMeasureID, !retainedIDs.contains(end) { object.endMeasureID = nil }
            object.anchorSystemID = newOwners[object.startMeasureID]
            return object
        }
        let roadIDs = Set(candidate.roadmapObjects.map(\.id))
        for index in candidate.roadmapObjects.indices {
            if let target = candidate.roadmapObjects[index].linkedTargetID, !roadIDs.contains(target) {
                candidate.roadmapObjects[index].linkedTargetID = nil
            }
        }
        let cueIDs = Set(candidate.cueTexts.map(\.id))
        let oldKeys = Chart.effectiveKeysByMeasureID(in: original.systems,
            documentKey: original.documentKey, keyChanges: original.keyChanges)
        guard let first = candidate.measures.first, let firstKey = oldKeys[first.id] else { return nil }
        candidate.documentKey = firstKey
        let oldMeters = Dictionary(uniqueKeysWithValues: measures.map {
            ($0.id, $0.resolvedMeter(defaultMeter: original.defaultMeter))
        })
        guard let firstMeter = oldMeters[first.id] else { return nil }
        candidate.defaultMeter = firstMeter
        candidate.keyChanges = []
        candidate.timeSignatureChanges = []
        candidate.keyChangeSystemBreakMeasureIDs.formIntersection(retainedIDs)
        var activeKey = firstKey
        var activeMeter = firstMeter
        var previousID: UUID?
        var index = 0
        for row in candidate.systems.indices {
            for cell in candidate.systems[row].measures.indices {
                var measure = candidate.systems[row].measures[cell]
                guard let key = oldKeys[measure.id], let meter = oldMeters[measure.id] else { return nil }
                if key != activeKey {
                    let previous = original.keyChanges.first { $0.measureID == measure.id && $0.key == key }
                    candidate.keyChanges.append(previous ?? KeyChange(id: measure.id, measureID: measure.id, key: key))
                }
                if meter != activeMeter, let previousID {
                    let previous = original.timeSignatureChanges.first {
                        $0.afterMeasureID == previousID && $0.meter == meter
                    }
                    candidate.timeSignatureChanges.append(previous ?? TimeSignatureChange(
                        id: measure.id, afterMeasureID: previousID, meter: meter))
                }
                measure.index = index + 1
                measure.paperLayout?.rowIndex = row
                measure.meterOverride = meter == firstMeter ? nil : meter
                measure.cueTextIDs = measure.cueTextIDs.filter(cueIDs.contains)
                measure.roadmapObjectIDs = measure.roadmapObjectIDs.filter(roadIDs.contains)
                for cue in candidate.cueTexts where cue.anchorMeasureID == measure.id && !measure.cueTextIDs.contains(cue.id) {
                    measure.cueTextIDs.append(cue.id)
                }
                for object in candidate.roadmapObjects
                    where (object.startMeasureID == measure.id || object.endMeasureID == measure.id)
                        && !measure.roadmapObjectIDs.contains(object.id) {
                    measure.roadmapObjectIDs.append(object.id)
                }
                candidate.systems[row].measures[cell] = measure
                activeKey = key
                activeMeter = meter
                previousID = measure.id
                index += 1
            }
        }
        return candidate
    }

    private static func validationReason(_ chart: Chart, pageSize: CGSize) -> String? {
        guard pageSize.width.isFinite, pageSize.height.isFinite,
              pageSize.width > 0, pageSize.height > 0 else { return "The page size could not be checked safely." }
        guard chart.hasCompletedInitialSetup else { return "Finish chart setup first." }
        let measures = chart.measures
        let measureIDs = Set(measures.map(\.id))
        let systemIDs = Set(chart.systems.map(\.id))
        guard !measures.isEmpty, measureIDs.count == measures.count,
              systemIDs.count == chart.systems.count else { return "The chart has ambiguous measure or row ownership." }
        let eventIDs = measures.flatMap { $0.chordEvents.map(\.id) + $0.pitchedNoteEvents.map(\.id) }
        guard Set(eventIDs).count == eventIDs.count else { return "The chart has ambiguous musical event ownership." }
        let cueIDs = Set(chart.cueTexts.map(\.id))
        let roadIDs = Set(chart.roadmapObjects.map(\.id))
        guard cueIDs.count == chart.cueTexts.count, roadIDs.count == chart.roadmapObjects.count,
              Set(chart.sectionLabels.map(\.id)).count == chart.sectionLabels.count,
              Set(chart.freehandSymbols.map(\.id)).count == chart.freehandSymbols.count,
              Set(chart.freeInkArticulations.map(\.id)).count == chart.freeInkArticulations.count else {
            return "Saved markings have ambiguous ownership. No pages were deleted."
        }
        let ordinals = Dictionary(uniqueKeysWithValues: measures.enumerated().map { ($0.element.id, $0.offset) })
        guard chart.cueTexts.allSatisfy({ measureIDs.contains($0.anchorMeasureID) }),
              chart.sectionLabels.allSatisfy({ measureIDs.contains($0.anchorMeasureID) && systemIDs.contains($0.anchorSystemID) }),
              chart.freehandSymbols.allSatisfy({ measureIDs.contains($0.anchorMeasureID) }),
              chart.keyChanges.allSatisfy({ measureIDs.contains($0.measureID) }),
              chart.keyChangeSystemBreakMeasureIDs.isSubset(of: measureIDs),
              chart.timeSignatureChanges.allSatisfy({ measureIDs.contains($0.afterMeasureID) }),
              measures.allSatisfy({ Set($0.cueTextIDs).isSubset(of: cueIDs)
                  && Set($0.roadmapObjectIDs).isSubset(of: roadIDs) }) else {
            return "A saved chart marking refers to a missing measure or row. No pages were deleted."
        }
        for object in chart.roadmapObjects {
            guard let start = ordinals[object.startMeasureID],
                  object.anchorSystemID.map(systemIDs.contains) ?? true,
                  object.linkedTargetID.map(roadIDs.contains) ?? true else {
                return "A repeat or form marking has an unknown owner. No pages were deleted."
            }
            if let endID = object.endMeasureID {
                guard let end = ordinals[endID], end >= start else {
                    return "A repeat or ending range could not be checked safely."
                }
            } else if object.type == .repeatSpan || object.type.isEnding {
                return "A repeat or ending is missing its last measure. No pages were deleted."
            }
        }
        guard chart.defaultMeter.numerator > 0, chart.defaultMeter.denominator > 0,
              measures.allSatisfy({ $0.resolvedMeter(defaultMeter: chart.defaultMeter).numerator > 0
                  && $0.resolvedMeter(defaultMeter: chart.defaultMeter).denominator > 0 }) else {
            return "The chart's time signatures could not be checked safely."
        }
        return nil
    }

    private static func pageOwnership(_ chart: Chart, layout: LeadSheetPageLayout) -> [Int: [UUID]]? {
        guard !layout.pages.isEmpty,
              layout.pages.map(\.index) == Array(layout.pages.indices),
              Set(layout.systems.map(\.id)).count == layout.systems.count else { return nil }
        let systems = Dictionary(uniqueKeysWithValues: layout.systems.map { ($0.id, $0) })
        let claimedSystems = layout.pages.flatMap(\.systemIDs)
        guard Set(claimedSystems).count == claimedSystems.count,
              Set(claimedSystems) == Set(systems.keys),
              layout.pages.allSatisfy({ valid($0.frame) }) else { return nil }
        var result: [Int: [UUID]] = [:]
        var ordered: [UUID] = []
        for page in layout.pages {
            var ids: [UUID] = []
            for id in page.systemIDs {
                guard let system = systems[id], valid(system.frame) else { return nil }
                for measure in system.measures {
                    guard valid(measure.frame), valid(measure.staffFrame) else { return nil }
                    if let id = measure.sourceMeasureID { ids.append(id) }
                }
            }
            result[page.index] = ids
            ordered.append(contentsOf: ids)
        }
        guard ordered == chart.measures.map(\.id), Set(ordered).count == ordered.count else { return nil }
        return result
    }

    private static func displacedArtifactReason(in layout: LeadSheetPageLayout) -> String? {
        let pageBySystem = Dictionary(uniqueKeysWithValues: layout.pages.flatMap { page in
            page.systemIDs.map { ($0, page.frame) }
        })
        for row in layout.systems {
            guard let page = pageBySystem[row.id] else {
                return "A text or form marking has an unknown page. No pages were deleted."
            }
            // Ending spans have one segment per row. A multi-page range is
            // valid; an individual segment displaced off its own page is not.
            var frames = row.endingLayouts.map(\.occupiedFrame)
            frames += row.roadmapMarkerLayouts.map {
                $0.frame.union(LeadSheetRoadmapMarkerLabelGeometry.labelFrame(for: $0))
            }
            if row.sectionText != nil, let frame = row.sectionTextFrame { frames.append(frame) }
            if row.roadmapText != nil, let frame = row.roadmapTextFrame { frames.append(frame) }
            frames += row.measures.flatMap { $0.cueTextLayouts.map(\.frame) }
            for frame in frames {
                guard valid(frame), frame.minY >= page.minY - 0.01,
                      frame.maxY <= page.maxY + 0.01 else {
                    return "A text or form marking crosses onto another page. Move it back onto its measure's page before deleting pages."
                }
            }
        }
        return nil
    }

    private static func geometryMatches(_ lhs: LeadSheetPageLayout, _ rhs: LeadSheetPageLayout) -> Bool {
        guard lhs.paperFrame == rhs.paperFrame, lhs.header == rhs.header,
              lhs.pages.map(\.frame) == rhs.pages.map(\.frame),
              lhs.pages.map(\.includesHeader) == rhs.pages.map(\.includesHeader),
              lhs.systems.count == rhs.systems.count else { return false }
        for (left, right) in zip(lhs.systems, rhs.systems) {
            var normalized = left
            normalized.id = right.id
            guard normalized.measures.count == right.measures.count else { return false }
            for i in normalized.measures.indices {
                if normalized.measures[i].sourceMeasureID == nil { normalized.measures[i].id = right.measures[i].id }
                guard normalized.measures[i].noteLayouts.count == right.measures[i].noteLayouts.count else { return false }
                for n in normalized.measures[i].noteLayouts.indices
                    where normalized.measures[i].noteLayouts[n].symbolStyle != .pitchedNote {
                    normalized.measures[i].noteLayouts[n].id = right.measures[i].noteLayouts[n].id
                }
            }
            guard normalized == right else { return false }
        }
        return true
    }

    private static func valid(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
    }

    private static func invalidReview(_ chart: Chart, pageSize: CGSize, reason: String) -> ChartPageDeletionReview {
        // Never feed malformed source IDs into the layout engine's unique-key
        // dictionaries merely to display a disabled error state.
        let blank = Chart.blank(title: "", key: .cMajor)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: blank, pageSize: CGSize(width: 932, height: 1_100))
        return ChartPageDeletionReview(chartSnapshot: chart, pageSize: pageSize,
            pageLayout: layout, pages: [], reasonText: reason)
    }
}
