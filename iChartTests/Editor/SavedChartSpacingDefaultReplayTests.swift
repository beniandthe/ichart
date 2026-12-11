#if canImport(UIKit) && canImport(PencilKit)
import CryptoKit
import Foundation
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Opt-in private input. Assertions/reports deliberately contain no customer
/// titles, music, IDs, coordinates or drawing data. Source files are read only.
@MainActor
final class SavedChartSpacingDefaultReplayTests: XCTestCase {
    func testExplicitSavedLibraryDefaultAndLegacyInkRecovery() throws {
        let env = ProcessInfo.processInfo.environment
        guard let input = env["ICHART_SPACING_REPLAY_INPUT"],
              let output = env["ICHART_SPACING_REPLAY_REPORT"] else {
            throw XCTSkip("Explicit private spacing replay input/report required")
        }
        let source = URL(fileURLWithPath: input).standardizedFileURL.resolvingSymlinksInPath()
        let destination = URL(fileURLWithPath: output).standardizedFileURL.resolvingSymlinksInPath()
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL
        guard destination != source,
              !destination.path.hasPrefix(source.deletingLastPathComponent().path + "/"),
              !destination.path.hasPrefix(checkout.path + "/") else {
            throw ReplayError.unsafeOutput
        }
        let bytes = try Data(contentsOf: source)
        let digest = sha(bytes)
        if let expected = env["ICHART_SPACING_REPLAY_EXPECTED_SHA256"] {
            XCTAssertTrue(digest == expected, "source_hash_mismatch")
        }
        let snapshot = try ChartPersistenceCoders.decoder.decode(ChartLibrarySnapshot.self, from: bytes)
        if let value = env["ICHART_SPACING_REPLAY_EXPECTED_COUNT"], let expected = Int(value) {
            XCTAssertTrue(snapshot.charts.count == expected, "cohort_count_mismatch")
        }
        var report = Report(chartCount: snapshot.charts.count, sourceSHA256: digest)
        defer {
            do {
                let data = try JSONEncoder().encode(report)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
            } catch { XCTFail("aggregate_report_write_failed") }
        }
        let before = snapshot
        for chart in snapshot.charts {
            let original = chart
            if chart.layoutStyle == .simpleChordSheet { report.simple += 1 }
            if chart.layoutStyle == .rhythmSectionSheet { report.rhythm += 1 }
            let saved = chart.pageHandwrittenNotationCoordinateSpace
            let width = saved.flatMap {
                LeadSheetPageLayoutEngine.canvasWidth(forPageWritingWidth: CGFloat($0.width),
                    layoutStyle: chart.layoutStyle)
            } ?? 932
            let size = CGSize(width: width, height: LeadSheetFreeInkDocumentLayoutPolicy.portraitPageHeight)
            let targetLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
            if chart.customSystemSpacingScale == nil {
                report.nilOverrides += 1
                XCTAssertTrue(chart.resolvedSystemSpacingScale == 0.55, "default_resolution")
                var explicit = chart
                explicit.customSystemSpacingScale = 0.55
                let explicitLayout = LeadSheetPageLayoutEngine.pageLayout(for: explicit, pageSize: size)
                XCTAssertTrue(sameStaffPlan(targetLayout, explicitLayout), "default_not_explicit_minimum")
            } else { report.explicitOverrides += 1 }
            if let saved {
                report.pageLedgers += 1
                let resolved = LeadSheetFreeInkStaffGeometryPolicy.sourceCoordinateSpace(saved, chart: chart)
                guard let resolved else {
                    report.unresolved += 1
                    XCTFail("source_ledger_disappeared")
                    continue
                }
                XCTAssertTrue(resolved.width == saved.width && resolved.height == saved.height,
                    "source_size_changed")
                XCTAssertTrue(resolved.chordAnchors == saved.chordAnchors, "source_chord_ledger_changed")
                XCTAssertTrue(resolved.measureAnchors?.map(\.measureID) == saved.measureAnchors?.map(\.measureID),
                    "source_measure_identity_changed")
                XCTAssertTrue(resolved.measureAnchors?.map(\.frame) == saved.measureAnchors?.map(\.frame),
                    "source_writing_frames_changed")
                let rich = saved.engravingPreset != nil
                    && saved.measureAnchors?.isEmpty == false
                    && saved.measureAnchors?.allSatisfy { $0.staffFrame != nil } == true
                if chart.layoutStyle == .simpleChordSheet || rich {
                    XCTAssertTrue(resolved == saved, "authoritative_source_ledger_changed")
                    if rich { report.richLedgers += 1 }
                } else if chart.layoutStyle == .rhythmSectionSheet {
                    report.legacyRhythm += 1
                    let matches = historicalMatches(saved, chart: chart, size: size)
                    let sourceIDs = saved.measureAnchors?.map(\.measureID) ?? []
                    report.legacySourceAnchorCount += sourceIDs.count
                    report.legacyCurrentMeasureCount += chart.measures.count
                    report.legacyNonemptyAnchorCases += sourceIDs.isEmpty ? 0 : 1
                    report.orphansCount += Set(sourceIDs).subtracting(Set(chart.measures.map(\.id))).count
                    report.duplicatesCount += sourceIDs.count - Set(sourceIDs).count
                    let densityProbe = allDensityHistoricalMatches(saved, chart: chart, size: size)
                    report.allDensityCases += 1
                    report.allDensityExactCandidates += densityProbe.candidates
                    report.allDensityDistinctStaffGeometries += densityProbe.geometries
                    if densityProbe.geometries == 0 { report.allDensityNoMatchCases += 1 }
                    else if densityProbe.geometries == 1 { report.allDensityUniqueGeometryCases += 1 }
                    else { report.allDensityAmbiguousGeometryCases += 1 }
                    if matches.isEmpty && densityProbe.geometries == 1 {
                        report.storedDensityUnmatchedButUniqueAcrossDensities += 1
                    }
                    if matches.count == 1 {
                        report.legacyUnique += 1
                        XCTAssertTrue(resolved.engravingPreset == matches.first, "recovered_profile_mismatch")
                        XCTAssertTrue(resolved.measureAnchors?.allSatisfy { $0.staffFrame != nil } == true,
                            "matched_legacy_staff_frames_missing")
                    } else if matches.isEmpty,
                              let expected = historicalReserveAnchors(saved, chart: chart) {
                        // The old writer used one global profile. A minimum
                        // unreserved Compact band and nonnegative ending
                        // reserves identify its unchanged staff spacing even
                        // after the chart's rows or widths were edited.
                        let recovered = resolved.measureAnchors ?? []
                        let agrees = resolved.engravingPreset == .compact
                            && recovered.count == expected.count
                            && zip(recovered, expected).allSatisfy { actual, expected in
                                actual.measureID == expected.measureID
                                    && actual.frame == expected.frame
                                    && actual.staffFrame.map { actualStaff in
                                        expected.staffFrame.map { same(actualStaff.rect, $0.rect) } ?? false
                                    } == true
                            }
                        XCTAssertTrue(agrees, "historical_reserve_staff_geometry_mismatch")
                        if agrees { report.legacyReserveRecovered += 1 }
                        else { report.unresolved += 1 }
                    } else {
                        if matches.isEmpty { report.legacyUnmatched += 1 }
                        else { report.legacyAmbiguous += 1 }
                        report.unresolved += 1
                        XCTAssertTrue(resolved == saved, "uncertain_source_was_guessed")
                        XCTFail("actual_legacy_source_mapping_unresolved")
                    }
                }
                if let archive = chart.pageHandwrittenNotationData {
                    let drawing = try PKDrawing(data: archive)
                    let targetFrame = LeadSheetActiveInkScope.pageWritingFrame(for: targetLayout)
                    let targetSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                        for: targetLayout, relativeTo: targetFrame)
                    guard let projected = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                        from: archive, sourceCoordinateSpace: resolved, targetCoordinateSpace: targetSpace) else {
                        report.unresolved += 1
                        XCTFail("saved_page_drawing_projection_failed")
                        continue
                    }
                    report.projectedDrawings += 1
                    report.projectedStrokes += drawing.strokes.count
                    XCTAssertTrue(projected.strokes.count == drawing.strokes.count, "stroke_count_changed")
                    for (a, b) in zip(drawing.strokes, projected.strokes) {
                        XCTAssertTrue(a.randomSeed == b.randomSeed && a.path.count == b.path.count,
                            "stroke_identity_or_path_count_changed")
                        XCTAssertTrue(zip(a.path, b.path).allSatisfy { x, y in
                            x.location == y.location && x.timeOffset == y.timeOffset
                                && x.size == y.size && x.opacity == y.opacity && x.force == y.force
                                && x.azimuth == y.azimuth && x.altitude == y.altitude
                        }, "raw_stroke_points_changed")
                    }
                }
            }
            XCTAssertTrue(chart == original, "layout_or_projection_mutated_chart")
        }
        XCTAssertTrue(snapshot == before, "snapshot_mutated")
        let encoded = try ChartPersistenceCoders.encoder.encode(snapshot)
        let rawBefore = try archiveDigests(in: JSONSerialization.jsonObject(with: bytes))
        let rawAfter = try archiveDigests(in: JSONSerialization.jsonObject(with: encoded))
        report.rawArchiveFields = rawBefore.count
        XCTAssertTrue(rawBefore == rawAfter, "saved_raw_archive_bytes_changed")
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let repository = FileChartRepository(url: temporary.appendingPathComponent("library-state.json"))
        try repository.saveSnapshot(snapshot)
        let reopened = try repository.loadSnapshot()
        XCTAssertTrue(reopened == snapshot, "isolated_save_reopen_changed_snapshot")
        XCTAssertTrue(try Data(contentsOf: source) == bytes, "read_only_source_changed")
        report.completed = true
    }

    private func historicalMatches(_ saved: PersistentInkCoordinateSpace, chart: Chart,
        size: CGSize) -> [EngravingPreset] {
        guard let anchors = saved.measureAnchors, !anchors.isEmpty,
              Set(anchors.map(\.measureID)).count == anchors.count else { return [] }
        return EngravingPreset.allCases.filter { preset in
            if let authored = saved.engravingPreset, authored != preset { return false }
            var candidate = chart
            candidate.engravingPreset = preset
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: candidate, pageSize: size,
                systemSpacingResolution: .legacyPreset)
            let frame = layout.paperEnvelope.insetBy(dx: LeadSheetPageLayoutEngine.pageInkWritingInset,
                dy: LeadSheetPageLayoutEngine.pageInkWritingInset)
            let candidates = LeadSheetPersistentInkCoordinateSpacePolicy.measureAnchors(in: layout,
                relativeTo: frame)
            guard Set(candidates.map(\.measureID)).count == candidates.count else { return false }
            return anchors.allSatisfy { source in
                candidates.contains { target in
                    source.measureID == target.measureID && same(source.frame.rect, target.frame.rect)
                        && (source.staffFrame.map { old in target.staffFrame.map { same(old.rect, $0.rect) } ?? false } ?? true)
                }
            }
        }
    }

    /// Independent historical-format oracle, not a call into the production
    /// resolver: the pre-staff-ledger writer captured one global engraving
    /// profile, whose ending reserve could only increase the writing band.
    /// Only the lowest known band identifies a unique profile without guessing.
    private func historicalReserveAnchors(_ saved: PersistentInkCoordinateSpace,
        chart: Chart) -> [PersistentInkMeasureAnchor]? {
        guard chart.layoutStyle == .rhythmSectionSheet,
              chart.customSystemSpacingScale == nil,
              saved.engravingPreset == nil,
              let anchors = saved.measureAnchors, !anchors.isEmpty,
              anchors.allSatisfy({ $0.staffFrame == nil }),
              Set(anchors.map(\.measureID)).count == anchors.count,
              Set(anchors.map(\.measureID)) == Set(chart.measures.map(\.id)),
              anchors.count == chart.measures.count,
              saved.width.isFinite, saved.height.isFinite,
              saved.width > 0, saved.height > 0,
              let minimum = anchors.map({ $0.frame.height }).min(),
              abs(minimum - 70) <= 0.01,
              anchors.contains(where: { $0.frame.height > 70.01 }) else { return nil }
        var expected = [PersistentInkMeasureAnchor]()
        for source in anchors {
            let band = source.frame.rect
            guard [band.minX, band.minY, band.width, band.height].allSatisfy(\.isFinite),
                  band.width > 0, band.height >= 69.99,
                  band.minX >= -0.01, band.minY >= -0.01,
                  band.maxX <= CGFloat(saved.width) + 0.01,
                  band.maxY <= CGFloat(saved.height) + 0.01 else { return nil }
            let staff = CGRect(x: band.minX - 2, y: band.maxY - 16,
                width: band.width + 4, height: 4 * 9.8)
            guard staff.minX >= -0.01, staff.minY >= -0.01,
                  staff.maxX <= CGFloat(saved.width) + 0.01,
                  staff.maxY <= CGFloat(saved.height) + 0.01,
                  let anchor = PersistentInkMeasureAnchor(measureID: source.measureID,
                    frame: band, staffFrame: staff) else { return nil }
            expected.append(anchor)
        }
        // Validate the saved source's own row structure, independently of the
        // edited model's current row packing. Retained IDs and frame ordering
        // are preserved; only authored staff metadata is expected to be added.
        let ordered = expected.sorted {
            if abs($0.frame.y - $1.frame.y) <= 0.01 { return $0.frame.x < $1.frame.x }
            return $0.frame.y < $1.frame.y
        }
        var rows = [[PersistentInkMeasureAnchor]]()
        for anchor in ordered {
            if let last = rows.last, let first = last.first,
               abs(first.frame.y - anchor.frame.y) <= 0.01 {
                guard abs(first.frame.height - anchor.frame.height) <= 0.01,
                      let previous = last.last,
                      previous.staffFrame!.rect.maxX <= anchor.staffFrame!.rect.minX + 0.01 else { return nil }
                rows[rows.count - 1].append(anchor)
            } else {
                if let previous = rows.last?.first {
                    guard anchor.frame.y >= previous.staffFrame!.rect.maxY + 22 - 0.01 else { return nil }
                }
                rows.append([anchor])
            }
        }
        let measureOrder = Dictionary(uniqueKeysWithValues:
            chart.measures.enumerated().map { ($0.element.id, $0.offset) })
        let endings = chart.roadmapObjects.compactMap { object -> ClosedRange<Int>? in
            guard object.type.isEnding,
                  let start = measureOrder[object.startMeasureID],
                  let end = measureOrder[object.endMeasureID ?? object.startMeasureID],
                  start <= end else { return nil }
            return start...end
        }
        for row in rows where row[0].frame.height > 70.01 {
            // A retained current ending supplies positive corroboration for
            // every reserved source row, without relying on current packing.
            guard row.contains(where: { anchor in
                measureOrder[anchor.measureID].map { index in
                    endings.contains { $0.contains(index) }
                } ?? false
            }) else { return nil }
        }
        return expected
    }

    /// Diagnostic only: require every retained source anchor to match exactly,
    /// then deduplicate parameter aliases by the complete recovered staff geometry.
    /// This does not change the resolver assertion or waive an unresolved source.
    private func allDensityHistoricalMatches(_ saved: PersistentInkCoordinateSpace,
        chart: Chart, size: CGSize) -> (candidates: Int, geometries: Int) {
        guard let anchors = saved.measureAnchors, !anchors.isEmpty,
              Set(anchors.map(\.measureID)).count == anchors.count else { return (0, 0) }
        var matchedCandidates = 0
        var staffGeometries = Set<[PersistentInkFrame]>()
        for density in StaffSystemDensity.allCases {
            for preset in EngravingPreset.allCases {
                if let authored = saved.engravingPreset, authored != preset { continue }
                var candidate = chart
                candidate.staffSystemDensity = density
                candidate.engravingPreset = preset
                let layout = LeadSheetPageLayoutEngine.pageLayout(for: candidate, pageSize: size,
                    systemSpacingResolution: .legacyPreset)
                let frame = layout.paperEnvelope.insetBy(dx: LeadSheetPageLayoutEngine.pageInkWritingInset,
                    dy: LeadSheetPageLayoutEngine.pageInkWritingInset)
                let candidates = LeadSheetPersistentInkCoordinateSpacePolicy.measureAnchors(in: layout,
                    relativeTo: frame)
                guard Set(candidates.map(\.measureID)).count == candidates.count else { continue }
                let byID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.measureID, $0) })
                guard anchors.allSatisfy({ source in
                    guard let target = byID[source.measureID] else { return false }
                    return same(source.frame.rect, target.frame.rect)
                        && (source.staffFrame.map { old in
                            target.staffFrame.map { same(old.rect, $0.rect) } ?? false
                        } ?? true)
                }) else { continue }
                let geometry = anchors.compactMap { byID[$0.measureID]?.staffFrame }
                guard geometry.count == anchors.count else { continue }
                matchedCandidates += 1
                staffGeometries.insert(geometry)
            }
        }
        return (matchedCandidates, staffGeometries.count)
    }

    /// Packed row, placeholder and generated slash/rest IDs are view-only.
    /// Normalize only those IDs, then compare every remaining layout value.
    /// Persisted source-measure, chord and pitched-note identities stay intact.
    private func sameStaffPlan(_ actual: LeadSheetPageLayout, _ expected: LeadSheetPageLayout) -> Bool {
        guard actual.systems.count == expected.systems.count,
              Set(actual.systems.map(\.id)).count == actual.systems.count,
              Set(expected.systems.map(\.id)).count == expected.systems.count else { return false }
        var normalized = expected
        let rowIDs = Dictionary(uniqueKeysWithValues: zip(expected.systems, actual.systems).map { ($0.id, $1.id) })
        guard expected.pages.flatMap(\.systemIDs).allSatisfy({ rowIDs[$0] != nil }) else { return false }
        for page in normalized.pages.indices {
            normalized.pages[page].systemIDs = normalized.pages[page].systemIDs.map { rowIDs[$0]! }
        }
        for row in normalized.systems.indices {
            normalized.systems[row].id = actual.systems[row].id
            guard normalized.systems[row].measures.count == actual.systems[row].measures.count else { return false }
            for measure in normalized.systems[row].measures.indices {
                let reference = actual.systems[row].measures[measure]
                if reference.sourceMeasureID == nil && normalized.systems[row].measures[measure].sourceMeasureID == nil {
                    normalized.systems[row].measures[measure].id = reference.id
                }
                guard normalized.systems[row].measures[measure].noteLayouts.count == reference.noteLayouts.count else { return false }
                for note in normalized.systems[row].measures[measure].noteLayouts.indices {
                    if reference.noteLayouts[note].symbolStyle != .pitchedNote
                        && normalized.systems[row].measures[measure].noteLayouts[note].symbolStyle != .pitchedNote {
                        normalized.systems[row].measures[measure].noteLayouts[note].id = reference.noteLayouts[note].id
                    }
                }
            }
        }
        return actual == normalized
    }

    private func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 0.01 && abs(a.minY - b.minY) <= 0.01
            && abs(a.width - b.width) <= 0.01 && abs(a.height - b.height) <= 0.01
    }

    private func archiveDigests(in object: Any, path: String = "root") throws -> [String: String] {
        var result: [String: String] = [:]
        if let object = object as? [String: Any] {
            for (key, value) in object {
                let child = path + "." + key
                if key.lowercased().hasSuffix("data"), let text = value as? String {
                    guard let bytes = Data(base64Encoded: text) else { throw ReplayError.invalidArchive }
                    result[child] = sha(bytes)
                }
                result.merge(try archiveDigests(in: value, path: child)) { first, _ in first }
            }
        } else if let array = object as? [Any] {
            for (index, value) in array.enumerated() {
                result.merge(try archiveDigests(in: value, path: path + "[\(index)]")) { first, _ in first }
            }
        }
        return result
    }

    private func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private struct Report: Encodable {
        var chartCount: Int
        var sourceSHA256: String
        var completed = false
        var simple = 0, rhythm = 0, nilOverrides = 0, explicitOverrides = 0
        var pageLedgers = 0, richLedgers = 0, legacyRhythm = 0
        var legacyUnique = 0, legacyReserveRecovered = 0, legacyUnmatched = 0, legacyAmbiguous = 0, unresolved = 0
        var legacySourceAnchorCount = 0, legacyCurrentMeasureCount = 0, legacyNonemptyAnchorCases = 0
        var orphansCount = 0, duplicatesCount = 0, allDensityCases = 0
        var allDensityExactCandidates = 0, allDensityDistinctStaffGeometries = 0
        var allDensityNoMatchCases = 0, allDensityUniqueGeometryCases = 0
        var allDensityAmbiguousGeometryCases = 0, storedDensityUnmatchedButUniqueAcrossDensities = 0
        var projectedDrawings = 0, projectedStrokes = 0, rawArchiveFields = 0
    }
    private enum ReplayError: Error { case unsafeOutput, invalidArchive }
}
#endif
