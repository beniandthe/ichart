import CoreGraphics
import Foundation

/// Recovers authored staff geometry only when saved layout frames identify one
/// engraving preset. The drawing and its persisted metadata remain untouched.
enum LeadSheetFreeInkStaffGeometryPolicy {
    static func sourceCoordinateSpace(
        _ space: PersistentInkCoordinateSpace?,
        chart: Chart
    ) -> PersistentInkCoordinateSpace? {
        guard var space,
              chart.layoutStyle != .simpleChordSheet,
              let sourceAnchors = space.measureAnchors,
              !sourceAnchors.isEmpty,
              Set(sourceAnchors.map(\.measureID)).count == sourceAnchors.count,
              !(space.engravingPreset != nil && sourceAnchors.allSatisfy { $0.staffFrame != nil }),
              space.width.isFinite,
              space.height.isFinite,
              space.width > 0,
              space.height > 0,
              let canvasWidth = LeadSheetPageLayoutEngine.canvasWidth(
                forPageWritingWidth: CGFloat(space.width),
                layoutStyle: chart.layoutStyle
              ) else {
            return space
        }

        // Historical source recovery needs musical/writing geometry only.
        // Number decoration itself asks for recovered source ink obstacles;
        // allowing it on these probe layouts would re-enter this recovery.
        // This copy is never written back to the chart or its source ledger.
        var geometryChart = chart
        geometryChart.showsMeasureNumbers = false
        var matches = [(preset: EngravingPreset, anchors: [PersistentInkMeasureAnchor])]()
        for preset in EngravingPreset.allCases {
            if let authoredPreset = space.engravingPreset, authoredPreset != preset {
                continue
            }
            var candidateChart = geometryChart
            candidateChart.engravingPreset = preset
            let layout = LeadSheetPageLayoutEngine.pageLayout(
                for: candidateChart,
                pageSize: CGSize(
                    width: canvasWidth,
                    height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight
                ),
                systemSpacingResolution: .legacyPreset
            )
            let candidateAnchors = staffAnchors(in: layout)

            // Every saved frame must agree. A partial nearest-layout match can
            // move handwriting to a different pitch or a different system.
            let matchingAnchors = sourceAnchors.compactMap { source in
                candidateAnchors.first { candidate in
                    candidate.measureID == source.measureID
                        && framesMatch(candidate.frame.rect, source.frame.rect)
                        && (source.staffFrame.map { savedStaff in
                            candidate.staffFrame.map { framesMatch($0.rect, savedStaff.rect) } ?? false
                        } ?? true)
                }
            }
            if matchingAnchors.count == sourceAnchors.count {
                matches.append((preset, matchingAnchors))
            }
        }

        // Missing or ambiguous evidence never authorizes a guess. The compact
        // display default can also change staff geometry within the same preset.
        guard matches.count == 1, let match = matches.first else {
            return matches.isEmpty ? historicalReservedRhythmSpace(space, chart: chart) : space
        }
        if match.preset == chart.engravingPreset {
            let currentLayout = LeadSheetPageLayoutEngine.pageLayout(for: geometryChart,
                pageSize: CGSize(width: canvasWidth,
                    height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight))
            let current = Dictionary(staffAnchors(in: currentLayout).map { ($0.measureID, $0) },
                uniquingKeysWith: { first, _ in first })
            let pairs = match.anchors.compactMap { recovered -> (CGRect, CGRect)? in
                guard let before = recovered.staffFrame?.rect,
                      let after = current[recovered.measureID]?.staffFrame?.rect else { return nil }
                return (before, after)
            }
            guard pairs.count == match.anchors.count,
                  pairs.contains(where: { !framesMatch($0.0, $0.1) }) else { return space }
        }

        space.engravingPreset = match.preset
        space.measureAnchors = zip(sourceAnchors, match.anchors).map { source, candidate in
            var enriched = source
            enriched.staffFrame = candidate.staffFrame
            return enriched
        }
        return space
    }

