import CoreGraphics
import Foundation
#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import UIKit
#endif

/// A pure, explicit-page-deletion plan. Every projection starts with `original`;
/// callers may recompute `after` and call again without translating ink twice.
enum ChartPageInkDeletion {
    static func remap(original: Chart, candidate: Chart, deletedPageIndices: Set<Int>,
        before: LeadSheetPageLayout, after: LeadSheetPageLayout) -> (chart: Chart?, reason: String?) {
        guard original.id == candidate.id else { return (nil, "The chart changed. Check the selected pages again.") }
        guard !deletedPageIndices.isEmpty else { return (candidate, nil) }
        guard !after.pages.isEmpty, deletedPageIndices.count < before.pages.count,
              deletedPageIndices.allSatisfy({ index in before.pages.contains { $0.index == index } }),
              Set(before.pages.map(\.index)).count == before.pages.count,
              Set(after.pages.map(\.index)).count == after.pages.count else {
            return (nil, "The selected pages could not be mapped safely.")
        }
        guard candidate.freehandSymbols.isEmpty else {
            return (nil, "Retained legacy freehand marks need a page check before these pages can be deleted.")
        }
        // Header handwriting belongs to the chart, including when page one is
        // selected. Its metadata and original archive are never page content.
        guard original.pageHandwrittenHeaderData == candidate.pageHandwrittenHeaderData,
              original.pageHandwrittenHeaderCoordinateSpace == candidate.pageHandwrittenHeaderCoordinateSpace,
              before.header.handwrittenFrame == after.header.handwrittenFrame else {
            return (nil, "Deleting these pages would change the chart's handwritten header.")
        }
        #if canImport(UIKit) && canImport(PencilKit)
        do {
            let plan = try Plan(original: original, candidate: candidate, deleted: deletedPageIndices,
                before: before, after: after)
            return (try plan.result(), nil)
        } catch let error as InkError {
            return (nil, error.message)
        } catch {
            return (nil, "The saved handwriting could not be mapped safely.")
        }
        #else
        guard original.pageHandwrittenNotationData?.isEmpty != false,
              original.pageHandwrittenChordData?.isEmpty != false,
              original.freeInkArticulations.isEmpty else {
            return (nil, "The saved handwriting needs an on-device page check before these pages can be deleted.")
        }
        return (candidate, nil)
        #endif
    }

    #if canImport(UIKit) && canImport(PencilKit)
    private struct InkError: Error {
        let message: String
        static let unknown = Self(message: "The saved handwriting's position could not be checked safely.")
        static let crossing = Self(message: "Handwriting crosses a page edge or the space between pages. Move it onto one page first.")
        static let reflow = Self(message: "Retained handwriting has an ambiguous position after page reflow. Move it onto a measure first.")
        static let source = Self(message: "A retained mark's original ink cannot be safely restored after deleting these pages.")
    }

    private struct Plan {
        let original: Chart
        let candidate: Chart
        let deleted: Set<Int>
        let before: LeadSheetPageLayout
        let after: LeadSheetPageLayout
        let beforeFrame: CGRect
        let afterFrame: CGRect
        let beforeSpace: PersistentInkCoordinateSpace
        let afterSpace: PersistentInkCoordinateSpace
        let retainedIDs: Set<UUID>
        let afterMeasurePage: [UUID: Int]
        let afterMeasures: [UUID: PersistentInkMeasureAnchor]

        init(original: Chart, candidate: Chart, deleted: Set<Int>, before: LeadSheetPageLayout,
            after: LeadSheetPageLayout) throws {
            self.original = original; self.candidate = candidate; self.deleted = deleted
            self.before = before; self.after = after
            beforeFrame = LeadSheetActiveInkScope.pageWritingFrame(for: before)
            afterFrame = LeadSheetActiveInkScope.pageWritingFrame(for: after)
            guard Self.valid(beforeFrame), Self.valid(afterFrame),
                  abs(beforeFrame.width - afterFrame.width) < 0.01,
                  let first = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: before, relativeTo: beforeFrame),
                  let second = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(for: after, relativeTo: afterFrame),
                  ChartPageInkDeletion.validSpace(first), ChartPageInkDeletion.validSpace(second) else { throw InkError.unknown }
            beforeSpace = first; afterSpace = second
            let originalIDs = original.measures.map(\.id), keptIDs = candidate.measures.map(\.id)
            guard Set(originalIDs).count == originalIDs.count, Set(keptIDs).count == keptIDs.count,
                  Set(keptIDs).isSubset(of: Set(originalIDs)) else { throw InkError.unknown }
            retainedIDs = Set(keptIDs)
            afterMeasures = Dictionary(uniqueKeysWithValues: (second.measureAnchors ?? []).map { ($0.measureID, $0) })
            var pages: [UUID: Int] = [:]
            for page in after.pages {
                for id in Self.measureIDs(on: page, layout: after) {
                    guard pages.updateValue(page.index, forKey: id) == nil else { throw InkError.unknown }
                }
            }
            afterMeasurePage = pages
        }

