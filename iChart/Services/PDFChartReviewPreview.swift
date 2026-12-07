import CoreGraphics
import CryptoKit
import Foundation

/// Transient engraving input only. Saving must still validate and convert the
/// original PDFEditableChartDraft, never this preview's sanitized chart.
struct PDFChartReviewPreview {
    static let importedFitNeedsMoreSpaceMessage = "This measure needs more room. Save the chart, then widen the measure or move it to a new row."

    struct Measure: Identifiable, Equatable {
        let id: UUID
        let location: PDFImportedMeasureLocation
        let number: Int
        let sourceText: String
        let previewText: String
        let cueTexts: [String]
        let issue: String?
        let sourcePageNumber: Int?

        var rowIndex: Int { location.rowIndex }
        var columnIndex: Int { location.measureIndex }
        var cueText: String { cueTexts.joined(separator: " · ") }
    }

    struct Issue: Identifiable, Equatable {
        let location: PDFImportedMeasureLocation
        let sourceText: String
        let message: String
        let sourcePageNumber: Int?

        var id: PDFImportedMeasureLocation { location }
        var rowIndex: Int { location.rowIndex }
        var columnIndex: Int { location.measureIndex }
    }

    let chart: Chart
    let pageLayout: LeadSheetPageLayout
    let measures: [Measure]
    let measureIDsByLocation: [PDFImportedMeasureLocation: UUID]
    let measuresByID: [UUID: Measure]
    let issues: [Issue]

    func measure(at location: PDFImportedMeasureLocation) -> Measure? {
        measureIDsByLocation[location].flatMap { measuresByID[$0] }
    }

    func location(forMeasureID id: UUID) -> PDFImportedMeasureLocation? {
        measuresByID[id]?.location
    }

    static func make(from draft: PDFEditableChartDraft, sourcePDFLibraryItemID sourceID: UUID) throws -> Self {
        var previewDraft = draft
        var issues: [Issue] = []
        var issueRows = Set<Int>()
        for (rowIndex, row) in draft.rows.enumerated() {
            for (columnIndex, text) in row.enumerated() {
                guard let message = draft.reviewIssue(forMeasure: text, rowIndex: rowIndex) else { continue }
                let location = PDFImportedMeasureLocation(rowIndex: rowIndex, measureIndex: columnIndex)
                issues.append(Issue(location: location, sourceText: text, message: message,
                    sourcePageNumber: draft.sourcePageNumber(forRow: rowIndex)))
                // An unresolved cell is a blank measure in engraving, with
                // its complete source text retained separately for correction.
                previewDraft.rows[rowIndex][columnIndex] = ""
                issueRows.insert(rowIndex)
            }
        }
        if !issueRows.isEmpty {
            // makeChart admits real blank cells for drawn-barline rows. This
            // allowance belongs only to the copy; restore source spelling
            // policy below for valid cells from ordinary text-grid rows.
            let drawnRows = Set(draft.rows.indices.filter { draft.usesDrawnBarlines(inRow: $0) })
            previewDraft.drawnBarlineRows = drawnRows.union(issueRows)
        }
        if previewDraft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            previewDraft.title = "Imported PDF Preview"
        }

        var chart = try previewDraft.makeChart(sourcePDFLibraryItemID: sourceID)
        var systemIDs: [UUID: UUID] = [:]
        var measureIDs: [UUID: UUID] = [:]
        var locations: [UUID: PDFImportedMeasureLocation] = [:]
        for (rowIndex, system) in chart.systems.enumerated() {
            systemIDs[system.id] = stableID(sourceID, "system:\(rowIndex)")
            for (columnIndex, measure) in system.measures.enumerated() {
                let location = PDFImportedMeasureLocation(rowIndex: rowIndex, measureIndex: columnIndex)
                measureIDs[measure.id] = stableID(sourceID, "measure:\(rowIndex):\(columnIndex)")
                locations[measure.id] = location
            }
        }
        var cueIDs: [UUID: UUID] = [:]
        var cueOrdinals: [PDFImportedMeasureLocation: Int] = [:]
        for cue in chart.cueTexts {
            guard let location = locations[cue.anchorMeasureID] else {
                throw PDFEditableChartDraftError.unsupportedStructure
            }
            let ordinal = cueOrdinals[location, default: 0]
            cueOrdinals[location] = ordinal + 1
            cueIDs[cue.id] = stableID(sourceID,
                "cue:\(location.rowIndex):\(location.measureIndex):\(ordinal)")
        }
        var roadmapIDs: [UUID: UUID] = [:]
        for (ordinal, marker) in chart.roadmapObjects.enumerated() {
            guard let start = locations[marker.startMeasureID],
                  let endID = marker.endMeasureID, let end = locations[endID] else {
                throw PDFEditableChartDraftError.unsupportedStructure
            }
            roadmapIDs[marker.id] = stableID(sourceID,
                "roadmap:\(marker.type.rawValue):\(start.rowIndex):\(start.measureIndex):\(end.rowIndex):\(end.measureIndex):\(ordinal)")
        }