    /// Before staff metadata was introduced, one page layout supplied the
    /// entire canonical ledger. Ending clearance could increase individual
    /// writing bands, but never changed its one global staff spacing. Recover
    /// that old shape independently of later measure widths or row edits.
    private static func historicalReservedRhythmSpace(
        _ original: PersistentInkCoordinateSpace, chart: Chart
    ) -> PersistentInkCoordinateSpace {
        guard chart.layoutStyle == .rhythmSectionSheet,
              original.engravingPreset == nil,
              let anchors = original.measureAnchors, !anchors.isEmpty,
              anchors.allSatisfy({ $0.staffFrame == nil }),
              Set(chart.measures.map(\.id)).count == chart.measures.count,
              anchors.count == chart.measures.count,
              Set(anchors.map(\.measureID)) == Set(chart.measures.map(\.id)) else { return original }

        let tolerance: CGFloat = 0.01
        let bounds = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        func contained(_ rect: CGRect) -> Bool {
            rect.minX.isFinite && rect.minY.isFinite && rect.width.isFinite && rect.height.isFinite
                && rect.width > 0 && rect.height > 0
                && rect.minX >= -tolerance && rect.minY >= -tolerance
                && rect.maxX <= bounds.maxX + tolerance && rect.maxY <= bounds.maxY + tolerance
        }
        guard anchors.allSatisfy({ contained($0.frame.rect) && $0.frame.width > 1 }),
              let minimum = anchors.map({ CGFloat($0.frame.height) }).min() else { return original }

        // Archival constants, not the current display metrics. Extra ending
        // reserve was nonnegative. A minimum of 74 remains ambiguous between
        // Balanced and Compact plus reserve; do not pick the nearest profile.
        let profiles: [(preset: EngravingPreset, writingHeight: CGFloat, staffHeight: CGFloat)] = [
            (.compact, 70, 39.2), (.balanced, 74, 42), (.wide, 78, 44.8), (.bold, 76, 43.2)
        ]
        guard profiles.contains(where: { abs($0.writingHeight - minimum) <= tolerance }) else { return original }
        let candidates = profiles.filter { profile in
            anchors.allSatisfy { CGFloat($0.frame.height) >= profile.writingHeight - tolerance }
        }
        guard candidates.count == 1, let profile = candidates.first else { return original }

        var recovered = [UUID: PersistentInkFrame]()
        var rows = [(writing: CGRect, staffs: [CGRect], ids: Set<UUID>)]()
        for anchor in anchors.sorted(by: { $0.frame.y == $1.frame.y
            ? $0.frame.x < $1.frame.x : $0.frame.y < $1.frame.y }) {
            let writing = anchor.frame.rect
            let staff = CGRect(x: writing.minX - 2, y: writing.maxY - 16,
                width: writing.width + 4, height: profile.staffHeight)
            guard contained(staff), let saved = PersistentInkFrame(rect: staff) else { return original }
            recovered[anchor.measureID] = saved
            if let index = rows.indices.last, abs(rows[index].writing.minY - writing.minY) <= tolerance {
                guard abs(rows[index].writing.height - writing.height) <= tolerance,
                      let previous = rows[index].staffs.last,
                      staff.minX >= previous.maxX - tolerance else { return original }
                rows[index].staffs.append(staff)
                rows[index].ids.insert(anchor.measureID)
            } else {
                if let previous = rows.last, let previousStaff = previous.staffs.first {
                    // The old minimum staff-to-row tail was 14pt, and even
                    // Dense retained an 8pt system gap. This also bounds large
                    // claimed reserves using the saved rows, never today's UI.
                    guard writing.minY >= previousStaff.maxY + 22 - tolerance else { return original }
                }
                rows.append((writing, [staff], [anchor.measureID]))
            }
        }
        let measureIndices = Dictionary(uniqueKeysWithValues: chart.measures.enumerated().map { ($0.element.id, $0.offset) })
        for row in rows where row.writing.height > profile.writingHeight + tolerance {
            let hasEnding = chart.roadmapObjects.contains { object in
                guard object.type.isEnding,
                      let start = measureIndices[object.startMeasureID],
                      let end = measureIndices[object.endMeasureID ?? object.startMeasureID],
                      start <= end else { return false }
                return row.ids.contains { id in
                    measureIndices[id].map { (start...end).contains($0) } ?? false
                }
            }
            guard hasEnding else { return original }
        }
        var result = original
        result.engravingPreset = profile.preset
        result.measureAnchors = anchors.map { anchor in
            var enriched = anchor
            enriched.staffFrame = recovered[anchor.measureID]
            return enriched
        }
        return result
    }

    private static func staffAnchors(in layout: LeadSheetPageLayout) -> [PersistentInkMeasureAnchor] {
        let frame = layout.paperEnvelope.insetBy(dx: LeadSheetPageLayoutEngine.pageInkWritingInset,
            dy: LeadSheetPageLayoutEngine.pageInkWritingInset)
        return layout.systems.flatMap { system -> [PersistentInkMeasureAnchor] in
            guard system.staffLineYPositions.count == 5 else { return [] }
            return system.measures.compactMap { measure in
                guard let id = measure.sourceMeasureID else { return nil }
                return PersistentInkMeasureAnchor(measureID: id,
                    frame: measure.chordWritingFrame.offsetBy(dx: -frame.minX, dy: -frame.minY),
                    staffFrame: measure.staffFrame.insetBy(dx: 0, dy: 2)
                        .offsetBy(dx: -frame.minX, dy: -frame.minY))
            }
        }
    }

    private static func framesMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let tolerance: CGFloat = 0.01
        return abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }
}