        func result() throws -> Chart {
            var result = candidate
            if let data = original.pageHandwrittenNotationData, !data.isEmpty {
                let raw = try decode(data)
                if !raw.strokes.isEmpty {
                    guard ChartPageInkDeletion.knownSpace(original.pageHandwrittenNotationCoordinateSpace, chart: original),
                          let source = LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                            original.pageHandwrittenNotationCoordinateSpace, chart: original),
                          ChartPageInkDeletion.knownSpace(source, chart: original),
                          abs(source.width - beforeSpace.width) < 0.01 else { throw InkError.unknown }
                    let visible = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                        sourceCoordinateSpace: source, targetCoordinateSpace: beforeSpace)
                    let moved = try remapDrawing(visible)
                    result.pageHandwrittenNotationData = moved.strokes.isEmpty ? nil : moved.dataRepresentation()
                    result.pageHandwrittenNotationCoordinateSpace = moved.strokes.isEmpty ? nil : afterSpace
                }
            }
            if let data = original.pageHandwrittenChordData, !data.isEmpty {
                let raw = try decode(data)
                if !raw.strokes.isEmpty {
                    let old = LeadSheetActiveInkScope.chordWritingFrame(for: before)
                    let new = LeadSheetActiveInkScope.chordWritingFrame(for: after)
                    guard ChartPageInkDeletion.knownSpace(original.pageHandwrittenChordCoordinateSpace, chart: original),
                          original.pageHandwrittenChordCoordinateSpace?.measureAnchors?.isEmpty != false,
                          original.pageHandwrittenChordCoordinateSpace?.chordAnchors?.isEmpty != false,
                          Self.valid(old), Self.valid(new),
                          let newSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: new) else { throw InkError.unknown }
                    let visible = LeadSheetPersistentInkCoordinateSpacePolicy.migratingLegacyChordScopeDrawing(
                        from: data, sourceCoordinateSpace: original.pageHandwrittenChordCoordinateSpace,
                        activeInkScope: .chords(frame: old, inputFrames: LeadSheetActiveInkScope.chordWritingInputFrames(for: before)),
                        pageLayout: before) ?? LeadSheetPersistentInkCoordinateSpacePolicy.drawing(raw,
                            sourceCoordinateSpace: original.pageHandwrittenChordCoordinateSpace,
                            targetCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: old))
                    let pageLocal = visible.transformed(using: CGAffineTransform(
                        translationX: old.minX - beforeFrame.minX, y: old.minY - beforeFrame.minY))
                    let moved = try remapDrawing(pageLocal, usesChordFrames: true).transformed(using: CGAffineTransform(
                        translationX: afterFrame.minX - new.minX, y: afterFrame.minY - new.minY))
                    guard try contained(moved, localFrame: CGRect(origin: .zero, size: new.size)) else { throw InkError.reflow }
                    result.pageHandwrittenChordData = moved.strokes.isEmpty ? nil : moved.dataRepresentation()
                    result.pageHandwrittenChordCoordinateSpace = moved.strokes.isEmpty ? nil : newSpace
                }
            }
            try validateMeasureInk()
            result.freeInkArticulations = try original.freeInkArticulations.compactMap(remapMark)
            return result
        }

        /// These archives remain measure-local and byte-exact. Prove that the
        /// actual capture canvases still contain their projected handwriting.
        func validateMeasureInk() throws {
            for measure in candidate.measures {
                guard let source = original.measure(id: measure.id),
                      source.handwrittenRhythmicNotationData == measure.handwrittenRhythmicNotationData,
                      source.handwrittenRhythmicNotationCoordinateSpace == measure.handwrittenRhythmicNotationCoordinateSpace else { throw InkError.unknown }
                guard let data = source.handwrittenRhythmicNotationData, !data.isEmpty else { continue }
                let archive = try decode(data)
                if archive.strokes.isEmpty { continue }
                guard let space = source.handwrittenRhythmicNotationCoordinateSpace,
                      ChartPageInkDeletion.validSpace(space),
                      space.measureAnchors?.isEmpty != false, space.chordAnchors?.isEmpty != false else { throw InkError.unknown }
                let old = before.systems.flatMap(\.measures).filter { $0.sourceMeasureID == measure.id }
                let new = after.systems.flatMap(\.measures).filter { $0.sourceMeasureID == measure.id }
                guard old.count == 1, new.count == 1 else { throw InkError.unknown }
                let oldFrame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: old[0])
                let newFrame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: new[0])
                guard Self.valid(oldFrame), Self.valid(newFrame) else { throw InkError.unknown }
                for (frame, layout, isOriginal) in [(oldFrame, before, true), (newFrame, after, false)] {
                    let projected = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(archive,
                        sourceCoordinateSpace: space,
                        targetCoordinateSpace: LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(for: frame))
                    guard try contained(projected, localFrame: CGRect(origin: .zero, size: frame.size)) else { throw InkError.reflow }
                    let page = try pageContaining(projected.bounds.offsetBy(dx: frame.minX, dy: frame.minY), layout: layout)
                    if isOriginal, deleted.contains(page.index) { throw InkError.reflow }
                }
            }
        }

        /// Input/output are local to their canonical page canvases. The native
        /// stable-ID projection runs once; floating paper translation is used
        /// only when that projection did not already move the connected group.
        func remapDrawing(_ drawing: PKDrawing, deletingContent: Bool = true,
            usesChordFrames: Bool = false) throws -> PKDrawing {
            let strokes = drawing.strokes
            guard try contained(drawing, localFrame: CGRect(origin: .zero, size: beforeFrame.size)) else { throw InkError.unknown }
            let padding = (beforeSpace.measureAnchors ?? []).map {
                ($0.staffFrame ?? $0.frame).rect.height
            }.min().map { $0 / 16 } ?? 3
            var kept: [Int: PKStroke] = [:]
            for indices in try ChartPageInkDeletion.groups(strokes, padding: padding) {
                let group = PKDrawing(strokes: indices.map { strokes[$0] })
                let bounds = group.bounds.offsetBy(dx: beforeFrame.minX, dy: beforeFrame.minY)
                let page = try pageContaining(bounds, layout: before)
                if deleted.contains(page.index) {
                    if deletingContent { continue }
                    throw InkError.source
                }
                let owners = owningMeasures(for: group.bounds, usesChordFrames: usesChordFrames)
                if usesChordFrames, owners.isEmpty { throw InkError.reflow }
                guard owners.allSatisfy({ retainedIDs.contains($0.measureID) }) else { throw InkError.reflow }
                let targetPages = Set(owners.compactMap { afterMeasurePage[$0.measureID] })
                guard targetPages.count <= 1 else { throw InkError.reflow }
                var draftTransform: CGAffineTransform?
                if owners.count > 1 || usesChordFrames {
                    let transforms = try owners.map { anchor -> CGAffineTransform in
                        guard let target = afterMeasures[anchor.measureID],
                              let transform = LeadSheetPersistentInkCoordinateSpacePolicy.frameTransform(
                                from: (usesChordFrames ? anchor.frame : (anchor.staffFrame ?? anchor.frame)).rect,
                                to: (usesChordFrames ? target.frame : (target.staffFrame ?? target.frame)).rect) else { throw InkError.reflow }
                        return transform
                    }
                    guard transforms.dropFirst().allSatisfy({ Self.sameTransform($0, transforms[0]) }) else { throw InkError.reflow }
                    if usesChordFrames { draftTransform = transforms[0] }
                }
                var moved = draftTransform.map { group.transformed(using: $0) }
                    ?? LeadSheetPersistentInkCoordinateSpacePolicy.drawing(group,
                        sourceCoordinateSpace: beforeSpace, targetCoordinateSpace: afterSpace)
                if ChartPageInkDeletion.sameDrawing(group, moved) {
                    if owners.isEmpty {
                        let target = try mappedPage(page.index)
                        moved = group.transformed(using: CGAffineTransform(
                            translationX: target.frame.minX - page.frame.minX + beforeFrame.minX - afterFrame.minX,
                            y: target.frame.minY - page.frame.minY + beforeFrame.minY - afterFrame.minY))
                    } else {
                        for owner in owners {
                            guard let target = afterMeasures[owner.measureID],
                                  Self.sameTransform(LeadSheetPersistentInkCoordinateSpacePolicy.frameTransform(
                                    from: (usesChordFrames ? owner.frame : (owner.staffFrame ?? owner.frame)).rect,
                                    to: (usesChordFrames ? target.frame : (target.staffFrame ?? target.frame)).rect) ?? .identity, .identity) else { throw InkError.reflow }
                        }
                    }
                }
                let global = moved.bounds.offsetBy(dx: afterFrame.minX, dy: afterFrame.minY)
                _ = try pageContaining(global, layout: after)
                guard try contained(moved, localFrame: CGRect(origin: .zero, size: afterFrame.size)) else { throw InkError.reflow }
                guard moved.strokes.count == indices.count else { throw InkError.unknown }
                for (index, stroke) in zip(indices, moved.strokes) { kept[index] = stroke }
            }
            return PKDrawing(strokes: strokes.indices.compactMap { kept[$0] })
        }

        func owningMeasures(for bounds: CGRect, usesChordFrames: Bool) -> [PersistentInkMeasureAnchor] {
            (beforeSpace.measureAnchors ?? []).filter { anchor in
                let frame = (usesChordFrames ? anchor.frame : (anchor.staffFrame ?? anchor.frame)).rect
                if frame.intersects(bounds) { return true }
                return bounds.midX >= frame.minX && bounds.midX <= frame.maxX
                    && bounds.minY >= frame.maxY && bounds.maxY <= frame.maxY + min(64, frame.height)
            }
        }

        func mappedPage(_ oldIndex: Int) throws -> LeadSheetPaperPageLayout {
            guard !deleted.contains(oldIndex), let source = before.pages.first(where: { $0.index == oldIndex }) else { throw InkError.source }
            let ids = Self.measureIDs(on: source, layout: before).filter { retainedIDs.contains($0) }
            let destinations = Set(ids.compactMap { afterMeasurePage[$0] })
            guard destinations.count <= 1, destinations.count == (ids.isEmpty ? 0 : 1) else { throw InkError.reflow }
            let index = destinations.first ?? (oldIndex - deleted.filter { $0 < oldIndex }.count)
            guard let page = after.pages.first(where: { $0.index == index }) else { throw InkError.reflow }
            return page
        }

        func remapPoint(_ point: FreeInkArticulationPagePoint) throws -> FreeInkArticulationPagePoint {
            guard point.x.isFinite, point.y.isFinite,
                  let source = before.pages.first(where: { $0.index == point.pageIndex }),
                  source.frame.contains(CGPoint(x: source.frame.minX + point.x, y: source.frame.minY + point.y)) else { throw InkError.unknown }
            let page = try mappedPage(point.pageIndex)
            guard page.frame.size == source.frame.size else { throw InkError.reflow }
            return FreeInkArticulationPagePoint(pageIndex: page.index, x: point.x, y: point.y)
        }

        func remapMark(_ mark: FreeInkArticulation) throws -> FreeInkArticulation? {
            var owner = mark.measureID
            if case .chord(let id) = mark.attachment {
                guard let measure = original.measureContainingChordEvent(id: id) else { throw InkError.unknown }
                owner = measure.id
            }
            if let owner, original.measure(id: owner) == nil { throw InkError.unknown }
            if mark.attachment != nil, owner == nil { throw InkError.unknown }
            if let owner, !retainedIDs.contains(owner) { return nil }
            guard let target = FreeInkArticulationPlacement.target(for: mark, chart: original, pageLayout: before) else { throw InkError.unknown }
            let page = try pageContaining(target.markFrame, layout: before)
            if deleted.contains(page.index) { return nil }
            var result = mark
            if let point = mark.pagePoint {
                if deleted.contains(point.pageIndex), owner != nil { result.pagePoint = nil }
                else { result.pagePoint = try remapPoint(point) }
            }
            guard let targetAfter = FreeInkArticulationPlacement.target(for: result, chart: candidate, pageLayout: after) else { throw InkError.reflow }
            _ = try pageContaining(targetAfter.markFrame, layout: after)
            if mark.sourceInkData.isEmpty {
                if let point = mark.sourcePagePoint, !deleted.contains(point.pageIndex) {
                    result.sourcePagePoint = try remapPoint(point)
                } else if mark.sourcePagePoint != nil {
                    result.sourcePagePoint = FreeInkArticulationPlacement.pagePoint(at: targetAfter.center, pageLayout: after)
                }
                return result
            }
            let archive = try decode(mark.sourceInkData)
            guard !archive.strokes.isEmpty else {
                result.sourcePagePoint = FreeInkArticulationPlacement.pagePoint(at: targetAfter.center, pageLayout: after)
                return result
            }
            guard mark.sourceCoordinateSpace.map({ ChartPageInkDeletion.validSpace($0) }) ?? true else { throw InkError.source }
            if let sourceID = mark.sourceCoordinateSpace?.measureAnchors?.first?.measureID,
               mark.sourceCoordinateSpace?.measureAnchors?.count == 1, retainedIDs.contains(sourceID),
               let restored = FreeInkArticulationSourceInk.restore(archive,
                   source: mark.sourceCoordinateSpace, destination: afterSpace) {
                guard let oldRestore = FreeInkArticulationSourceInk.restore(archive,
                    source: mark.sourceCoordinateSpace, destination: beforeSpace),
                      try contained(oldRestore, localFrame: CGRect(origin: .zero, size: beforeFrame.size)) else { throw InkError.source }
                let oldPage = try pageContaining(oldRestore.bounds.offsetBy(dx: beforeFrame.minX, dy: beforeFrame.minY), layout: before)
                guard !deleted.contains(oldPage.index) else { throw InkError.source }
                let global = restored.bounds.offsetBy(dx: afterFrame.minX, dy: afterFrame.minY)
                _ = try pageContaining(global, layout: after)
                guard try contained(restored, localFrame: CGRect(origin: .zero, size: afterFrame.size)) else { throw InkError.source }
                result.sourcePagePoint = FreeInkArticulationPlacement.pagePoint(at:
                    CGPoint(x: global.midX, y: global.midY), pageLayout: after)
                return result
            }
            let restored: PKDrawing
            if let aligned = FreeInkArticulationSourceInk.restore(archive,
                source: mark.sourceCoordinateSpace, destination: beforeSpace) { restored = aligned }
            else if let point = mark.sourcePagePoint,
                    let center = FreeInkArticulationPlacement.center(for: point, pageLayout: before) {
                restored = archive.transformed(using: CGAffineTransform(
                    translationX: center.x - beforeFrame.minX - archive.bounds.midX,
                    y: center.y - beforeFrame.minY - archive.bounds.midY))
            } else if let space = mark.sourceCoordinateSpace,
                      space.measureAnchors?.isEmpty != false,
                      space.width == beforeSpace.width, space.height == beforeSpace.height { restored = archive }
            else { throw InkError.source }
            let moved = try remapDrawing(restored, deletingContent: false)
            let translation = CGAffineTransform(translationX: moved.bounds.midX - archive.bounds.midX,
                y: moved.bounds.midY - archive.bounds.midY)
            guard ChartPageInkDeletion.sameDrawing(archive.transformed(using: translation), moved) else { throw InkError.source }
            let global = moved.bounds.offsetBy(dx: afterFrame.minX, dy: afterFrame.minY)
            guard let point = FreeInkArticulationPlacement.pagePoint(at: CGPoint(x: global.midX, y: global.midY), pageLayout: after) else { throw InkError.source }
            result.sourceCoordinateSpace = nil
            result.sourcePagePoint = point
            return result
        }

        func decode(_ data: Data) throws -> PKDrawing {
            guard let drawing = try? PKDrawing(data: data) else { throw InkError.unknown }
            return drawing
        }

        func contained(_ drawing: PKDrawing, localFrame: CGRect) throws -> Bool {
            guard Self.valid(localFrame), drawing.strokes.allSatisfy({ Self.valid($0.renderBounds) }) else { throw InkError.unknown }
            return drawing.strokes.allSatisfy { localFrame.contains($0.renderBounds) }
        }

        func pageContaining(_ bounds: CGRect, layout: LeadSheetPageLayout) throws -> LeadSheetPaperPageLayout {
            guard Self.valid(bounds) else { throw InkError.unknown }
            let pages = layout.pages.filter { $0.frame.contains(bounds) }
            guard pages.count == 1 else { throw InkError.crossing }
            return pages[0]
        }

        static func measureIDs(on page: LeadSheetPaperPageLayout, layout: LeadSheetPageLayout) -> [UUID] {
            let ids = Set(page.systemIDs)
            return layout.systems.filter { ids.contains($0.id) }.flatMap(\.measures).compactMap(\.sourceMeasureID)
        }

        static func valid(_ frame: CGRect) -> Bool {
            !frame.isNull && !frame.isInfinite && frame.width > 0 && frame.height > 0
                && [frame.minX, frame.maxX, frame.minY, frame.maxY].allSatisfy(\.isFinite)
        }

        static func sameTransform(_ a: CGAffineTransform, _ b: CGAffineTransform) -> Bool {
            zip([a.a, a.b, a.c, a.d, a.tx, a.ty], [b.a, b.b, b.c, b.d, b.tx, b.ty]).allSatisfy { abs($0 - $1) < 0.001 }
        }
    }

    private static func validSpace(_ space: PersistentInkCoordinateSpace) -> Bool {
        guard space.width.isFinite, space.height.isFinite, space.width > 0, space.height > 0 else { return false }
        let measures = space.measureAnchors ?? [], chords = space.chordAnchors ?? []
        guard Set(measures.map(\.measureID)).count == measures.count,
              Set(chords.map(\.chordID)).count == chords.count else { return false }
        return measures.allSatisfy { Plan.valid($0.frame.rect) && ($0.staffFrame.map { Plan.valid($0.rect) } ?? true) }
            && chords.allSatisfy { Plan.valid($0.frame.rect)
                && ($0.registrationPoint.map { $0.x.isFinite && $0.y.isFinite } ?? true) }
    }

    private static func knownSpace(_ space: PersistentInkCoordinateSpace?, chart: Chart) -> Bool {
        guard let space, validSpace(space) else { return false }
        let ids = Set(chart.measures.map(\.id))
        return (space.measureAnchors ?? []).allSatisfy { ids.contains($0.measureID) }
            && (space.chordAnchors ?? []).allSatisfy { anchor in
                chart.measure(id: anchor.measureID)?.chordEvents.contains(where: { $0.id == anchor.chordID }) == true
            }
    }

    private static func groups(_ strokes: [PKStroke], padding: CGFloat) throws -> [[Int]] {
        var parent = Array(strokes.indices)
        var rank = [Int](repeating: 0, count: strokes.count)
        func root(_ index: Int) -> Int {
            var cursor = index
            while parent[cursor] != cursor { cursor = parent[cursor] }
            var node = index
            while parent[node] != node { let next = parent[node]; parent[node] = cursor; node = next }
            return cursor
        }
        let bounds = strokes.map { $0.renderBounds.insetBy(dx: -padding, dy: -padding) }
        let sorted = strokes.indices.sorted { bounds[$0].minY < bounds[$1].minY }
        var comparisons = 0
        for (offset, first) in sorted.enumerated() {
            for second in sorted.dropFirst(offset + 1) {
                if bounds[second].minY > bounds[first].maxY { break }
                comparisons += 1
                guard comparisons <= 250_000 else {
                    throw InkError(message: "The overlapping handwriting is too dense for this page deletion to be checked safely.")
                }
                if bounds[first].intersects(bounds[second]) {
                    let a = root(first), b = root(second)
                    if a != b {
                        if rank[a] < rank[b] { parent[a] = b }
                        else { parent[b] = a; if rank[a] == rank[b] { rank[a] += 1 } }
                    }
                }
            }
        }
        var result: [Int: [Int]] = [:]
        for index in strokes.indices { result[root(index), default: []].append(index) }
        return result.values.sorted { $0[0] < $1[0] }
    }

    private static func sameDrawing(_ lhs: PKDrawing, _ rhs: PKDrawing) -> Bool {
        guard lhs.strokes.count == rhs.strokes.count else { return false }
        for (a, b) in zip(lhs.strokes, rhs.strokes) {
            guard a.randomSeed == b.randomSeed, a.ink.inkType == b.ink.inkType,
                  a.ink.color.isEqual(b.ink.color), a.transform == b.transform,
                  a.path.creationDate == b.path.creationDate, a.path.count == b.path.count,
                  a.renderBounds == b.renderBounds else { return false }
            switch (a.mask, b.mask) {
            case (nil, nil): break
            case (let x?, let y?): guard CFEqual(x.cgPath, y.cgPath), x.usesEvenOddFillRule == y.usesEvenOddFillRule else { return false }
            default: return false
            }
            for (x, y) in zip(a.path, b.path) {
                guard x.location == y.location, x.size == y.size, x.opacity == y.opacity,
                      x.force == y.force, x.azimuth == y.azimuth, x.altitude == y.altitude,
                      x.timeOffset == y.timeOffset, x.secondaryScale == y.secondaryScale else { return false }
                if #available(iOS 26.0, *), x.threshold != y.threshold { return false }
            }
        }
        return true
    }
    #endif
}