        for rowIndex in chart.systems.indices {
            let oldSystemID = chart.systems[rowIndex].id
            chart.systems[rowIndex].id = systemIDs[oldSystemID]!
            for columnIndex in chart.systems[rowIndex].measures.indices {
                let oldMeasureID = chart.systems[rowIndex].measures[columnIndex].id
                chart.systems[rowIndex].measures[columnIndex].id = measureIDs[oldMeasureID]!
                for ordinal in chart.systems[rowIndex].measures[columnIndex].chordEvents.indices {
                    chart.systems[rowIndex].measures[columnIndex].chordEvents[ordinal].id = stableID(sourceID,
                        "chord:\(rowIndex):\(columnIndex):\(ordinal)")
                    if !draft.usesDrawnBarlines(inRow: rowIndex) {
                        chart.systems[rowIndex].measures[columnIndex].chordEvents[ordinal].spellingIntent = .automatic
                        chart.systems[rowIndex].measures[columnIndex].chordEvents[ordinal].spellingOverrideSource = nil
                        chart.systems[rowIndex].measures[columnIndex].chordEvents[ordinal].spellingOverrideKey = nil
                    }
                }
                chart.systems[rowIndex].measures[columnIndex].cueTextIDs = try chart.systems[rowIndex]
                    .measures[columnIndex].cueTextIDs.map { id in
                        guard let mapped = cueIDs[id] else { throw PDFEditableChartDraftError.unsupportedStructure }
                        return mapped
                    }
                chart.systems[rowIndex].measures[columnIndex].roadmapObjectIDs = try chart.systems[rowIndex]
                    .measures[columnIndex].roadmapObjectIDs.map { id in
                        guard let mapped = roadmapIDs[id] else { throw PDFEditableChartDraftError.unsupportedStructure }
                        return mapped
                    }
            }
        }
        for index in chart.cueTexts.indices {
            chart.cueTexts[index].id = cueIDs[chart.cueTexts[index].id]!
            chart.cueTexts[index].anchorMeasureID = measureIDs[chart.cueTexts[index].anchorMeasureID]!
        }
        for index in chart.roadmapObjects.indices {
            chart.roadmapObjects[index].id = roadmapIDs[chart.roadmapObjects[index].id]!
            chart.roadmapObjects[index].startMeasureID = measureIDs[chart.roadmapObjects[index].startMeasureID]!
            chart.roadmapObjects[index].endMeasureID = chart.roadmapObjects[index].endMeasureID.flatMap { measureIDs[$0] }
            chart.roadmapObjects[index].anchorSystemID = chart.roadmapObjects[index].anchorSystemID.flatMap { systemIDs[$0] }
            chart.roadmapObjects[index].linkedTargetID = chart.roadmapObjects[index].linkedTargetID.flatMap { roadmapIDs[$0] }
        }
        chart.id = stableID(sourceID, "chart")
        // Rebuilding an unchanged transient preview must not change its value
        // merely because Chart.blank assigns current creation/update dates.
        chart.createdAt = Date(timeIntervalSinceReferenceDate: 0)
        chart.updatedAt = chart.createdAt

        // Fit warnings belong to the completed, stably identified chart. They
        // never sanitize valid chord text or change the draft's save admission.
        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: CGSize(width: LeadSheetFreeInkDocumentLayoutPolicy.portraitCanvasWidth,
                             height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight))
        let measuresNeedingSpace = Set(pageLayout.systems.flatMap(\.measures).filter { measure in
            measure.chordLayouts.contains { $0.importedFitNeedsMoreSpace }
        }.compactMap(\.sourceMeasureID))
        var issuesByLocation = Dictionary(uniqueKeysWithValues: issues.map { ($0.location, $0) })
        var measures: [Measure] = []
        for (rowIndex, system) in chart.systems.enumerated() {
            for (columnIndex, measure) in system.measures.enumerated() {
                let location = PDFImportedMeasureLocation(rowIndex: rowIndex, measureIndex: columnIndex)
                let sourceText = draft.rows[rowIndex][columnIndex]
                if issuesByLocation[location] == nil, measuresNeedingSpace.contains(measure.id) {
                    let issue = Issue(location: location, sourceText: sourceText,
                        message: importedFitNeedsMoreSpaceMessage,
                        sourcePageNumber: draft.sourcePageNumber(forRow: rowIndex))
                    issues.append(issue)
                    issuesByLocation[location] = issue
                }
                measures.append(Measure(id: measure.id, location: location, number: measure.index,
                    sourceText: sourceText, previewText: draft.previewText(forMeasure: sourceText, rowIndex: rowIndex),
                    cueTexts: chart.cueTexts.filter { $0.anchorMeasureID == measure.id }.map(\.text),
                    issue: issuesByLocation[location]?.message,
                    sourcePageNumber: draft.sourcePageNumber(forRow: rowIndex)))
            }
        }
        issues.sort {
            ($0.rowIndex, $0.columnIndex) < ($1.rowIndex, $1.columnIndex)
        }
        return Self(chart: chart, pageLayout: pageLayout, measures: measures,
            measureIDsByLocation: Dictionary(uniqueKeysWithValues: measures.map { ($0.location, $0.id) }),
            measuresByID: Dictionary(uniqueKeysWithValues: measures.map { ($0.id, $0) }), issues: issues)
    }

    private static func stableID(_ sourceID: UUID, _ key: String) -> UUID {
        let identity = "iChart.PDFChartReviewPreview.v1:\(sourceID.uuidString):\(key)"
        let bytes = Array(SHA256.hash(data: Data(identity.utf8)).prefix(16))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
