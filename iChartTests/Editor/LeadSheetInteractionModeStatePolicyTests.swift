#if canImport(UIKit)
import PencilKit
import UIKit
import XCTest
@testable import iChart

final class LeadSheetInteractionModeStatePolicyTests: XCTestCase {
    func testSavedRhythmicInkIndexIsSparseAndKeepsFirstDuplicateMeasure() throws {
        var measures = Chart.blank(title: "Synthetic index", measureCount: 4).measures
        let duplicateID = measures[0].id
        measures[1].id = duplicateID
        measures[1].handwrittenRhythmicNotationData = Data([1, 2])
        measures[2].handwrittenRhythmicNotationData = Data([3, 4])
        measures[2].handwrittenRhythmicNotationCoordinateSpace = PersistentInkCoordinateSpace(width: 120, height: 60)
        measures[3].handwrittenRhythmicNotationData = Data()

        let entries = LeadSheetSavedRhythmicInkIndex.entries(in: measures)

        XCTAssertNil(entries[duplicateID], "The first occurrence has no ink; a later duplicate must not replace it.")
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[measures[2].id]?.drawingData, Data([3, 4]))
        XCTAssertEqual(entries[measures[2].id]?.coordinateSpace,
            measures[2].handwrittenRhythmicNotationCoordinateSpace)
        XCTAssertNil(entries[measures[3].id])
    }

    func testSavedRhythmicInkIndexReadsEachInputOnceAndLookupsDoNotRescan() {
        var measures = Chart.blank(title: "Synthetic index", measureCount: 256).measures
        for index in measures.indices where index.isMultiple(of: 32) {
            measures[index].handwrittenRhythmicNotationData = Data([UInt8(index)])
        }
        var iteratorCount = 0
        var yieldedCount = 0
        let input = AnySequence<Measure> {
            iteratorCount += 1
            var iterator = measures.makeIterator()
            return AnyIterator<Measure> {
                guard let measure = iterator.next() else { return nil }
                yieldedCount += 1
                return measure
            }
        }

        let entries = LeadSheetSavedRhythmicInkIndex.entries(in: input)
        XCTAssertEqual(iteratorCount, 1)
        XCTAssertEqual(yieldedCount, measures.count)
        XCTAssertEqual(entries.count, 8)
        for _ in 0..<4 {
            for measure in measures {
                XCTAssertEqual(entries[measure.id]?.drawingData, measure.handwrittenRhythmicNotationData)
            }
        }
        XCTAssertEqual(iteratorCount, 1)
        XCTAssertEqual(yieldedCount, measures.count)
    }

    func testEditorPerformanceMetricsCountsDragAndChartWriteBackSignals() {
        var metrics = LeadSheetEditorPerformanceMetrics()

        metrics.recordLayoutInvalidation()
        metrics.recordChartWriteBack()
        metrics.recordInkPersistenceBackingRedrawSkipped()
        metrics.recordDragState(kind: .chordMove, state: .began)
        metrics.recordDragState(kind: .chordMove, state: .changed)
        metrics.recordDragState(kind: .chordMove, state: .changed)
        metrics.recordDragState(kind: .chordMove, state: .ended)

        let snapshot = metrics.testSnapshot
        XCTAssertEqual(snapshot["layout_invalidations"], 1)
        XCTAssertEqual(snapshot["chart_writebacks"], 1)
        XCTAssertEqual(snapshot["ink_persistence_backing_redraw_skips"], 1)
        XCTAssertEqual(snapshot["drag_begins"], 1)
        XCTAssertEqual(snapshot["drag_changes"], 2)
        XCTAssertEqual(snapshot["drag_commits"], 1)
        XCTAssertEqual(snapshot["drag_cancels"], 0)
        XCTAssertEqual(snapshot["chord_move_changes"], 2)
        XCTAssertEqual(snapshot["max_drag_changes"], 2)
    }

    func testEditorPerformanceMetricsCountsCancelledDragKinds() {
        var metrics = LeadSheetEditorPerformanceMetrics()

        metrics.recordDragState(kind: .measureResize, state: .began)
        metrics.recordDragState(kind: .measureResize, state: .changed)
        metrics.recordDragState(kind: .measureResize, state: .cancelled)
        metrics.recordDragState(kind: .roadmapMarkerMove, state: .began)
        metrics.recordDragState(kind: .roadmapMarkerMove, state: .changed)
        metrics.recordDragState(kind: .roadmapMarkerMove, state: .changed)
        metrics.recordDragState(kind: .roadmapMarkerMove, state: .failed)

        let snapshot = metrics.testSnapshot
        XCTAssertEqual(snapshot["drag_begins"], 2)
        XCTAssertEqual(snapshot["drag_changes"], 3)
        XCTAssertEqual(snapshot["drag_commits"], 0)
        XCTAssertEqual(snapshot["drag_cancels"], 2)
        XCTAssertEqual(snapshot["measure_resize_changes"], 1)
        XCTAssertEqual(snapshot["roadmap_marker_changes"], 2)
        XCTAssertEqual(snapshot["max_drag_changes"], 2)
    }

    func testEditorPerformanceMetricsPreservesActiveDragCountsAcrossFlush() {
        var metrics = LeadSheetEditorPerformanceMetrics()

        metrics.recordDragState(kind: .measureResize, state: .began)
        metrics.recordDragState(kind: .measureResize, state: .changed)
        metrics.recordDragState(kind: .measureResize, state: .changed)
        metrics.flush(reason: "test")
        metrics.recordDragState(kind: .measureResize, state: .changed)
        metrics.recordDragState(kind: .measureResize, state: .ended)

        let snapshot = metrics.testSnapshot
        XCTAssertEqual(snapshot["drag_changes"], 1)
        XCTAssertEqual(snapshot["drag_commits"], 1)
        XCTAssertEqual(snapshot["max_drag_changes"], 3)
    }

    func testChordEntryPreservesOriginalPenWeight() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .chordEntry)

        XCTAssertEqual(policy.inkTool.inkType, .pen)
        XCTAssertEqual(policy.inkTool.width, 2.5, accuracy: 0.001)
    }

    func testPersistentInkToolsUseFixedVisibleInk() {
        let chordPolicy = LeadSheetInteractionModeStatePolicy.resolve(for: .chordEntry)
        let freeWritePolicy = LeadSheetInteractionModeStatePolicy.resolve(for: .freeHand)

        assertPersistentInkColor(chordPolicy.inkTool.color)
        assertPersistentInkColor(freeWritePolicy.inkTool.color)
    }

    func testLiveInkCanvasForcesLightTraitForPencilKitCompositing() {
        let canvasView = PKCanvasView()

        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
            LeadSheetLiveInkCanvasAppearancePolicy.configure(canvasView)
        }

        XCTAssertEqual(canvasView.overrideUserInterfaceStyle, .light)
        XCTAssertEqual(canvasView.traitCollection.userInterfaceStyle, .light)
        XCTAssertEqual(canvasView.backgroundColor, .clear)
        XCTAssertFalse(canvasView.isOpaque)
    }

    func testPersistentInkNormalizationRecolorsWhiteInkWithoutChangingGeometry() throws {
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 2, y: 3),
                    CGPoint(x: 18, y: 14),
                    CGPoint(x: 25, y: 9)
                ],
                creationDate: Date(timeIntervalSince1970: 40),
                color: .white,
                randomSeed: 0xA11CE
            )
        ])
        let sourceSnapshot = try XCTUnwrap(LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))

        XCTAssertTrue(LeadSheetPersistentInkColorPolicy.needsNormalization(sourceDrawing))

        let normalizedDrawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(sourceDrawing)
        let normalizedSnapshot = try XCTUnwrap(LeadSheetInkDrawingSnapshot(drawing: normalizedDrawing))

        XCTAssertEqual(sourceSnapshot, normalizedSnapshot)
        XCTAssertEqual(normalizedDrawing.strokes.first?.randomSeed, 0xA11CE)
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(normalizedDrawing))
        XCTAssertEqual(normalizedDrawing.strokes.first?.ink.inkType, .pen)
        assertPersistentInkColor(try XCTUnwrap(normalizedDrawing.strokes.first?.ink.color))
    }

    func testPersistentInkNormalizationUpdatesSerializedWhiteInk() throws {
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 4, y: 5),
                    CGPoint(x: 30, y: 18)
                ],
                creationDate: Date(timeIntervalSince1970: 50),
                color: .white
            )
        ])

        let normalizedData = try XCTUnwrap(
            LeadSheetPersistentInkColorPolicy.normalizedDrawingData(sourceDrawing.dataRepresentation())
        )
        let normalizedDrawing = try PKDrawing(data: normalizedData)

        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(normalizedDrawing))
        assertPersistentInkColor(try XCTUnwrap(normalizedDrawing.strokes.first?.ink.color))
    }

    func testFreeInkPenArchivesKeepAllThreeStylesAndOriginalBytes() throws {
        let types: [PKInkingTool.InkType] = [.pen, .monoline, .fountainPen]
        let source = PKDrawing(strokes: types.enumerated().map { index, type in
            var styled = stroke(
                points: [CGPoint(x: 1, y: 2), CGPoint(x: 12, y: 8), CGPoint(x: 20, y: 4)],
                creationDate: Date(timeIntervalSince1970: 47 + Double(index)),
                size: CGSize(width: CGFloat(index + 2), height: CGFloat(index + 3)),
                randomSeed: UInt32(index + 1)
            )
            styled.ink = PKInk(type, color: LeadSheetPersistentInkColorPolicy.inkColor)
            return styled
        })
        let archive = source.dataRepresentation()
        // PencilKit may encode a monoline using the pen ink type and its stroke
        // geometry. Its own unmodified round trip is the reference on this OS.
        let native = try PKDrawing(data: archive)
        let serialized = LeadSheetPersistentInkColorPolicy.serialization(for: source)
        XCTAssertFalse(serialized.normalizationNeeded)
        XCTAssertEqual(serialized.drawingData, archive)
        let data = try XCTUnwrap(normalizedPersistentInkDrawingData(archive))
        XCTAssertEqual(data, archive, "Loading a supported drawing must preserve the exact archive.")
        let restored = try PKDrawing(data: data)
        XCTAssertEqual(restored.strokes.count, types.count)
        XCTAssertEqual(restored.strokes.map(\.randomSeed), [1, 2, 3])
        for (stroke, reference) in zip(restored.strokes, native.strokes) {
            XCTAssertEqual(stroke.ink.inkType, reference.ink.inkType)
            XCTAssertEqual(stroke.path.map(\.size), reference.path.map(\.size))
            XCTAssertEqual(stroke.path.map(\.location), reference.path.map(\.location))
            XCTAssertEqual(stroke.path.map(\.force), reference.path.map(\.force))
            assertPersistentInkColor(stroke.ink.color)
        }
    }

    func testNormalizingLegacyMarkerPreservesNeighboringStyledStroke() throws {
        let points = [CGPoint(x: 1, y: 2), CGPoint(x: 8, y: 10), CGPoint(x: 17, y: 5)]
        var fountain = stroke(points: points, creationDate: Date(timeIntervalSince1970: 48),
            size: CGSize(width: 4, height: 6),
            transform: CGAffineTransform(translationX: 10, y: 8), randomSeed: 42)
        fountain.ink = PKInk(.fountainPen, color: LeadSheetPersistentInkColorPolicy.inkColor)
        var marker = stroke(points: points, creationDate: Date(timeIntervalSince1970: 49))
        marker.ink = PKInk(.marker, color: .white)

        let result = LeadSheetPersistentInkColorPolicy.normalizedDrawing(PKDrawing(strokes: [fountain, marker]))
        XCTAssertEqual(result.strokes.map { $0.ink.inkType }, [.fountainPen, .pen])
        let styled = try XCTUnwrap(result.strokes.first)
        XCTAssertEqual(styled.path.map(\.size), fountain.path.map(\.size))
        XCTAssertEqual(styled.path.map(\.force), fountain.path.map(\.force))
        XCTAssertEqual(styled.randomSeed, fountain.randomSeed)
        XCTAssertEqual(styled.transform, fountain.transform)
        assertPersistentInkColor(try XCTUnwrap(result.strokes.last?.ink.color))
    }

    func testPersistentInkSerializationReportsWhetherItNormalizedTheDrawing() throws {
        let whiteDrawing = PKDrawing(strokes: [
            stroke(
                points: [CGPoint(x: 4, y: 5), CGPoint(x: 30, y: 18)],
                creationDate: Date(timeIntervalSince1970: 51),
                color: .white
            )
        ])
        let normalizedDrawing = LeadSheetPersistentInkColorPolicy.normalizedDrawing(whiteDrawing)

        let whiteSerialization = LeadSheetPersistentInkColorPolicy.serialization(for: whiteDrawing)
        let normalizedSerialization = LeadSheetPersistentInkColorPolicy.serialization(for: normalizedDrawing)
        let emptySerialization = LeadSheetPersistentInkColorPolicy.serialization(for: PKDrawing())

        XCTAssertTrue(whiteSerialization.normalizationNeeded)
        XCTAssertFalse(normalizedSerialization.normalizationNeeded)
        XCTAssertFalse(emptySerialization.normalizationNeeded)
        XCTAssertNil(emptySerialization.drawingData)
        let persistedWhiteDrawing = try PKDrawing(data: XCTUnwrap(whiteSerialization.drawingData))
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(persistedWhiteDrawing))
        XCTAssertEqual(
            normalizedSerialization.drawingData,
            LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: normalizedDrawing)
        )
    }

    func testPersistentInkCoordinateSpaceTransformsLandscapeDrawingIntoPortraitFrame() throws {
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 200, y: 100),
                    CGPoint(x: 240, y: 120)
                ],
                creationDate: Date(timeIntervalSince1970: 55),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: PersistentInkCoordinateSpace(width: 1000, height: 500),
            targetCoordinateSpace: PersistentInkCoordinateSpace(width: 500, height: 1000)
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }

        XCTAssertEqual(transformedBounds.minX, sourceBounds.minX * 0.5, accuracy: 3)
        XCTAssertEqual(transformedBounds.minY, sourceBounds.minY * 2, accuracy: 3)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width * 0.5, accuracy: 3)
        XCTAssertEqual(transformedBounds.height, sourceBounds.height * 2, accuracy: 3)
    }

    func testPageInkKeepsAbsoluteGeometryWhenMeasureFramesChange() throws {
        let measureID = UUID()
        let sourceMeasureFrame = CGRect(x: 100, y: 40, width: 120, height: 80)
        let targetMeasureFrame = CGRect(x: 210, y: 52, width: 180, height: 96)
        let sourceCoordinateSpace = PersistentInkCoordinateSpace(
            width: 500,
            height: 300,
            measureAnchors: [
                try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measureID, frame: sourceMeasureFrame))
            ]
        )
        let targetCoordinateSpace = PersistentInkCoordinateSpace(
            width: 700,
            height: 300,
            measureAnchors: [
                try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measureID, frame: targetMeasureFrame))
            ]
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: sourceMeasureFrame.minX + 38, y: sourceMeasureFrame.minY + 24),
                    CGPoint(x: sourceMeasureFrame.minX + 58, y: sourceMeasureFrame.minY + 34)
                ],
                creationDate: Date(timeIntervalSince1970: 56),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let pageScaledMidX = sourceBounds.midX * targetCoordinateSpace.size.width / sourceCoordinateSpace.size.width

        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: transformedDrawing),
            LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))
        XCTAssertEqual(transformedBounds.midX, sourceBounds.midX, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.midY, sourceBounds.midY, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertEqual(transformedBounds.height, sourceBounds.height, accuracy: 1)
        XCTAssertGreaterThan(abs(transformedBounds.midX - pageScaledMidX), 20)
    }

    func testPageInkFromRemovedMeasureDoesNotCompressIntoShorterDocument() throws {
        let removedMeasureID = UUID()
        let survivingMeasureID = UUID()
        let sourceCoordinateSpace = PersistentInkCoordinateSpace(
            width: 724,
            height: 2944,
            measureAnchors: [
                try XCTUnwrap(
                    PersistentInkMeasureAnchor(
                        measureID: survivingMeasureID,
                        frame: CGRect(x: 80, y: 220, width: 280, height: 92)
                    )
                ),
                try XCTUnwrap(
                    PersistentInkMeasureAnchor(
                        measureID: removedMeasureID,
                        frame: CGRect(x: 80, y: 1560, width: 280, height: 92)
                    )
                )
            ]
        )
        let targetCoordinateSpace = PersistentInkCoordinateSpace(
            width: 724,
            height: 1248,
            measureAnchors: [
                try XCTUnwrap(
                    PersistentInkMeasureAnchor(
                        measureID: survivingMeasureID,
                        frame: CGRect(x: 80, y: 220, width: 280, height: 92)
                    )
                )
            ]
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 140, y: 1590),
                    CGPoint(x: 170, y: 1608)
                ],
                creationDate: Date(timeIntervalSince1970: 56.5),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let wholeDocumentScaledMidY = sourceBounds.midY
            * targetCoordinateSpace.size.height / sourceCoordinateSpace.size.height

        XCTAssertEqual(transformedBounds.midX, sourceBounds.midX, accuracy: 1)
        XCTAssertEqual(transformedBounds.midY, sourceBounds.midY, accuracy: 1)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertEqual(transformedBounds.height, sourceBounds.height, accuracy: 1)
        XCTAssertGreaterThan(abs(transformedBounds.midY - wholeDocumentScaledMidY), 800)
    }

    func testPageInkAboveAMeasureKeepsAbsolutePositionAcrossRotation() throws {
        let measureID = UUID()
        let sourceMeasureFrame = CGRect(x: 250, y: 148, width: 186, height: 120)
        let targetMeasureFrame = CGRect(x: 310, y: 132, width: 240, height: 126)
        let sourceCoordinateSpace = PersistentInkCoordinateSpace(
            width: 724,
            height: 1120,
            measureAnchors: [
                try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measureID, frame: sourceMeasureFrame))
            ]
        )
        let targetCoordinateSpace = PersistentInkCoordinateSpace(
            width: 1020,
            height: 724,
            measureAnchors: [
                try XCTUnwrap(PersistentInkMeasureAnchor(measureID: measureID, frame: targetMeasureFrame))
            ]
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: sourceMeasureFrame.minX + 34, y: sourceMeasureFrame.minY - 31),
                    CGPoint(x: sourceMeasureFrame.minX + 38, y: sourceMeasureFrame.minY - 8)
                ],
                creationDate: Date(timeIntervalSince1970: 57),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let pageScaledMidY = sourceBounds.midY * targetCoordinateSpace.size.height / sourceCoordinateSpace.size.height

        XCTAssertLessThan(sourceBounds.midY, sourceMeasureFrame.minY)
        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: transformedDrawing),
            LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))
        XCTAssertEqual(transformedBounds.midX, sourceBounds.midX, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.midY, sourceBounds.midY, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertEqual(transformedBounds.height, sourceBounds.height, accuracy: 1)
        XCTAssertGreaterThan(abs(transformedBounds.midY - pageScaledMidY), 20)
    }

    func testUnanchoredPageInkKeepsAbsolutePositionAndShapeAcrossRotation() throws {
        let measureID = UUID()
        let sourceCoordinateSpace = PersistentInkCoordinateSpace(
            width: 700,
            height: 1_200,
            measureAnchors: [
                try XCTUnwrap(
                    PersistentInkMeasureAnchor(
                        measureID: measureID,
                        frame: CGRect(x: 80, y: 180, width: 140, height: 72)
                    )
                )
            ]
        )
        let targetCoordinateSpace = PersistentInkCoordinateSpace(
            width: 1_100,
            height: 900,
            measureAnchors: [
                try XCTUnwrap(
                    PersistentInkMeasureAnchor(
                        measureID: measureID,
                        frame: CGRect(x: 90, y: 160, width: 240, height: 72)
                    )
                )
            ]
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [CGPoint(x: 500, y: 700), CGPoint(x: 560, y: 724)],
                creationDate: Date(timeIntervalSince1970: 57.5),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = try XCTUnwrap(sourceDrawing.strokes.first?.renderBounds)
        let transformedBounds = try XCTUnwrap(transformedDrawing.strokes.first?.renderBounds)

        XCTAssertEqual(
            transformedBounds.midX,
            sourceBounds.midX,
            accuracy: 0.001
        )
        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: transformedDrawing),
            LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))
        XCTAssertEqual(transformedBounds.midY, sourceBounds.midY, accuracy: 1)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertEqual(transformedBounds.height, sourceBounds.height, accuracy: 1)
    }

    func testPageInkCoordinateSpaceCapturesChordAnchorsRelativeToPageFrame() throws {
        let chart = try simpleChordFreeWriteRotationReproChart()
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 792, height: 1200)
        )
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let coordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
                for: .page(frame: pageFrame),
                pageLayout: layout
            )
        )
        let measures = try XCTUnwrap(layout.systems.first?.measures)
        XCTAssertGreaterThan(measures.count, 1)
        let secondMeasure = measures[1]
        let firstChordLayout = try XCTUnwrap(secondMeasure.chordLayouts.first)
        let firstChordAnchor = try XCTUnwrap(
            coordinateSpace.chordAnchors?.first { $0.chordID == firstChordLayout.id }
        )
        let registrationPoint = try XCTUnwrap(firstChordAnchor.registrationPoint?.point)

        XCTAssertEqual(coordinateSpace.chordAnchors?.count, 2)
        XCTAssertGreaterThan(chart.measures.count, 1)
        XCTAssertEqual(firstChordAnchor.measureID, chart.measures[1].id)
        XCTAssertEqual(
            firstChordAnchor.frame.rect.minX,
            firstChordLayout.frame.minX - pageFrame.minX,
            accuracy: 0.001
        )
        XCTAssertEqual(
            firstChordAnchor.frame.rect.minY,
            firstChordLayout.frame.minY - pageFrame.minY,
            accuracy: 0.001
        )
        XCTAssertEqual(
            registrationPoint.x,
            firstChordLayout.snapGuideTarget.x - pageFrame.minX,
            accuracy: 0.001
        )
        XCTAssertEqual(
            registrationPoint.y,
            firstChordLayout.snapGuideTarget.y - pageFrame.minY,
            accuracy: 0.001
        )
    }

    func testPageInkKeepsAbsolutePositionAndSizeWhenChordFrameWidens() throws {
        let measureID = UUID()
        let chordID = UUID()
        let sourceCoordinateSpace = try XCTUnwrap(
            PersistentInkCoordinateSpace(
                width: 320,
                height: 220,
                chordAnchors: [
                    try XCTUnwrap(
                        PersistentInkChordAnchor(
                            measureID: measureID,
                            chordID: chordID,
                            frame: CGRect(x: 100, y: 80, width: 40, height: 32),
                            registrationPoint: CGPoint(x: 100, y: 120)
                        )
                    )
                ]
            )
        )
        let targetCoordinateSpace = try XCTUnwrap(
            PersistentInkCoordinateSpace(
                width: 480,
                height: 220,
                chordAnchors: [
                    try XCTUnwrap(
                        PersistentInkChordAnchor(
                            measureID: measureID,
                            chordID: chordID,
                            frame: CGRect(x: 160, y: 80, width: 88, height: 32),
                            registrationPoint: CGPoint(x: 160, y: 120)
                        )
                    )
                ]
            )
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 148, y: 50),
                    CGPoint(x: 160, y: 62)
                ],
                creationDate: Date(timeIntervalSince1970: 59),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let scaledMidX = 160 + (sourceBounds.midX - 100) * (88 / 40)

        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: transformedDrawing),
            LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))
        XCTAssertEqual(transformedBounds.midX, sourceBounds.midX, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertGreaterThan(abs(transformedBounds.midX - scaledMidX), 20)
    }

    func testSimplePageInkRemainsFixedAcrossKeyAndChordTransposition() throws {
        let chart = try simpleChordFreeWriteRotationReproChart()
        let pageSize = CGSize(width: 792, height: 1_120)
        let currentLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let currentFrame = LeadSheetActiveInkScope.pageWritingFrame(for: currentLayout)
        let currentCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: currentLayout,
                relativeTo: currentFrame
            )
        )
        let chordAnchor = try XCTUnwrap(currentCoordinateSpace.chordAnchors?.first)
        let chordRegistrationPoint = try XCTUnwrap(chordAnchor.registrationPoint?.point)
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: chordRegistrationPoint.x + 2, y: chordRegistrationPoint.y - 10),
                    CGPoint(x: chordRegistrationPoint.x + 16, y: chordRegistrationPoint.y + 4)
                ],
                creationDate: Date(timeIntervalSince1970: 59.5),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            ),
            stroke(
                points: [CGPoint(x: 180, y: 720), CGPoint(x: 260, y: 736)],
                creationDate: Date(timeIntervalSince1970: 59.6),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        var keyChangedChart = chart
        XCTAssertTrue(
            keyChangedChart.setDisplayedDocumentKey(chart.displayedDocumentKey.transposed(by: 1))
        )
        var chordTransposedChart = chart
        chordTransposedChart.transposeChordsByHalfSteps(1)

        for (label, targetChart) in [
            ("key", keyChangedChart),
            ("transpose", chordTransposedChart)
        ] {
            let targetLayout = LeadSheetPageLayoutEngine.pageLayout(
                for: targetChart,
                pageSize: pageSize
            )
            let targetFrame = LeadSheetActiveInkScope.pageWritingFrame(for: targetLayout)
            let targetCoordinateSpace = try XCTUnwrap(
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                    for: targetLayout,
                    relativeTo: targetFrame
                )
            )
            let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                drawing,
                sourceCoordinateSpace: currentCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            )

            XCTAssertEqual(transformedDrawing.strokes.count, drawing.strokes.count)
            for (sourceStroke, targetStroke) in zip(drawing.strokes, transformedDrawing.strokes) {
                XCTAssertEqual(
                    targetStroke.renderBounds.midX,
                    sourceStroke.renderBounds.midX,
                    accuracy: 0.5,
                    "\(label) moved page ink horizontally."
                )
                XCTAssertEqual(
                    targetStroke.renderBounds.midY,
                    sourceStroke.renderBounds.midY,
                    accuracy: 0.5,
                    "\(label) moved page ink vertically."
                )
            }
        }
    }

    func testDenseSimplePageInkRemainsFixedAcrossKeyAndChordTransposition() throws {
        var chart = Chart.blank(
            title: "Dense Stable Simple Ink",
            key: .cMajor,
            measureCount: 4,
            layoutStyle: .simpleChordSheet
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        for (text, fraction) in [("C", 0.05), ("E/G", 0.3), ("G/B", 0.55), ("B7/D#", 0.8)] {
            XCTAssertTrue(
                chart.appendRecognizedChord(
                    try ChordSymbolParser.parse(text),
                    rawInput: text,
                    to: measureID,
                    atFraction: fraction
                )
            )
        }

        let pageSize = CGSize(width: 900, height: 1_400)
        let currentLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let currentFrame = LeadSheetActiveInkScope.pageWritingFrame(for: currentLayout)
        let currentCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: currentLayout,
                relativeTo: currentFrame
            )
        )
        let chordRegistrationPoint = try XCTUnwrap(
            currentCoordinateSpace.chordAnchors?.first?.registrationPoint?.point
        )
        let lastMeasureFrame = try XCTUnwrap(currentCoordinateSpace.measureAnchors?.last?.frame.rect)
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: chordRegistrationPoint.x + 2, y: chordRegistrationPoint.y - 10),
                    CGPoint(x: chordRegistrationPoint.x + 16, y: chordRegistrationPoint.y + 4)
                ],
                creationDate: Date(timeIntervalSince1970: 59.7),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            ),
            stroke(
                points: [
                    CGPoint(x: lastMeasureFrame.midX - 12, y: lastMeasureFrame.midY),
                    CGPoint(x: lastMeasureFrame.midX + 12, y: lastMeasureFrame.midY + 8)
                ],
                creationDate: Date(timeIntervalSince1970: 59.8),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        var keyChangedChart = chart
        XCTAssertTrue(keyChangedChart.setDisplayedDocumentKey(.cSharpMajor))
        var chordTransposedChart = chart
        chordTransposedChart.transposeChordsByHalfSteps(1)

        for (label, targetChart) in [("key", keyChangedChart), ("transpose", chordTransposedChart)] {
            let targetLayout = LeadSheetPageLayoutEngine.pageLayout(for: targetChart, pageSize: pageSize)
            let targetFrame = LeadSheetActiveInkScope.pageWritingFrame(for: targetLayout)
            let targetCoordinateSpace = try XCTUnwrap(
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                    for: targetLayout,
                    relativeTo: targetFrame
                )
            )
            let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                drawing,
                sourceCoordinateSpace: currentCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            )

            XCTAssertEqual(
                targetCoordinateSpace.measureAnchors,
                currentCoordinateSpace.measureAnchors,
                "\(label) changed Simple Sheet measure anchors."
            )
            XCTAssertEqual(
                targetCoordinateSpace.chordAnchors?.map(\.registrationPoint),
                currentCoordinateSpace.chordAnchors?.map(\.registrationPoint),
                "\(label) changed Simple Sheet chord registration points."
            )
            for (sourceStroke, targetStroke) in zip(drawing.strokes, transformedDrawing.strokes) {
                XCTAssertEqual(targetStroke.renderBounds.midX, sourceStroke.renderBounds.midX, accuracy: 0.5)
                XCTAssertEqual(targetStroke.renderBounds.midY, sourceStroke.renderBounds.midY, accuracy: 0.5)
            }
        }
    }

    func testReplayDeviceSimplePageInkRemainsFixedAcrossKeyAndChordTransposition() throws {
        guard ProcessInfo.processInfo.environment["ICHART_REPLAY_PAGE_INK_SETTINGS"] == "1" else {
            throw XCTSkip("Set ICHART_REPLAY_PAGE_INK_SETTINGS=1 with ICHART_STATE to replay saved page ink.")
        }
        guard let statePath = ProcessInfo.processInfo.environment["ICHART_STATE"] else {
            throw XCTSkip("Set ICHART_STATE to a device or simulator library-state.json.")
        }

        let repository = FileChartRepository(url: URL(fileURLWithPath: statePath))
        let snapshot = try XCTUnwrap(try repository.loadSnapshot())
        let requestedTitle = ProcessInfo.processInfo.environment["ICHART_REPLAY_CHART_TITLE"]
        let chart = try XCTUnwrap(snapshot.charts.first { candidate in
            candidate.layoutStyle == .simpleChordSheet
                && candidate.pageHandwrittenNotationData?.isEmpty == false
                && (requestedTitle == nil || candidate.title == requestedTitle)
        })
        let drawingData = try XCTUnwrap(chart.pageHandwrittenNotationData)
        let sourceDrawing = try PKDrawing(data: drawingData)
        let sourceCoordinateSpace = try XCTUnwrap(chart.pageHandwrittenNotationCoordinateSpace)
        let pageSize = CGSize(
            width: sourceCoordinateSpace.width + 76,
            height: sourceCoordinateSpace.height + 80
        )
        let currentLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let currentFrame = LeadSheetActiveInkScope.pageWritingFrame(for: currentLayout)
        let currentCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: currentLayout,
                relativeTo: currentFrame
            )
        )
        let currentDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: currentCoordinateSpace
        )

        var keyChangedChart = chart
        XCTAssertTrue(
            keyChangedChart.setDisplayedDocumentKey(chart.displayedDocumentKey.transposed(by: 1))
        )
        var chordTransposedChart = chart
        chordTransposedChart.transposeChordsByHalfSteps(1)

        for (label, targetChart) in [
            ("key", keyChangedChart),
            ("transpose", chordTransposedChart)
        ] {
            let targetLayout = LeadSheetPageLayoutEngine.pageLayout(
                for: targetChart,
                pageSize: pageSize
            )
            let targetFrame = LeadSheetActiveInkScope.pageWritingFrame(for: targetLayout)
            let targetCoordinateSpace = try XCTUnwrap(
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                    for: targetLayout,
                    relativeTo: targetFrame
                )
            )
            let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
                currentDrawing,
                sourceCoordinateSpace: currentCoordinateSpace,
                targetCoordinateSpace: targetCoordinateSpace
            )
            let movements = zip(currentDrawing.strokes, transformedDrawing.strokes).map { source, target in
                hypot(
                    target.renderBounds.midX - source.renderBounds.midX,
                    target.renderBounds.midY - source.renderBounds.midY
                )
            }
            let movedStrokeCount = movements.filter { $0 > 0.5 }.count
            let maximumMovement = movements.max() ?? 0
            let sourceMeasureFrames = Dictionary(
                uniqueKeysWithValues: (currentCoordinateSpace.measureAnchors ?? []).map {
                    ($0.measureID, $0.frame.rect)
                }
            )
            let changedMeasureFrames = (targetCoordinateSpace.measureAnchors ?? []).filter { anchor in
                sourceMeasureFrames[anchor.measureID] != anchor.frame.rect
            }.count
            let maximumMovementText = String(format: "%.2f", maximumMovement)

            print(
                "page_ink_settings label=\(label) strokes=\(sourceDrawing.strokes.count) "
                    + "moved=\(movedStrokeCount) max=\(maximumMovementText) "
                    + "changed_measures=\(changedMeasureFrames) "
                    + "saved=\(Int(sourceCoordinateSpace.width))x\(Int(sourceCoordinateSpace.height)) "
                    + "current=\(Int(currentCoordinateSpace.width))x\(Int(currentCoordinateSpace.height)) "
                    + "target=\(Int(targetCoordinateSpace.width))x\(Int(targetCoordinateSpace.height))"
            )

            XCTAssertEqual(transformedDrawing.strokes.count, currentDrawing.strokes.count)
            XCTAssertEqual(movedStrokeCount, 0, "\(label) moved saved page ink by up to \(maximumMovement) points.")
        }
    }

    func testReplayRhythmKeyChangeKeepsDeviceRowsAndInkVerticallyStable() throws {
        guard ProcessInfo.processInfo.environment["ICHART_REPLAY_RHYTHM_KEY_LAYOUT"] == "1" else {
            throw XCTSkip(
                "Set ICHART_REPLAY_RHYTHM_KEY_LAYOUT=1 with ICHART_STATE_BEFORE and ICHART_STATE_AFTER."
            )
        }
        guard let beforeStatePath = ProcessInfo.processInfo.environment["ICHART_STATE_BEFORE"],
              let afterStatePath = ProcessInfo.processInfo.environment["ICHART_STATE_AFTER"] else {
            throw XCTSkip("Set both captured device library-state paths.")
        }

        let beforeSnapshot = try XCTUnwrap(
            try FileChartRepository(url: URL(fileURLWithPath: beforeStatePath)).loadSnapshot()
        )
        let afterSnapshot = try XCTUnwrap(
            try FileChartRepository(url: URL(fileURLWithPath: afterStatePath)).loadSnapshot()
        )
        let requestedTitle = ProcessInfo.processInfo.environment["ICHART_REPLAY_CHART_TITLE"]
            ?? "Nadie Como Tú"
        let beforeChart = try XCTUnwrap(beforeSnapshot.charts.first { $0.title == requestedTitle })
        let afterChart = try XCTUnwrap(afterSnapshot.charts.first { $0.id == beforeChart.id })
        let beforeDrawingData = try XCTUnwrap(beforeChart.pageHandwrittenNotationData)
        let afterDrawingData = try XCTUnwrap(afterChart.pageHandwrittenNotationData)
        let savedCoordinateSpace = try XCTUnwrap(beforeChart.pageHandwrittenNotationCoordinateSpace)
        let pageSize = CGSize(width: 800, height: 2_168)
        let beforeLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: beforeChart,
            pageSize: pageSize
        )
        let afterLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: afterChart,
            pageSize: pageSize
        )
        let beforeRows = beforeLayout.systems.map {
            $0.measures.compactMap(\.sourceMeasureID)
        }
        let afterRows = afterLayout.systems.map {
            $0.measures.compactMap(\.sourceMeasureID)
        }

        XCTAssertEqual(beforeDrawingData, afterDrawingData, "The key transaction rewrote the saved ink bytes.")
        XCTAssertEqual(beforeRows, afterRows, "The key transaction changed rendered measure rows.")
        XCTAssertEqual(beforeRows.map(\.count), [4, 4, 5, 2, 5, 2])

        let beforePageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: beforeLayout)
        let afterPageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: afterLayout)
        let beforeCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: beforeLayout,
                relativeTo: beforePageFrame
            )
        )
        let afterCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: afterLayout,
                relativeTo: afterPageFrame
            )
        )
        let sourceDrawing = try PKDrawing(data: beforeDrawingData)
        let beforeDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: savedCoordinateSpace,
            targetCoordinateSpace: beforeCoordinateSpace
        )
        let afterDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            beforeDrawing,
            sourceCoordinateSpace: beforeCoordinateSpace,
            targetCoordinateSpace: afterCoordinateSpace
        )
        let movements = zip(beforeDrawing.strokes, afterDrawing.strokes).map { source, target in
            (
                x: abs(target.renderBounds.midX - source.renderBounds.midX),
                y: abs(target.renderBounds.midY - source.renderBounds.midY)
            )
        }
        let maximumHorizontalMovement = movements.map(\.x).max() ?? 0
        let maximumVerticalMovement = movements.map(\.y).max() ?? 0

        print(
            "rhythm_key_layout title=\(requestedTitle) strokes=\(sourceDrawing.strokes.count) "
                + "rows_before=\(beforeRows.map(\.count)) rows_after=\(afterRows.map(\.count)) "
                + "max_dx=\(String(format: "%.2f", maximumHorizontalMovement)) "
                + "max_dy=\(String(format: "%.2f", maximumVerticalMovement))"
        )

        XCTAssertEqual(afterDrawing.strokes.count, beforeDrawing.strokes.count)
        XCTAssertLessThanOrEqual(
            maximumVerticalMovement,
            0.5,
            "Changing key moved existing page ink between systems."
        )
    }

    func testLegacyPageInkRetainsStoredCoordinateMetadataAndGeometryAcrossRotation() throws {
        let chart = try simpleChordFreeWriteRotationReproChart()
        let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 792, height: 1200)
        )
        let targetLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 980, height: 1200)
        )
        let sourcePageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: sourceLayout)
        let targetPageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: targetLayout)
        let sourceMeasures = try XCTUnwrap(sourceLayout.systems.first?.measures)
        let targetMeasures = try XCTUnwrap(targetLayout.systems.first?.measures)
        XCTAssertGreaterThan(sourceMeasures.count, 1)
        XCTAssertGreaterThan(targetMeasures.count, 1)
        let sourceMeasure = sourceMeasures[1]
        let targetMeasure = targetMeasures[1]
        let sourceDMinor = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.text == "D-11" })
        let sourceDMinorAnchorFrame = relativeFrame(sourceDMinor.frame, to: sourcePageFrame)
        let sourceMeasureAnchorFrame = relativeFrame(sourceMeasure.chordWritingFrame, to: sourcePageFrame)
        let targetMeasureAnchorFrame = relativeFrame(targetMeasure.chordWritingFrame, to: targetPageFrame)
        let legacySourceCoordinateSpace = try XCTUnwrap(
            PersistentInkCoordinateSpace(
                size: sourcePageFrame.size,
                measureAnchors: LeadSheetPersistentInkCoordinateSpacePolicy.measureAnchors(
                    in: sourceLayout,
                    relativeTo: sourcePageFrame
                )
            )
        )
        let sourceCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageSourceCoordinateSpace(
                legacySourceCoordinateSpace,
                chart: chart
            )
        )
        let targetCoordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: targetLayout,
                relativeTo: targetPageFrame
            )
        )
        let sourceDrawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(
                        x: sourceDMinorAnchorFrame.minX + 18,
                        y: sourceDMinorAnchorFrame.minY - 42
                    ),
                    CGPoint(
                        x: sourceDMinorAnchorFrame.minX + 26,
                        y: sourceDMinorAnchorFrame.minY - 8
                    )
                ],
                creationDate: Date(timeIntervalSince1970: 58),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])

        let transformedDrawing = LeadSheetPersistentInkCoordinateSpacePolicy.drawing(
            sourceDrawing,
            sourceCoordinateSpace: sourceCoordinateSpace,
            targetCoordinateSpace: targetCoordinateSpace
        )
        let sourceBounds = sourceDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let transformedBounds = transformedDrawing.strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
        let measureScaledMidX = targetMeasureAnchorFrame.minX
            + (sourceBounds.midX - sourceMeasureAnchorFrame.minX)
                * targetMeasureAnchorFrame.width / sourceMeasureAnchorFrame.width

        XCTAssertNil(legacySourceCoordinateSpace.chordAnchors)
        XCTAssertEqual(sourceCoordinateSpace, legacySourceCoordinateSpace)
        XCTAssertNil(sourceCoordinateSpace.chordAnchors)
        XCTAssertLessThan(sourceBounds.midY, sourceDMinorAnchorFrame.minY)
        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: transformedDrawing),
            LeadSheetInkDrawingSnapshot(drawing: sourceDrawing))
        XCTAssertEqual(transformedBounds.midX, sourceBounds.midX, accuracy: 0.001)
        XCTAssertEqual(transformedBounds.width, sourceBounds.width, accuracy: 1)
        XCTAssertGreaterThan(abs(transformedBounds.midX - measureScaledMidX), 6)
    }

    func testPageInkCoordinateSpaceCapturesMeasureAnchorsRelativeToPageFrame() throws {
        let chart = Chart.blank(title: "Simple", measureCount: 3, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 820, height: 1180)
        )
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let coordinateSpace = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
                for: .page(frame: pageFrame),
                pageLayout: layout
            )
        )
        let firstMeasure = try XCTUnwrap(layout.systems.first?.measures.first)
        let firstAnchor = try XCTUnwrap(coordinateSpace.measureAnchors?.first)

        XCTAssertEqual(coordinateSpace.measureAnchors?.count, chart.measures.count)
        XCTAssertEqual(firstAnchor.measureID, try XCTUnwrap(chart.measures.first?.id))
        XCTAssertEqual(
            firstAnchor.frame.rect.minX,
            firstMeasure.chordWritingFrame.minX - pageFrame.minX,
            accuracy: 0.001
        )
        XCTAssertEqual(
            firstAnchor.frame.rect.minY,
            firstMeasure.chordWritingFrame.minY - pageFrame.minY,
            accuracy: 0.001
        )
    }

    func testInkScopeIdentitySeparatesFreeWriteFromOtherCanvasScopes() {
        let measureID = UUID()

        XCTAssertEqual(
            LeadSheetActiveInkScope.page(frame: CGRect(x: 0, y: 0, width: 700, height: 1000)).identity,
            .page
        )
        XCTAssertNotEqual(
            LeadSheetActiveInkScope.page(frame: CGRect(x: 0, y: 0, width: 700, height: 1000)).identity,
            LeadSheetActiveInkScope.chords(
                frame: CGRect(x: 10, y: 20, width: 500, height: 120),
                inputFrames: []
            ).identity
        )
        XCTAssertEqual(
            LeadSheetActiveInkScope.rhythmicMeasure(
                measureID: measureID,
                frame: CGRect(x: 20, y: 40, width: 180, height: 80)
            ).identity,
            .rhythmicMeasure(measureID)
        )
    }

    func testSavedInkRendererKeepsPersistentInkDarkWhenCurrentTraitIsDark() throws {
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 4, y: 18),
                    CGPoint(x: 18, y: 4),
                    CGPoint(x: 34, y: 28)
                ],
                creationDate: Date(timeIntervalSince1970: 60),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])
        let drawingData = try XCTUnwrap(
            LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing)
        )
        var renderedImage: UIImage?

        UITraitCollection(userInterfaceStyle: .dark).performAsCurrent {
            renderedImage = LeadSheetSavedInkRenderer.renderedInkImage(
                drawingData,
                size: CGSize(width: 40, height: 40),
                scale: 1
            )
        }

        let medianLuminance = try XCTUnwrap(
            medianVisiblePixelLuminance(in: try XCTUnwrap(renderedImage).cgImage)
        )
        XCTAssertLessThan(medianLuminance, 0.25)
    }

    func testSavedInkRendererReusesIdenticalRasterizedInkImage() throws {
        LeadSheetSavedInkRenderer.resetRenderedInkImageCacheForTesting()
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 4, y: 18),
                    CGPoint(x: 18, y: 4),
                    CGPoint(x: 34, y: 28)
                ],
                creationDate: Date(timeIntervalSince1970: 61),
                color: LeadSheetPersistentInkColorPolicy.inkColor
            )
        ])
        let drawingData = try XCTUnwrap(
            LeadSheetPersistentInkColorPolicy.persistentDrawingData(for: drawing)
        )

        let firstImage = try XCTUnwrap(
            LeadSheetSavedInkRenderer.renderedInkImage(
                drawingData,
                size: CGSize(width: 40, height: 40),
                scale: 1
            )
        )
        let secondImage = try XCTUnwrap(
            LeadSheetSavedInkRenderer.renderedInkImage(
                drawingData,
                size: CGSize(width: 40, height: 40),
                scale: 1
            )
        )
        let differentlySizedImage = try XCTUnwrap(
            LeadSheetSavedInkRenderer.renderedInkImage(
                drawingData,
                size: CGSize(width: 41, height: 40),
                scale: 1
            )
        )

        XCTAssertTrue(firstImage === secondImage)
        XCTAssertFalse(firstImage === differentlySizedImage)
    }

    func testSavedInkRendererForcesAdaptiveWhitePixelsToPersistentInkColor() throws {
        let adaptiveWhiteImage = strokeImage(
            color: .white,
            size: CGSize(width: 40, height: 40),
            scale: 1
        )

        let forcedImage = LeadSheetSavedInkRenderer.imageByForcingPersistentInkColor(
            adaptiveWhiteImage,
            scale: 1
        )

        let medianLuminance = try XCTUnwrap(
            medianVisiblePixelLuminance(in: forcedImage.cgImage)
        )
        let pixelCoverage = try XCTUnwrap(visiblePixelCoverage(in: forcedImage.cgImage))
        XCTAssertLessThan(medianLuminance, 0.25)
        XCTAssertGreaterThan(pixelCoverage, 0)
        XCTAssertLessThan(pixelCoverage, 0.5)
    }

    func testInkSerializationSessionRunsWorkOffMainAndDeliversOnMain() {
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [CGPoint(x: 2, y: 3), CGPoint(x: 24, y: 19)],
                creationDate: Date(timeIntervalSince1970: 77),
                color: .white
            )
        ])
        let session = LeadSheetInkSerializationSession(
            queue: DispatchQueue(label: "test.ink-serialization")
        )
        let completionExpectation = expectation(description: "serialization completion")

        session.start(
            request: LeadSheetInkSerializationRequest(
                drawing: drawing,
                normalizesPersistentInk: true,
                capturesSnapshot: true
            )
        ) { result in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(result.strokeCount, 1)
            XCTAssertTrue(result.serialization.normalizationNeeded)
            XCTAssertNotNil(result.serialization.drawingData)
            XCTAssertNotNil(result.inkSnapshot)
            completionExpectation.fulfill()
        }

        wait(for: [completionExpectation], timeout: 2)
    }

    func testInkSerializationSessionCancellationSuppressesStaleCompletion() {
        let queue = DispatchQueue(label: "test.ink-serialization-cancel")
        queue.suspend()
        let session = LeadSheetInkSerializationSession(queue: queue)
        let completionExpectation = expectation(description: "stale serialization completion")
        completionExpectation.isInverted = true

        session.start(
            request: LeadSheetInkSerializationRequest(
                drawing: PKDrawing(),
                normalizesPersistentInk: true,
                capturesSnapshot: false
            )
        ) { _ in
            completionExpectation.fulfill()
        }
        session.cancelPendingWork()
        queue.resume()

        wait(for: [completionExpectation], timeout: 0.15)
    }

    func testSavedInkPreparationSessionRunsWorkOffMainAndDeliversOnMain() {
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [CGPoint(x: 4, y: 8), CGPoint(x: 28, y: 22)],
                creationDate: Date(timeIntervalSince1970: 78),
                color: .white
            )
        ])
        let session = LeadSheetSavedInkPreparationSession(
            queue: DispatchQueue(label: "test.saved-ink-preparation")
        )
        let completionExpectation = expectation(description: "saved ink preparation completion")

        session.start(
            request: LeadSheetSavedInkPreparationRequest(
                drawingData: drawing.dataRepresentation(),
                sourceCoordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480),
                targetCoordinateSpace: PersistentInkCoordinateSpace(width: 640, height: 960)
            ),
            after: 0
        ) { result in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(result.strokeCount, 1)
            XCTAssertEqual(result.drawing.strokes.count, 1)
            completionExpectation.fulfill()
        }

        wait(for: [completionExpectation], timeout: 2)
    }

    func testSavedInkPreparationSessionCancellationSuppressesStaleCompletion() {
        let queue = DispatchQueue(label: "test.saved-ink-preparation-cancel")
        queue.suspend()
        let session = LeadSheetSavedInkPreparationSession(queue: queue)
        let completionExpectation = expectation(description: "stale saved ink preparation completion")
        completionExpectation.isInverted = true

        session.start(
            request: LeadSheetSavedInkPreparationRequest(
                drawingData: PKDrawing().dataRepresentation(),
                sourceCoordinateSpace: nil,
                targetCoordinateSpace: nil
            ),
            after: 0
        ) { _ in
            completionExpectation.fulfill()
        }
        session.cancelPendingWork()
        queue.resume()

        wait(for: [completionExpectation], timeout: 0.15)
    }

    func testSavedInkReloadPolicyIgnoresTargetOnlyChordAnchors() throws {
        let measureID = UUID()
        let savedChordID = UUID()
        let newlyRenderedChordID = UUID()
        let measureAnchor = try XCTUnwrap(
            PersistentInkMeasureAnchor(
                measureID: measureID,
                frame: CGRect(x: 20, y: 60, width: 280, height: 80)
            )
        )
        let savedChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: savedChordID,
                frame: CGRect(x: 32, y: 48, width: 44, height: 28)
            )
        )
        let newlyRenderedChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: newlyRenderedChordID,
                frame: CGRect(x: 180, y: 48, width: 44, height: 28)
            )
        )
        let source = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor]
        )
        let currentTarget = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor]
        )
        let targetAfterRenderingNewChord = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor, newlyRenderedChordAnchor]
        )

        XCTAssertTrue(
            LeadSheetSavedInkCanvasReloadPolicy.targetCoordinateSpacesAreEquivalent(
                sourceCoordinateSpace: source,
                currentTargetCoordinateSpace: currentTarget,
                proposedTargetCoordinateSpace: targetAfterRenderingNewChord
            )
        )
    }

    func testSavedInkReloadPolicyInvalidatesWhenExistingChordAnchorMoves() throws {
        let measureID = UUID()
        let savedChordID = UUID()
        let measureAnchor = try XCTUnwrap(
            PersistentInkMeasureAnchor(
                measureID: measureID,
                frame: CGRect(x: 20, y: 60, width: 280, height: 80)
            )
        )
        let currentChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: savedChordID,
                frame: CGRect(x: 32, y: 48, width: 44, height: 28)
            )
        )
        let movedChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: savedChordID,
                frame: CGRect(x: 96, y: 48, width: 44, height: 28)
            )
        )
        let source = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [currentChordAnchor]
        )
        let currentTarget = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [currentChordAnchor]
        )
        let movedTarget = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [movedChordAnchor]
        )

        XCTAssertFalse(
            LeadSheetSavedInkCanvasReloadPolicy.targetCoordinateSpacesAreEquivalent(
                sourceCoordinateSpace: source,
                currentTargetCoordinateSpace: currentTarget,
                proposedTargetCoordinateSpace: movedTarget
            )
        )
    }

    func testSavedInkCanvasStateKeepsResidentDrawingWhenOnlyNewTargetChordWasAdded() throws {
        let measureID = UUID()
        let savedChordID = UUID()
        let newlyRenderedChordID = UUID()
        let measureAnchor = try XCTUnwrap(
            PersistentInkMeasureAnchor(
                measureID: measureID,
                frame: CGRect(x: 20, y: 60, width: 280, height: 80)
            )
        )
        let savedChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: savedChordID,
                frame: CGRect(x: 32, y: 48, width: 44, height: 28)
            )
        )
        let newlyRenderedChordAnchor = try XCTUnwrap(
            PersistentInkChordAnchor(
                measureID: measureID,
                chordID: newlyRenderedChordID,
                frame: CGRect(x: 180, y: 48, width: 44, height: 28)
            )
        )
        let source = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor]
        )
        let currentTarget = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor]
        )
        let targetAfterRenderingNewChord = PersistentInkCoordinateSpace(
            width: 320,
            height: 480,
            measureAnchors: [measureAnchor],
            chordAnchors: [savedChordAnchor, newlyRenderedChordAnchor]
        )
        let drawingData = Data([0x01, 0x02, 0x03])
        let frame = CGRect(x: 10, y: 10, width: 320, height: 480)

        XCTAssertEqual(
            LeadSheetSavedInkCanvasState(
                drawingData: drawingData,
                sourceCoordinateSpace: source,
                targetCoordinateSpace: currentTarget,
                frame: frame
            ),
            LeadSheetSavedInkCanvasState(
                drawingData: drawingData,
                sourceCoordinateSpace: source,
                targetCoordinateSpace: targetAfterRenderingNewChord,
                frame: frame
            )
        )
    }

    func testSavedInkCanvasStateRejectsDifferentDrawingOrFrame() {
        let coordinateSpace = PersistentInkCoordinateSpace(width: 320, height: 480)
        let state = LeadSheetSavedInkCanvasState(
            drawingData: Data([0x01]),
            sourceCoordinateSpace: coordinateSpace,
            targetCoordinateSpace: coordinateSpace,
            frame: CGRect(x: 10, y: 10, width: 320, height: 480)
        )

        XCTAssertNotEqual(
            state,
            LeadSheetSavedInkCanvasState(
                drawingData: Data([0x02]),
                sourceCoordinateSpace: coordinateSpace,
                targetCoordinateSpace: coordinateSpace,
                frame: state.frame
            )
        )
        XCTAssertNotEqual(
            state,
            LeadSheetSavedInkCanvasState(
                drawingData: state.drawingData,
                sourceCoordinateSpace: coordinateSpace,
                targetCoordinateSpace: coordinateSpace,
                frame: state.frame.offsetBy(dx: 1, dy: 0)
            )
        )
    }

    func testInkSerializationCacheRequiresExactDrawingRevisionAndScope() {
        let pageSerialization = LeadSheetPersistentInkSerialization(
            drawingData: Data([0x01, 0x02, 0x03]),
            normalizationNeeded: false
        )
        var cache = LeadSheetInkSerializationCache()

        cache.record(
            pageSerialization,
            drawingRevision: 7,
            scopeIdentity: .page
        )

        XCTAssertEqual(
            cache.serialization(drawingRevision: 7, scopeIdentity: .page)?.drawingData,
            pageSerialization.drawingData
        )
        XCTAssertNil(cache.serialization(drawingRevision: 8, scopeIdentity: .page))
        XCTAssertNil(cache.serialization(drawingRevision: 7, scopeIdentity: .chords))

        cache.invalidate()
        XCTAssertNil(cache.serialization(drawingRevision: 7, scopeIdentity: .page))
    }

    func testPersistentInkNormalizationPreservesUnrecognizedNonemptyData() {
        let sourceData = Data("ink-C".utf8)

        XCTAssertEqual(
            LeadSheetPersistentInkColorPolicy.normalizedDrawingData(sourceData),
            sourceData
        )
    }

    func testAlreadyPersistentInkKeepsItsOriginalArchiveOnNormalization() throws {
        let points = [CGPoint(x: 12, y: 24), CGPoint(x: 45, y: 31), CGPoint(x: 72, y: 27)]
        let path = PKStrokePath(controlPoints: points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.07,
                size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 0.7,
                azimuth: 0.2, altitude: .pi / 3)
        }, creationDate: Date(timeIntervalSinceReferenceDate: 800_000_001))
        let stroke = PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: path, transform: CGAffineTransform(translationX: 3, y: 5), randomSeed: 0xE0D84)
        let drawing = PKDrawing(strokes: [stroke])
        let original = drawing.dataRepresentation()
        XCTAssertFalse(LeadSheetPersistentInkColorPolicy.needsNormalization(drawing))
        XCTAssertEqual(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(original), original)
        XCTAssertEqual(normalizedPersistentInkDrawingData(original), original)
        let reopened = try PKDrawing(data: XCTUnwrap(LeadSheetPersistentInkColorPolicy.normalizedDrawingData(original)))
        XCTAssertEqual(LeadSheetInkDrawingSnapshot(drawing: reopened), LeadSheetInkDrawingSnapshot(drawing: drawing))
        XCTAssertEqual(reopened.strokes.first?.randomSeed, 0xE0D84)
    }

    func testInkToolPolicyUsesEraserForFreeWriteEraseMode() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(
            for: .freeHand,
            inkToolMode: .erase
        )

        XCTAssertEqual(policy.inkToolMode, .erase)
        XCTAssertTrue(policy.canvasTool is PKEraserTool)
    }

    func testInkToolPolicyIgnoresEraseModeWhenCanvasIsNotInking() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(
            for: .browse,
            inkToolMode: .erase
        )

        XCTAssertEqual(policy.inkToolMode, .write)
        XCTAssertTrue(policy.canvasTool is PKInkingTool)
    }

    func testActiveInkErasePolicyRemovesIntersectedStrokeOnly() {
        let erasedStroke = stroke(
            points: [
                CGPoint(x: 12, y: 12),
                CGPoint(x: 42, y: 42)
            ],
            creationDate: Date(timeIntervalSince1970: 71)
        )
        let retainedStroke = stroke(
            points: [
                CGPoint(x: 180, y: 20),
                CGPoint(x: 220, y: 42)
            ],
            creationDate: Date(timeIntervalSince1970: 72)
        )
        let drawing = PKDrawing(strokes: [erasedStroke, retainedStroke])

        let indices = LeadSheetActiveInkErasePolicy.strokeIndicesToErase(
            in: drawing,
            from: CGPoint(x: 0, y: 30),
            to: CGPoint(x: 54, y: 30),
            radius: 16
        )

        XCTAssertEqual(indices, Set([0]))
    }

    func testActiveInkErasePolicyIgnoresDistantStroke() {
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: 90, y: 90),
                    CGPoint(x: 130, y: 132)
                ],
                creationDate: Date(timeIntervalSince1970: 73)
            )
        ])

        let indices = LeadSheetActiveInkErasePolicy.strokeIndicesToErase(
            in: drawing,
            from: CGPoint(x: 4, y: 4),
            to: CGPoint(x: 30, y: 4),
            radius: 12
        )

        XCTAssertTrue(indices.isEmpty)
    }

    func testActiveInkEraseSpatialIndexMatchesFullScanAndBoundsDenseCandidateWork() {
        let strokes = (0..<400).map { index in
            let column = index % 20
            let row = index / 20
            let origin = CGPoint(
                x: CGFloat(column * 120),
                y: CGFloat(row * 120)
            )
            return stroke(
                points: [
                    origin,
                    CGPoint(x: origin.x + 24, y: origin.y + 32)
                ],
                creationDate: Date(timeIntervalSince1970: TimeInterval(2_000 + index))
            )
        }
        let drawing = PKDrawing(strokes: strokes)
        let startPoint = CGPoint(x: -8, y: 18)
        let endPoint = CGPoint(x: 40, y: 18)

        let fullScan = LeadSheetActiveInkErasePolicy.strokeIndicesToErase(
            in: drawing,
            from: startPoint,
            to: endPoint
        )
        let indexed = LeadSheetActiveInkEraseSpatialIndex(drawing: drawing).query(
            from: startPoint,
            to: endPoint
        )

        XCTAssertEqual(indexed.strokeIndices, fullScan)
        XCTAssertEqual(indexed.totalStrokeCount, 400)
        XCTAssertLessThan(indexed.candidateCount, 10)
    }

    func testActiveInkEraseSpatialIndexRemainsCorrectAcrossIncrementalRemovals() {
        let strokes = (0..<400).map { index in
            let column = index % 20
            let row = index / 20
            let origin = CGPoint(
                x: CGFloat(column * 120),
                y: CGFloat(row * 120)
            )
            return stroke(
                points: [origin, CGPoint(x: origin.x + 24, y: origin.y + 32)],
                creationDate: Date(timeIntervalSince1970: TimeInterval(9_000 + index))
            )
        }
        var currentDrawing = PKDrawing(strokes: strokes)
        var index = LeadSheetActiveInkEraseSpatialIndex(drawing: currentDrawing)

        for row in 0..<8 {
            let startPoint = CGPoint(x: -8, y: CGFloat(row * 120 + 18))
            let endPoint = CGPoint(x: 40, y: CGFloat(row * 120 + 18))
            let fullScan = LeadSheetActiveInkErasePolicy.strokeIndicesToErase(
                in: currentDrawing,
                from: startPoint,
                to: endPoint
            )
            let indexed = index.query(from: startPoint, to: endPoint)

            XCTAssertEqual(indexed.strokeIndices, fullScan)
            XCTAssertEqual(indexed.totalStrokeCount, currentDrawing.strokes.count)
            XCTAssertLessThan(indexed.candidateCount, 10)

            index.removeStrokes(at: indexed.strokeIndices)
            currentDrawing = currentDrawing.removingStrokes(at: indexed.strokeIndices)
        }

        XCTAssertEqual(currentDrawing.strokes.count, 392)
        let removedRegion = index.query(
            from: CGPoint(x: -8, y: 18),
            to: CGPoint(x: 40, y: 18)
        )
        XCTAssertTrue(removedRegion.strokeIndices.isEmpty)
        XCTAssertEqual(removedRegion.totalStrokeCount, 392)
        XCTAssertEqual(removedRegion.candidateCount, 0)
    }

    func testActiveInkErasePreparationRunsOffMainAndDeliversReadyIndexOnMain() {
        let strokes = (0..<400).map { index in
            let column = index % 20
            let row = index / 20
            let origin = CGPoint(x: CGFloat(column * 120), y: CGFloat(row * 120))
            return stroke(
                points: [origin, CGPoint(x: origin.x + 24, y: origin.y + 32)],
                creationDate: Date(timeIntervalSince1970: TimeInterval(3_000 + index))
            )
        }
        let session = LeadSheetActiveInkErasePreparationSession(
            queue: DispatchQueue(label: "test.ink-erase-preparation")
        )
        let completionExpectation = expectation(description: "erase index preparation completion")

        session.start(drawing: PKDrawing(strokes: strokes)) { result in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertFalse(result.preparedOnMainThread)
            XCTAssertEqual(result.strokeCount, 400)
            let query = result.spatialIndex.query(
                from: CGPoint(x: -8, y: 18),
                to: CGPoint(x: 40, y: 18)
            )
            XCTAssertEqual(query.totalStrokeCount, 400)
            XCTAssertEqual(query.strokeIndices, Set([0]))
            completionExpectation.fulfill()
        }

        wait(for: [completionExpectation], timeout: 2)
    }

    func testActiveInkErasePreparationCancellationSuppressesStaleCompletion() {
        let queue = DispatchQueue(label: "test.ink-erase-preparation-cancel")
        queue.suspend()
        let session = LeadSheetActiveInkErasePreparationSession(queue: queue)
        let completionExpectation = expectation(description: "stale erase index preparation completion")
        completionExpectation.isInverted = true

        session.start(drawing: PKDrawing()) { _ in
            completionExpectation.fulfill()
        }
        session.cancelPendingWork()
        queue.resume()

        wait(for: [completionExpectation], timeout: 0.15)
    }

    func testManualInkEraseSamplingCoalescesTinyMovesButKeepsFinalPoint() {
        let origin = CGPoint(x: 20, y: 20)

        XCTAssertFalse(
            LeadSheetManualInkEraseSamplingPolicy.shouldProcessSegment(
                from: origin,
                to: CGPoint(x: 22, y: 21),
                forcesFinalSample: false
            )
        )
        XCTAssertTrue(
            LeadSheetManualInkEraseSamplingPolicy.shouldProcessSegment(
                from: origin,
                to: CGPoint(x: 24, y: 20),
                forcesFinalSample: false
            )
        )
        XCTAssertTrue(
            LeadSheetManualInkEraseSamplingPolicy.shouldProcessSegment(
                from: origin,
                to: origin,
                forcesFinalSample: true
            )
        )
    }

    func testManualInkEraseSamplingUsesLongerGapForDenseDrawingWithoutExceedingEraserRadius() {
        let sparseDistance = LeadSheetManualInkEraseSamplingPolicy.segmentDistance(strokeCount: 32)
        let denseDistance = LeadSheetManualInkEraseSamplingPolicy.segmentDistance(strokeCount: 400)
        let cappedDistance = LeadSheetManualInkEraseSamplingPolicy.segmentDistance(strokeCount: 4_000)

        XCTAssertEqual(sparseDistance, LeadSheetManualInkEraseSamplingPolicy.minimumSegmentDistance)
        XCTAssertGreaterThan(denseDistance, sparseDistance)
        XCTAssertEqual(cappedDistance, LeadSheetManualInkEraseSamplingPolicy.maximumSegmentDistance)
        XCTAssertLessThan(cappedDistance, LeadSheetActiveInkErasePolicy.eraseRadius)
        XCTAssertFalse(
            LeadSheetManualInkEraseSamplingPolicy.shouldProcessSegment(
                from: CGPoint(x: 0, y: 0),
                to: CGPoint(x: 8, y: 0),
                forcesFinalSample: false,
                strokeCount: 400
            )
        )
        XCTAssertTrue(
            LeadSheetManualInkEraseSamplingPolicy.shouldProcessSegment(
                from: CGPoint(x: 0, y: 0),
                to: CGPoint(x: 12, y: 0),
                forcesFinalSample: false,
                strokeCount: 400
            )
        )
    }

    func testManualInkEraseToolSelectionPreservesHostSuppliedStrokeCount() {
        let canvasView = LeadSheetScopedInkCanvasView()
        canvasView.manualEraseSamplingStrokeCount = 400

        canvasView.manualEraseEnabled = true
        XCTAssertEqual(canvasView.manualEraseSamplingStrokeCount, 400)

        canvasView.manualEraseEnabled = false
        XCTAssertEqual(canvasView.manualEraseSamplingStrokeCount, 400)
    }

    func testChordEntryKeepsSimulatorPointerInputForAutomation() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .chordEntry)

        #if targetEnvironment(simulator)
        XCTAssertEqual(policy.drawingPolicy, .anyInput)
        #else
        XCTAssertEqual(policy.drawingPolicy, .pencilOnly)
        #endif
    }

    func testDeviceLiveInkInputUsesPencilOnlyAcrossInkModes() {
        let liveInkModes: [EditorCanvasMode] = [
            .freeHand,
            .headerEntry,
            .chordEntry,
            .noteEdit
        ]

        for mode in liveInkModes {
            XCTAssertEqual(
                LeadSheetLiveInkInputPolicy.drawingPolicy(for: mode, environment: .device),
                .pencilOnly,
                "\(mode) should reject direct hand input on device"
            )
        }

        XCTAssertEqual(
            LeadSheetLiveInkInputPolicy.drawingPolicy(for: .browse, environment: .device),
            .anyInput
        )
        XCTAssertEqual(
            LeadSheetLiveInkInputPolicy.drawingPolicy(for: .textEdit, environment: .device),
            .anyInput
        )
    }

    func testSimulatorLiveInkInputKeepsDirectAutomationAvailable() {
        XCTAssertEqual(
            LeadSheetLiveInkInputPolicy.drawingPolicy(for: .chordEntry, environment: .simulator),
            .anyInput
        )
        XCTAssertTrue(
            LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
                touchType: .direct,
                interactionMode: .chordEntry,
                environment: .simulator
            )
        )
    }

    func testPencilOnlyActionButtonsKeepSimulatorDirectTouchAutomationAvailable() {
        XCTAssertTrue(
            PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
                touchType: .direct,
                environment: .simulator
            )
        )
        XCTAssertTrue(
            PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
                touchType: .pencil,
                environment: .simulator
            )
        )
        XCTAssertFalse(
            PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
                touchType: .direct,
                environment: .device
            )
        )
        XCTAssertTrue(
            PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
                touchType: .pencil,
                environment: .device
            )
        )
    }

    func testModalReviewButtonsCanOptIntoDirectTouchWithoutChangingCanvasDefaults() {
        for touchType: UITouch.TouchType in [.direct, .pencil, .indirectPointer] {
            XCTAssertTrue(PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
                touchType: touchType, acceptsDirectTouches: true, environment: .device
            ))
        }
        XCTAssertFalse(PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
            touchType: .direct, environment: .device
        ))
        XCTAssertFalse(PencilOnlyActionButtonInputPolicy.allowsButtonTouch(
            touchType: .indirect, acceptsDirectTouches: true, environment: .device
        ))
    }

    func testDeviceCanvasGesturesIgnoreDirectTouchInLiveInkModes() {
        XCTAssertFalse(
            LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
                touchType: .direct,
                interactionMode: .chordEntry,
                environment: .device
            )
        )
        XCTAssertFalse(
            LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
                touchType: .direct,
                interactionMode: .freeHand,
                environment: .device
            )
        )
        XCTAssertTrue(
            LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
                touchType: .pencil,
                interactionMode: .chordEntry,
                environment: .device
            )
        )
        XCTAssertTrue(
            LeadSheetLiveInkInputPolicy.allowsCanvasGestureTouch(
                touchType: .direct,
                interactionMode: .browse,
                environment: .device
            )
        )
    }

    func testDeviceParentScrollBlocksDirectTouchInLiveInkModes() {
        XCTAssertTrue(
            LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
                touchType: .direct,
                interactionMode: .chordEntry,
                environment: .device
            )
        )
        XCTAssertTrue(
            LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
                touchType: .direct,
                interactionMode: .freeHand,
                environment: .device
            )
        )
        XCTAssertFalse(
            LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
                touchType: .pencil,
                interactionMode: .chordEntry,
                environment: .device
            )
        )
        XCTAssertFalse(
            LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
                touchType: .direct,
                interactionMode: .browse,
                environment: .device
            )
        )
        XCTAssertFalse(
            LeadSheetParentScrollTouchPolicy.blocksParentScrollStart(
                touchType: .direct,
                interactionMode: .chordEntry,
                environment: .simulator
            )
        )
    }

    func testChordEntryKeepsInkCanvasAndEnablesRenderedChordObjects() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .chordEntry)

        XCTAssertTrue(policy.pageInkCanvasInteractionEnabled)
        XCTAssertTrue(policy.renderedEditTapEnabled)
        XCTAssertTrue(policy.renderedObjectMovePanEnabled)
        XCTAssertFalse(policy.renderedEditOverlayHidden)
        XCTAssertTrue(EditorCanvasMode.chordEntry.allowsChordObjectEditing)
        XCTAssertTrue(EditorCanvasMode.chordEntry.requiresChordSelectionBeforeObjectActions)
        XCTAssertTrue(EditorCanvasMode.chordEntry.drawsAllChordObjectEditBoxes)
        XCTAssertFalse(EditorCanvasMode.chordEntry.drawsAllChordObjectEditControls)
    }

    func testTextEditModeKeepsCueTextEditableAndAllowsMeasureTargeting() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .textEdit)

        XCTAssertTrue(policy.selectionTapEnabled)
        XCTAssertTrue(policy.renderedEditTapEnabled)
        XCTAssertTrue(policy.renderedObjectMovePanEnabled)
        XCTAssertFalse(policy.renderedEditOverlayHidden)
        XCTAssertTrue(EditorCanvasMode.textEdit.allowsMeasureSelection)
        XCTAssertTrue(EditorCanvasMode.textEdit.allowsCueTextEditing)
        XCTAssertFalse(EditorCanvasMode.textEdit.allowsChordObjectEditing)
        XCTAssertEqual(EditorCanvasMode.textEdit.activeToolTitle, "Text")
    }

    func testRenderedObjectMovesRequirePencilOnDeviceAndAMovableTarget() {
        XCTAssertFalse(
            LeadSheetObjectMoveTouchPolicy.allowsMovePan(
                touchType: .pencil,
                startsOnMoveTarget: false,
                environment: .device
            )
        )
        XCTAssertTrue(
            LeadSheetObjectMoveTouchPolicy.allowsMovePan(
                touchType: .pencil,
                startsOnMoveTarget: true,
                environment: .device
            )
        )
        XCTAssertFalse(
            LeadSheetObjectMoveTouchPolicy.allowsMovePan(
                touchType: .direct,
                startsOnMoveTarget: false,
                environment: .simulator
            )
        )
        XCTAssertFalse(
            LeadSheetObjectMoveTouchPolicy.allowsMovePan(
                touchType: .direct,
                startsOnMoveTarget: true,
                environment: .device
            )
        )
        XCTAssertTrue(
            LeadSheetObjectMoveTouchPolicy.allowsMovePan(
                touchType: .direct,
                startsOnMoveTarget: true,
                environment: .simulator
            )
        )
    }

    func testChordMoveDragUsesFrozenLayoutTargetWhilePreviewMoves() throws {
        var chart = Chart.blank(title: "Drag Reflow", measureCount: 4, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: measureID,
                atFraction: 0.03
            )
        )
        let movedChordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("D"),
                rawInput: "D",
                to: measureID,
                atFraction: 0.30
            )
        )
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("A7"),
                rawInput: "A7",
                to: measureID,
                atFraction: 0.62
            )
        )
        _ = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("D-11"),
                rawInput: "D-11",
                to: measureID,
                atFraction: 0.86
            )
        )

        let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let sourceMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.first)
        let sourceChordLayout = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == movedChordID })
        let startLocation = CGPoint(x: sourceChordLayout.frame.midX, y: sourceChordLayout.frame.midY)
        let drag = ActiveChordMoveDrag(
            chordID: movedChordID,
            sourcePageLayout: sourceLayout,
            initialFrame: sourceChordLayout.frame,
            currentFrame: sourceChordLayout.frame,
            startLocation: startLocation
        )
        let movedLocation = CGPoint(
            x: startLocation.x + sourceMeasure.chordBandFrame.width * 0.18,
            y: startLocation.y
        )

        let previewFrame = LeadSheetChordMoveDragPolicy.previewFrame(
            for: drag,
            at: movedLocation,
            boundedBy: sourceLayout.paperFrame
        )
        var resolvedDrag = drag
        resolvedDrag.currentFrame = previewFrame
        let target = try XCTUnwrap(
            LeadSheetChordMoveDragPolicy.target(
                at: movedLocation,
                for: resolvedDrag
            )
        )
        let expectedFrozenFraction = (previewFrame.minX - sourceMeasure.chordBandFrame.minX)
            / max(1, sourceMeasure.chordBandFrame.width)

        XCTAssertEqual(previewFrame.minX, sourceChordLayout.frame.minX + sourceMeasure.chordBandFrame.width * 0.18, accuracy: 0.001)
        XCTAssertEqual(previewFrame.minY, sourceChordLayout.frame.minY, accuracy: 0.001)
        XCTAssertEqual(target.measureID, measureID)
        XCTAssertEqual(target.fraction, Double(min(max(expectedFrozenFraction, 0), 0.9999)), accuracy: 0.0001)
    }

    func testChordMoveDragUsesTouchLocationForNeighborMeasureWhenGrabbedOffCenter() throws {
        var chart = Chart.blank(title: "Off Center Cross Measure Drag", measureCount: 2, layoutStyle: .simpleChordSheet)
        let sourceMeasureID = try XCTUnwrap(chart.measures.first?.id)
        let targetMeasureID = try XCTUnwrap(chart.measures.dropFirst().first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7(b9)"),
                rawInput: "Db7(b9)",
                to: sourceMeasureID,
                atFraction: 0.18
            )
        )
        let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let sourceMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.first)
        let targetMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.dropFirst().first)
        let sourceChordLayout = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == chordID })
        let startLocation = CGPoint(
            x: sourceChordLayout.frame.maxX - 2,
            y: sourceChordLayout.frame.midY
        )
        let drag = ActiveChordMoveDrag(
            chordID: chordID,
            sourcePageLayout: sourceLayout,
            initialFrame: sourceChordLayout.frame,
            currentFrame: sourceChordLayout.frame,
            startLocation: startLocation
        )
        let movedLocation = CGPoint(
            x: targetMeasure.chordBandFrame.minX + 10,
            y: startLocation.y
        )

        let previewFrame = LeadSheetChordMoveDragPolicy.previewFrame(
            for: drag,
            at: movedLocation,
            boundedBy: sourceLayout.paperFrame
        )
        var resolvedDrag = drag
        resolvedDrag.currentFrame = previewFrame

        XCTAssertLessThan(previewFrame.midX, targetMeasure.chordBandFrame.minX)

        let target = try XCTUnwrap(
            LeadSheetChordMoveDragPolicy.target(
                at: movedLocation,
                for: resolvedDrag
            )
        )

        XCTAssertEqual(target.measureID, targetMeasureID)
        XCTAssertEqual(target.fraction, 0, accuracy: 0.0001)
    }

    func testChordMoveTargetPrefersVisibleChordBandSegmentOverOverlappingMeasureFrame() throws {
        let leftMeasureID = UUID()
        let rightMeasureID = UUID()
        let leftMeasure = LeadSheetMeasureLayout(
            id: leftMeasureID,
            sourceMeasureID: leftMeasureID,
            chordInkTargetMeasureID: leftMeasureID,
            index: 1,
            frame: CGRect(x: 100, y: 180, width: 300, height: 78),
            staffFrame: CGRect(x: 100, y: 188, width: 120, height: 58),
            chordBandFrame: CGRect(x: 104, y: 194, width: 112, height: 46),
            writableFrame: CGRect(x: 102, y: 182, width: 296, height: 74),
            chordLayouts: [],
            noteLayouts: [],
            repeatMarkerLayouts: [],
            cueTextLayouts: [],
            leadingBarline: .double,
            barlineAfter: .single,
            meterChange: nil,
            meterChangeFrame: nil,
            trailingBarlineFrame: CGRect(x: 220, y: 188, width: 1.6, height: 58),
            isOpen: false
        )
        let rightMeasure = LeadSheetMeasureLayout(
            id: rightMeasureID,
            sourceMeasureID: rightMeasureID,
            chordInkTargetMeasureID: rightMeasureID,
            index: 2,
            frame: CGRect(x: 220, y: 180, width: 126, height: 78),
            staffFrame: CGRect(x: 220, y: 188, width: 126, height: 58),
            chordBandFrame: CGRect(x: 224, y: 194, width: 118, height: 46),
            writableFrame: CGRect(x: 222, y: 182, width: 122, height: 74),
            chordLayouts: [],
            noteLayouts: [],
            repeatMarkerLayouts: [],
            cueTextLayouts: [],
            leadingBarline: nil,
            barlineAfter: .single,
            meterChange: nil,
            meterChangeFrame: nil,
            trailingBarlineFrame: CGRect(x: 346, y: 188, width: 1.6, height: 58),
            isOpen: false
        )
        let layout = LeadSheetPageLayout(
            pageBounds: CGRect(x: 0, y: 0, width: 500, height: 500),
            paperFrame: CGRect(x: 80, y: 80, width: 340, height: 340),
            header: LeadSheetHeaderLayout(
                frame: CGRect(x: 100, y: 90, width: 280, height: 40),
                handwrittenFrame: CGRect(x: 100, y: 90, width: 280, height: 40),
                titleFrame: CGRect(x: 100, y: 90, width: 280, height: 40),
                composerFrame: nil,
                styleNoteFrame: nil,
                keyFrame: nil,
                meterFrame: nil
            ),
            systems: [
                LeadSheetSystemLayout(
                    id: UUID(),
                    index: 0,
                    frame: CGRect(x: 100, y: 170, width: 260, height: 96),
                    staffLineYPositions: [],
                    clefFrame: nil,
                    keySignatureLayouts: [],
                    keyTextFrame: nil,
                    keyText: nil,
                    timeSignatureFrame: nil,
                    sectionTextFrame: nil,
                    sectionText: nil,
                    roadmapTextFrame: nil,
                    roadmapText: nil,
                    roadmapMarkerLayouts: [],
                    endingLayouts: [],
                    measures: [leftMeasure, rightMeasure]
                )
            ]
        )

        let target = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMoveTarget(
                measureAnchor: CGPoint(x: 236, y: 218),
                fractionAnchorX: 228,
                in: layout
            )
        )

        XCTAssertTrue(leftMeasure.frame.contains(CGPoint(x: 236, y: 218)))
        XCTAssertTrue(rightMeasure.chordBandFrame.contains(CGPoint(x: 236, y: 218)))
        XCTAssertEqual(target.measureID, rightMeasureID)
        XCTAssertEqual(target.fraction, (228 - 224) / 118.0, accuracy: 0.0001)
    }

    func testChordMoveTargetUsesMeasureLocalFractionInMultiMeasureLaneGap() throws {
        let leftMeasureID = UUID()
        let rightMeasureID = UUID()
        let leftMeasure = LeadSheetMeasureLayout(
            id: leftMeasureID,
            sourceMeasureID: leftMeasureID,
            chordInkTargetMeasureID: leftMeasureID,
            index: 1,
            frame: CGRect(x: 100, y: 180, width: 140, height: 78),
            staffFrame: CGRect(x: 100, y: 188, width: 140, height: 58),
            chordBandFrame: CGRect(x: 104, y: 194, width: 90, height: 46),
            writableFrame: CGRect(x: 102, y: 182, width: 136, height: 74),
            chordLayouts: [],
            noteLayouts: [],
            repeatMarkerLayouts: [],
            cueTextLayouts: [],
            leadingBarline: .double,
            barlineAfter: .single,
            meterChange: nil,
            meterChangeFrame: nil,
            trailingBarlineFrame: CGRect(x: 240, y: 188, width: 1.6, height: 58),
            isOpen: false
        )
        let rightMeasure = LeadSheetMeasureLayout(
            id: rightMeasureID,
            sourceMeasureID: rightMeasureID,
            chordInkTargetMeasureID: rightMeasureID,
            index: 2,
            frame: CGRect(x: 240, y: 180, width: 120, height: 78),
            staffFrame: CGRect(x: 240, y: 188, width: 120, height: 58),
            chordBandFrame: CGRect(x: 264, y: 194, width: 80, height: 46),
            writableFrame: CGRect(x: 242, y: 182, width: 116, height: 74),
            chordLayouts: [],
            noteLayouts: [],
            repeatMarkerLayouts: [],
            cueTextLayouts: [],
            leadingBarline: nil,
            barlineAfter: .single,
            meterChange: nil,
            meterChangeFrame: nil,
            trailingBarlineFrame: CGRect(x: 360, y: 188, width: 1.6, height: 58),
            isOpen: false
        )
        let layout = LeadSheetPageLayout(
            pageBounds: CGRect(x: 0, y: 0, width: 500, height: 500),
            paperFrame: CGRect(x: 80, y: 80, width: 340, height: 340),
            header: LeadSheetHeaderLayout(
                frame: CGRect(x: 100, y: 90, width: 280, height: 40),
                handwrittenFrame: CGRect(x: 100, y: 90, width: 280, height: 40),
                titleFrame: CGRect(x: 100, y: 90, width: 280, height: 40),
                composerFrame: nil,
                styleNoteFrame: nil,
                keyFrame: nil,
                meterFrame: nil
            ),
            systems: [
                LeadSheetSystemLayout(
                    id: UUID(),
                    index: 0,
                    frame: CGRect(x: 100, y: 170, width: 260, height: 96),
                    staffLineYPositions: [],
                    clefFrame: nil,
                    keySignatureLayouts: [],
                    keyTextFrame: nil,
                    keyText: nil,
                    timeSignatureFrame: nil,
                    sectionTextFrame: nil,
                    sectionText: nil,
                    roadmapTextFrame: nil,
                    roadmapText: nil,
                    roadmapMarkerLayouts: [],
                    endingLayouts: [],
                    measures: [leftMeasure, rightMeasure]
                )
            ]
        )

        let target = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMoveTarget(
                measureAnchor: CGPoint(x: 252, y: 218),
                fractionAnchorX: 270,
                in: layout
            )
        )

        XCTAssertFalse(rightMeasure.chordBandFrame.contains(CGPoint(x: 252, y: 218)))
        XCTAssertEqual(target.measureID, rightMeasureID)
        XCTAssertEqual(target.fraction, (270 - 264) / 80.0, accuracy: 0.0001)
    }

    func testChordMoveDragTargetsFullWidthOpenChordLane() throws {
        var chart = Chart.draft(title: "Open Lane Drag", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Open Lane Drag",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("C"),
                rawInput: "C",
                to: measureID,
                atFraction: 0.05
            )
        )
        let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: sourceLayout).first)
        let sourceMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.first)
        let sourceChordLayout = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == chordID })
        let startLocation = CGPoint(x: sourceChordLayout.frame.midX, y: sourceChordLayout.frame.midY)
        let drag = ActiveChordMoveDrag(
            chordID: chordID,
            sourcePageLayout: sourceLayout,
            initialFrame: sourceChordLayout.frame,
            currentFrame: sourceChordLayout.frame,
            startLocation: startLocation
        )
        let openLaneLocation = CGPoint(
            x: laneFrame.maxX - 28,
            y: laneFrame.midY
        )

        let target = try XCTUnwrap(
            LeadSheetChordMoveDragPolicy.target(
                at: openLaneLocation,
                for: drag
            )
        )

        XCTAssertEqual(target.measureID, measureID)
        XCTAssertGreaterThan(target.fraction, 0.85)
    }

    func testChordMoveTargetUsesCommittedSimpleTerminalSpan() throws {
        let fixture = try committedTerminalSpanFixture()
        let measureID = try XCTUnwrap(fixture.measure.sourceMeasureID)

        let target = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMoveTarget(
                measureAnchor: fixture.location,
                fractionAnchorX: fixture.location.x,
                in: fixture.layout
            )
        )
        XCTAssertEqual(target.measureID, measureID)
        XCTAssertGreaterThan(target.fraction, 0.8)
    }

    func testChordMoveTargetSnapsToBeatAnchorWhenChartProvided() throws {
        let chart = Chart.blank(title: "Chord Position Guides", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let seedPreview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: CGPoint(x: measure.chordBandFrame.midX, y: measure.chordBandFrame.midY),
                fractionAnchorX: measure.chordBandFrame.midX,
                in: layout,
                chart: chart
            )
        )
        let secondBeatGuideX = try XCTUnwrap(seedPreview.guideXs.dropFirst().first)
        let nearSecondBeatX = secondBeatGuideX + 6
        let location = CGPoint(x: nearSecondBeatX, y: measure.chordBandFrame.midY)

        let target = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMoveTarget(
                measureAnchor: location,
                fractionAnchorX: nearSecondBeatX,
                in: layout,
                chart: chart
            )
        )

        XCTAssertEqual(target.measureID, measureID)
        XCTAssertEqual(
            target.fraction,
            Double((secondBeatGuideX - measure.chordBandFrame.minX) / measure.chordBandFrame.width),
            accuracy: 0.0001
        )
    }

    func testChordMoveTargetKeepsRawFractionOutsideBeatAnchorTolerance() throws {
        let chart = Chart.blank(title: "Chord Raw Position", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let seedPreview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: CGPoint(x: measure.chordBandFrame.midX, y: measure.chordBandFrame.midY),
                fractionAnchorX: measure.chordBandFrame.midX,
                in: layout,
                chart: chart
            )
        )
        let secondBeatGuideX = try XCTUnwrap(seedPreview.guideXs.dropFirst().first)
        let thirdBeatGuideX = try XCTUnwrap(seedPreview.guideXs.dropFirst(2).first)
        XCTAssertGreaterThan(
            thirdBeatGuideX - secondBeatGuideX,
            LeadSheetChordMovePositionGuidePolicy.snapTolerance * 2
        )
        let targetX = (secondBeatGuideX + thirdBeatGuideX) / 2
        let rawFraction = (targetX - measure.chordBandFrame.minX) / measure.chordBandFrame.width
        let location = CGPoint(x: targetX, y: measure.chordBandFrame.midY)

        let target = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMoveTarget(
                measureAnchor: location,
                fractionAnchorX: targetX,
                in: layout,
                chart: chart
            )
        )

        XCTAssertEqual(target.measureID, measureID)
        XCTAssertEqual(target.fraction, Double(rawFraction), accuracy: 0.0001)
    }

    func testChordMovePositionPreviewReportsActiveBeatGuide() throws {
        let chart = Chart.blank(title: "Chord Guide Preview", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let seedPreview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: CGPoint(x: measure.chordBandFrame.midX, y: measure.chordBandFrame.midY),
                fractionAnchorX: measure.chordBandFrame.midX,
                in: layout,
                chart: chart
            )
        )
        let thirdBeatGuideX = try XCTUnwrap(seedPreview.guideXs.dropFirst(2).first)
        let targetX = thirdBeatGuideX - 5
        let location = CGPoint(x: targetX, y: measure.chordBandFrame.midY)

        let preview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: location,
                fractionAnchorX: targetX,
                in: layout,
                chart: chart
            )
        )

        XCTAssertEqual(preview.guideXs.count, 4)
        XCTAssertEqual(preview.targetX, thirdBeatGuideX, accuracy: 0.0001)
        XCTAssertNotNil(preview.activeGuideX)
    }

    func testChordMovePositionGuideStartsPastLeadingRepeatMarker() throws {
        let chart = Chart.blank(title: "Chord Guide Repeat", measureCount: 1, layoutStyle: .simpleChordSheet)
        var layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        var system = try XCTUnwrap(layout.systems.first)
        var measure = try XCTUnwrap(system.measures.first)
        let repeatMarker = LeadSheetRepeatMarkerLayout(
            roadmapObjectID: UUID(),
            edge: .leading,
            frame: CGRect(
                x: measure.chordBandFrame.minX + 4,
                y: measure.chordBandFrame.minY,
                width: 24,
                height: measure.chordBandFrame.height
            )
        )
        measure.repeatMarkerLayouts = [repeatMarker]
        system.measures[0] = measure
        layout.systems[0] = system

        let preview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: CGPoint(x: repeatMarker.frame.maxX + 4, y: measure.chordBandFrame.midY),
                fractionAnchorX: repeatMarker.frame.maxX + 4,
                in: layout,
                chart: chart
            )
        )

        XCTAssertGreaterThanOrEqual(
            preview.guideFrame.minX,
            repeatMarker.frame.maxX + LeadSheetChordMovePositionGuidePolicy.artifactGap - 0.001
        )
        XCTAssertEqual(try XCTUnwrap(preview.guideXs.first), preview.guideFrame.minX)
    }

    func testChordMovePositionGuideStartsPastInlineMeterChange() throws {
        let chart = Chart.blank(title: "Chord Guide Meter", measureCount: 1, layoutStyle: .simpleChordSheet)
        var layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        var system = try XCTUnwrap(layout.systems.first)
        var measure = try XCTUnwrap(system.measures.first)
        let meterFrame = CGRect(
            x: measure.chordBandFrame.minX + 6,
            y: measure.chordBandFrame.minY,
            width: 28,
            height: measure.chordBandFrame.height
        )
        measure.meterChangeFrame = meterFrame
        system.measures[0] = measure
        layout.systems[0] = system

        let preview = try XCTUnwrap(
            LeadSheetCanvasInteractionTargeting.chordMovePositionPreview(
                measureAnchor: CGPoint(x: meterFrame.maxX + 4, y: measure.chordBandFrame.midY),
                fractionAnchorX: meterFrame.maxX + 4,
                in: layout,
                chart: chart
            )
        )

        XCTAssertGreaterThanOrEqual(
            preview.guideFrame.minX,
            meterFrame.maxX + LeadSheetChordMovePositionGuidePolicy.artifactGap - 0.001
        )
    }

    func testChordFineDragNearBeatGuideCommitsExactFractionAndPreservesMusicInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for meter in [Meter(numerator: 3, denominator: 4), Meter(numerator: 4, denominator: 4), Meter(numerator: 6, denominator: 8)] {
                for delta in [CGFloat(-1.25), -0.2, 0.2, 1.25] {
                    var chart = Chart.blank(title: "Fine Chord Drag", measureCount: 2, layoutStyle: style)
                    chart.defaultMeter = meter
                    let measureID = chart.measures[0].id
                    let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                        try ChordSymbolParser.parse("C7"), rawInput: "C7", to: measureID, atFraction: 0.3
                    ))
                    let size = CGSize(width: 900, height: 1200)
                    let seedLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
                    let seedMeasure = try XCTUnwrap(seedLayout.systems.first?.measures.first)
                    let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(for: seedMeasure, referenceFrame: seedMeasure.chordBandFrame)
                    let guideX = LeadSheetChordPlacementGuidePolicy.guideXs(for: meter, in: guideFrame)[1]
                    let seedFraction = Double((guideX - seedMeasure.chordBandFrame.minX) / seedMeasure.chordBandFrame.width)
                    XCTAssertTrue(chart.moveChordEventInCommittedChordLane(chordID, to: measureID, atFraction: seedFraction,
                                                                         visualFraction: seedFraction, preserveMusicalPlacement: true))
                    let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: size)
                    let sourceMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.first)
                    let chordLayout = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == chordID })
                    XCTAssertEqual(chordLayout.frame.minX, guideX, accuracy: 0.001)
                    let before = chart
                    let start = CGPoint(x: chordLayout.frame.minX + 5, y: chordLayout.frame.midY)
                    var drag = ActiveChordMoveDrag(chordID: chordID, sourcePageLayout: sourceLayout,
                                                  initialFrame: chordLayout.frame, currentFrame: chordLayout.frame, startLocation: start)
                    let location = CGPoint(x: start.x + delta, y: start.y)
                    let preview = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(at: location, for: drag, chart: chart))
                    XCTAssertNil(preview.activeGuideX)
                    XCTAssertEqual(preview.targetX, chordLayout.frame.minX + delta, accuracy: 0.0001)
                    drag.currentPositionPreview = preview
                    // A stale/snap-feedback display frame must not re-snap commit.
                    drag.currentFrame.origin.x = guideX
                    let target = try XCTUnwrap(LeadSheetChordMoveDragPolicy.target(at: location, for: drag, chart: chart))
                    XCTAssertEqual(target.measureID, preview.measureID)
                    XCTAssertEqual(target.fraction, preview.targetFraction, accuracy: 0.000001)
                    XCTAssertTrue(chart.moveChordEventInCommittedChordLane(chordID, to: target.measureID,
                                                                         atFraction: target.fraction, visualFraction: target.fraction,
                                                                         preserveMusicalPlacement: true))
                    let restored = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
                    let afterLayout = LeadSheetPageLayoutEngine.pageLayout(for: restored, pageSize: size)
                    let afterMeasure = try XCTUnwrap(afterLayout.systems.first?.measures.first)
                    let afterChordLayout = try XCTUnwrap(afterMeasure.chordLayouts.first { $0.id == chordID })
                    XCTAssertEqual(afterChordLayout.frame.minX, preview.targetX, accuracy: 0.001)
                    var expectedChord = before.measures[0].chordEvents[0]
                    expectedChord.manualVisualLaneFraction = preview.targetFraction
                    XCTAssertEqual(restored.measures[0].chordEvents[0], expectedChord)
                    XCTAssertEqual(restored.measures[0].rhythmMap, before.measures[0].rhythmMap)
                    XCTAssertEqual(restored.measures[1], before.measures[1])
                    XCTAssertEqual(afterMeasure.frame, sourceMeasure.frame)
                }
            }
        }
    }

    func testChordWeakSnapUsesScreenToleranceAndDoesNotLatchPriorFeedback() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: "Weak Chord Snap", measureCount: 1, layoutStyle: style)
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
            let measure = try XCTUnwrap(layout.systems.first?.measures.first)
            let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(for: measure, referenceFrame: measure.chordBandFrame)
            let guideX = LeadSheetChordPlacementGuidePolicy.guideXs(for: chart.defaultMeter, in: guideFrame)[1]
            let frame = CGRect(x: guideX + 20, y: measure.chordBandFrame.minY, width: 18, height: 20)
            let start = CGPoint(x: frame.midX, y: frame.midY)
            var drag = ActiveChordMoveDrag(chordID: UUID(), sourcePageLayout: layout, initialFrame: frame,
                                          currentFrame: frame, startLocation: start, screenPointsPerDisplayedPoint: 2)
            let nearLocation = CGPoint(x: start.x - 19.25, y: start.y)
            let snapped = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(at: nearLocation, for: drag, chart: chart))
            XCTAssertEqual(snapped.activeGuideX, guideX)
            XCTAssertEqual(snapped.targetX, guideX, accuracy: 0.0001)
            drag.currentFrame.origin.x = guideX
            drag.currentPositionPreview = snapped
            let awayLocation = CGPoint(x: start.x - 18.75, y: start.y)
            let unsnapped = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(at: awayLocation, for: drag, chart: chart))
            XCTAssertNil(unsnapped.activeGuideX)
            XCTAssertEqual(unsnapped.targetX, guideX + 1.25, accuracy: 0.0001)
            let crossed = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(
                at: CGPoint(x: start.x - 20.75, y: start.y), for: drag, chart: chart
            ))
            XCTAssertEqual(crossed.activeGuideX, guideX)
            let pastTolerance = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(
                at: CGPoint(x: start.x - 21.25, y: start.y), for: drag, chart: chart
            ))
            XCTAssertNil(pastTolerance.activeGuideX)
            XCTAssertEqual(pastTolerance.targetX, guideX - 1.25, accuracy: 0.0001)
        }
    }

    func testChordFineDragStartingNearGuideStaysUnsnappedAcrossIt() {
        let reference = CGRect(x: 100, y: 200, width: 400, height: 40)
        let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(referenceFrame: reference, leadingRepeatMarkerMaxX: nil, meterChangeFrame: nil)
        for meter in [Meter(numerator: 3, denominator: 4), Meter(numerator: 4, denominator: 4), Meter(numerator: 6, denominator: 8)] {
            let guideX = LeadSheetChordPlacementGuidePolicy.guideXs(for: meter, in: guideFrame)[1]
            for delta in [CGFloat(-4), -3, -1.25, -0.2, 0.2, 1.25] {
                let x = guideX + 3 + delta
                let resolved = LeadSheetChordPlacementGuidePolicy.resolvedDragFraction(
                    rawFraction: Double((x - reference.minX) / reference.width), initialX: guideX + 3,
                    screenPointsPerDisplayedPoint: 1, referenceFrame: reference, guideFrame: guideFrame, meter: meter
                )
                XCTAssertNil(resolved.activeGuideX)
                XCTAssertEqual(reference.minX + reference.width * CGFloat(resolved.fraction), x, accuracy: 0.0001)
            }
        }
    }

    func testChordDragCommitUsesCachedPreviewWithoutStatelessResnapOrRetarget() throws {
        let chart = Chart.blank(title: "Frozen Chord Commit", measureCount: 2, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let reference = measure.chordBandFrame
        let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(for: measure, referenceFrame: reference)
        let guideX = LeadSheetChordPlacementGuidePolicy.guideXs(for: chart.defaultMeter, in: guideFrame)[1]
        let frame = CGRect(x: guideX, y: reference.minY, width: 18, height: 20)
        let start = CGPoint(x: frame.midX, y: frame.midY)
        var drag = ActiveChordMoveDrag(chordID: UUID(), sourcePageLayout: layout, initialFrame: frame, currentFrame: frame, startLocation: start)
        let preview = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(
            at: CGPoint(x: start.x + 0.2, y: start.y), for: drag, chart: chart
        ))
        drag.currentPositionPreview = preview
        drag.currentFrame.origin.x = layout.paperFrame.maxX - 20
        let target = try XCTUnwrap(LeadSheetChordMoveDragPolicy.target(
            at: CGPoint(x: layout.paperFrame.maxX - 30, y: start.y), for: drag, chart: chart
        ))
        XCTAssertEqual(target.measureID, preview.measureID)
        XCTAssertEqual(target.fraction, preview.targetFraction, accuracy: 0.000001)
        XCTAssertNotEqual(target.fraction, Double((guideX - reference.minX) / reference.width))
    }

    func testChordFineDragCommitThresholdIgnoresNoMotionAndSupportsZoomAndVerticalMoves() throws {
        let chart = Chart.blank(title: "Chord Drag Threshold", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
        let frame = CGRect(x: 200, y: 300, width: 18, height: 20)
        let start = CGPoint(x: frame.midX, y: frame.midY)
        var drag = ActiveChordMoveDrag(chordID: UUID(), sourcePageLayout: layout, initialFrame: frame, currentFrame: frame, startLocation: start)
        XCTAssertFalse(LeadSheetChordMoveDragPolicy.hasMeaningfulTranslation(for: drag, at: start))
        XCTAssertFalse(LeadSheetChordMoveDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: start.x + 0.05, y: start.y)))
        XCTAssertTrue(LeadSheetChordMoveDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: start.x + 0.2, y: start.y)))
        drag.screenPointsPerDisplayedPoint = 2
        XCTAssertTrue(LeadSheetChordMoveDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: start.x, y: start.y + 0.06)))
        drag.screenPointsPerDisplayedPoint = 0.5
        XCTAssertFalse(LeadSheetChordMoveDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: start.x + 0.1, y: start.y)))
    }

    func testChordFineDragBoundsRespectRepeatAndMeterReservationsWithoutChangingStatelessPlacement() {
        let reference = CGRect(x: 100, y: 200, width: 300, height: 40)
        let meter = Meter(numerator: 4, denominator: 4)
        let meterFrame = CGRect(x: 108, y: 200, width: 35, height: 40)
        let guideFrame = LeadSheetChordPlacementGuidePolicy.guideFrame(referenceFrame: reference,
                                                                      leadingRepeatMarkerMaxX: 136, meterChangeFrame: meterFrame)
        let boundedLeading = LeadSheetChordPlacementGuidePolicy.resolvedDragFraction(
            rawFraction: -0.2, initialX: guideFrame.minX + 3, screenPointsPerDisplayedPoint: 1,
            referenceFrame: reference, guideFrame: guideFrame, meter: meter
        )
        XCTAssertNil(boundedLeading.activeGuideX)
        XCTAssertEqual(reference.minX + reference.width * CGFloat(boundedLeading.fraction), meterFrame.maxX + 6, accuracy: 0.0001)
        let boundedTrailing = LeadSheetChordPlacementGuidePolicy.resolvedDragFraction(
            rawFraction: 1.2, initialX: guideFrame.minX + 3, screenPointsPerDisplayedPoint: 1,
            referenceFrame: reference, guideFrame: guideFrame, meter: meter
        )
        XCTAssertEqual(reference.minX + reference.width * CGFloat(boundedTrailing.fraction), reference.maxX - 1, accuracy: 0.0001)
        let guideX = LeadSheetChordPlacementGuidePolicy.guideXs(for: meter, in: guideFrame)[1]
        let stateless = LeadSheetChordPlacementGuidePolicy.resolvedFraction(
            rawFraction: Double((guideX + 10 - reference.minX) / reference.width),
            referenceFrame: reference, guideFrame: guideFrame, meter: meter
        )
        XCTAssertEqual(stateless.activeGuideX, guideX)
    }

    func testChordWeakDragCrossMeasureUsesOffCenterPointerAndDestinationMeter() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(title: "Cross Measure Fine Drag", measureCount: 2, layoutStyle: style)
            let sourceID = chart.measures[0].id
            let targetID = chart.measures[1].id
            chart.systems[0].measures[1].meterOverride = Meter(numerator: 6, denominator: 8)
            let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Db7(b9)"), rawInput: "Db7(b9)", to: sourceID, atFraction: 0.18
            ))
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
            let sourceMeasure = try XCTUnwrap(layout.systems.first?.measures.first)
            let targetMeasure = try XCTUnwrap(layout.systems.first?.measures.dropFirst().first)
            let chord = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == chordID })
            let start = CGPoint(x: chord.frame.maxX - 2, y: chord.frame.midY)
            var drag = ActiveChordMoveDrag(chordID: chordID, sourcePageLayout: layout,
                                          initialFrame: chord.frame, currentFrame: chord.frame, startLocation: start)
            let location = CGPoint(x: targetMeasure.chordBandFrame.minX + 10, y: start.y)
            let rawFrame = LeadSheetChordMoveDragPolicy.previewFrame(for: drag, at: location, boundedBy: layout.paperFrame)
            XCTAssertLessThan(rawFrame.midX, targetMeasure.chordBandFrame.minX)
            let preview = try XCTUnwrap(LeadSheetChordMoveDragPolicy.positionPreview(at: location, for: drag, chart: chart))
            XCTAssertEqual(preview.measureID, targetID)
            XCTAssertEqual(preview.guideXs.count, 6)
            XCTAssertEqual(preview.targetX, preview.guideFrame.minX, accuracy: 0.0001)
            drag.currentPositionPreview = preview
            let target = try XCTUnwrap(LeadSheetChordMoveDragPolicy.target(at: location, for: drag, chart: chart))
            XCTAssertEqual(target.measureID, targetID)
            XCTAssertEqual(target.fraction, preview.targetFraction, accuracy: 0.000001)
            XCTAssertTrue(chart.moveChordEventInCommittedChordLane(chordID, to: targetID,
                                                                 atFraction: target.fraction, visualFraction: target.fraction))
            XCTAssertTrue(chart.measures[0].chordEvents.isEmpty)
            XCTAssertEqual(chart.measures[1].chordEvents.first?.id, chordID)
            XCTAssertEqual(try XCTUnwrap(chart.measures[1].chordEvents.first?.manualVisualLaneFraction), preview.targetFraction, accuracy: 0.000001)
        }
    }

    func testCommittedChordBarlineOverlayRequiresDeleteControlForDeletion() throws {
        let chart = Chart.blank(title: "Barline Delete", measureCount: 2, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let lineFrame = LeadSheetCommittedChordBarlineOverlayGeometry.lineFrame(for: measure)

        let selectTarget = LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: CGPoint(x: lineFrame.midX, y: lineFrame.midY),
            measures: [measure],
            selectedMeasureID: nil
        )
        XCTAssertEqual(selectTarget, CommittedChordBarlineHitTarget(measureID: measureID, action: .select))

        let selectedLineTarget = LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: CGPoint(x: lineFrame.midX, y: lineFrame.midY),
            measures: [measure],
            selectedMeasureID: measureID
        )
        XCTAssertEqual(selectedLineTarget, CommittedChordBarlineHitTarget(measureID: measureID, action: .select))

        let deleteFrame = LeadSheetCommittedChordBarlineOverlayGeometry.controlFrames(for: measure).delete
        let deleteByControlTarget = LeadSheetCommittedChordBarlineOverlayGeometry.hitTarget(
            at: CGPoint(x: deleteFrame.midX, y: deleteFrame.midY),
            measures: [measure],
            selectedMeasureID: measureID
        )
        XCTAssertEqual(deleteByControlTarget, CommittedChordBarlineHitTarget(measureID: measureID, action: .delete))
    }

    func testChordResizeHandlesRequireSelectedChordAndPreviewSideDrag() throws {
        var chart = Chart.blank(title: "Resize Chord", measureCount: 1, layoutStyle: .simpleChordSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let chordID = try XCTUnwrap(
            chart.appendRecognizedChordEvent(
                try ChordSymbolParser.parse("Cmaj7"),
                rawInput: "Cmaj7",
                to: measureID,
                atFraction: 0.05
            )
        )
        let sourceLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let sourceMeasure = try XCTUnwrap(sourceLayout.systems.first?.measures.first)
        let sourceChordLayout = try XCTUnwrap(sourceMeasure.chordLayouts.first { $0.id == chordID })
        let controlFrames = LeadSheetChordEditOverlayGeometry.controlFrames(for: sourceChordLayout, in: sourceLayout)

        XCTAssertNil(
            LeadSheetChordEditOverlayGeometry.resizeHitTarget(
                at: CGPoint(x: controlFrames.trailingResize.midX, y: controlFrames.trailingResize.midY),
                in: sourceLayout,
                selectedChordID: nil
            )
        )

        let trailingTarget = try XCTUnwrap(
            LeadSheetChordEditOverlayGeometry.resizeHitTarget(
                at: CGPoint(x: controlFrames.trailingResize.midX, y: controlFrames.trailingResize.midY),
                in: sourceLayout,
                selectedChordID: chordID
            )
        )
        XCTAssertEqual(trailingTarget.chordID, chordID)
        XCTAssertEqual(trailingTarget.action, .resizeTrailing)

        let trailingDrag = ActiveChordResizeDrag(
            chordID: chordID,
            sourcePageLayout: sourceLayout,
            edge: .trailing,
            initialFrame: sourceChordLayout.frame,
            currentFrame: sourceChordLayout.frame,
            startLocation: CGPoint(x: controlFrames.trailingResize.midX, y: controlFrames.trailingResize.midY)
        )
        let compressedFrame = LeadSheetChordResizeDragPolicy.previewFrame(
            for: trailingDrag,
            at: CGPoint(x: controlFrames.trailingResize.midX - 8, y: controlFrames.trailingResize.midY),
            boundedBy: sourceLayout.paperFrame
        )
        XCTAssertEqual(compressedFrame.minX, sourceChordLayout.frame.minX, accuracy: 0.001)
        XCTAssertEqual(compressedFrame.width, sourceChordLayout.frame.width - 8, accuracy: 0.001)
        XCTAssertEqual(compressedFrame.height, sourceChordLayout.frame.height, accuracy: 0.001)
        XCTAssertEqual(compressedFrame.midY, sourceChordLayout.frame.midY, accuracy: 0.001)

        let leadingTarget = try XCTUnwrap(LeadSheetChordEditOverlayGeometry.resizeHitTarget(
            at: CGPoint(x: controlFrames.leadingResize.midX, y: controlFrames.leadingResize.midY),
            in: sourceLayout, selectedChordID: chordID))
        XCTAssertEqual(leadingTarget.chordID, chordID)
        XCTAssertEqual(leadingTarget.action, .resizeLeading)
    }

    func testChordResizeHasBoundedWidthCompressionAndNeverChangesHeight() {
        let chart = Chart.blank(title: "Uniform size", measureCount: 1, layoutStyle: .simpleChordSheet)
        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
        let frame = CGRect(x: 100, y: 100, width: 30, height: 40)
        var drag = ActiveChordResizeDrag(
            chordID: UUID(), sourcePageLayout: pageLayout, edge: .trailing,
            initialFrame: frame, currentFrame: frame, startLocation: CGPoint(x: 130, y: 120), initialHorizontalScale: 0.65
        )
        // Full natural width is minimum compression, not font enlargement.
        let enlarged = LeadSheetChordResizeDragPolicy.previewFrame(
            for: drag, at: CGPoint(x: 160, y: 120), boundedBy: frame
        )
        XCTAssertEqual(enlarged.width, 30 / 0.65, accuracy: 0.001)
        XCTAssertEqual(enlarged.height, 40, accuracy: 0.001)
        XCTAssertEqual(enlarged.minX, frame.minX, accuracy: 0.001)
        XCTAssertEqual(enlarged.midY, frame.midY, accuracy: 0.001)
        drag.currentFrame = enlarged
        XCTAssertEqual(LeadSheetChordResizeDragPolicy.horizontalScale(for: drag), 1, accuracy: 0.001)

        let reduced = LeadSheetChordResizeDragPolicy.previewFrame(
            for: drag, at: CGPoint(x: 103, y: 120), boundedBy: frame
        )
        XCTAssertEqual(reduced.width, 30 / 0.65 * 0.35, accuracy: 0.001)
        XCTAssertEqual(reduced.height, 40, accuracy: 0.001)
        XCTAssertLessThan(reduced.width, CGFloat(ChordEvent.minimumManualDisplayWidth))
        drag.currentFrame = reduced
        XCTAssertEqual(LeadSheetChordResizeDragPolicy.horizontalScale(for: drag), 0.35, accuracy: 0.001)
    }

    func testChordResizeHasFineZoomAwareMovementAndFiniteSafetyBounds() {
        let chart = Chart.blank(title: "Fine size", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let pageLayout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
        let frame = CGRect(x: 100, y: 100, width: 30, height: 40)
        let drag = ActiveChordResizeDrag(
            chordID: UUID(), sourcePageLayout: pageLayout, edge: .trailing,
            initialFrame: frame, currentFrame: frame, startLocation: CGPoint(x: 130, y: 120),
            initialHorizontalScale: 0.65, screenPointsPerDisplayedPoint: 2
        )
        XCTAssertFalse(LeadSheetChordResizeDragPolicy.hasMeaningfulTranslation(for: drag, at: drag.startLocation))
        XCTAssertFalse(LeadSheetChordResizeDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: 130.04, y: 220)))
        XCTAssertTrue(LeadSheetChordResizeDragPolicy.hasMeaningfulTranslation(for: drag, at: CGPoint(x: 130.06, y: 120)))
        for delta: CGFloat in [-1.25, -0.2, 0.2, 1.25] {
            let preview = LeadSheetChordResizeDragPolicy.previewFrame(
                for: drag, at: CGPoint(x: 130 + delta, y: 120), boundedBy: frame
            )
            XCTAssertEqual(preview.width, 30 + delta, accuracy: 0.0001)
            XCTAssertEqual(preview.height, 40, accuracy: 0.0001)
            XCTAssertEqual(preview.minY, frame.minY, accuracy: 0.0001)
        }
        XCTAssertEqual(
            LeadSheetChordResizeDragPolicy.previewFrame(for: drag, at: CGPoint(x: CGFloat.nan, y: 120), boundedBy: frame),
            frame
        )
        let tiny = LeadSheetChordResizeDragPolicy.previewFrame(for: drag, at: CGPoint(x: -1_000, y: 120), boundedBy: frame)
        let huge = LeadSheetChordResizeDragPolicy.previewFrame(for: drag, at: CGPoint(x: 100_000, y: 120), boundedBy: frame)
        XCTAssertEqual(tiny.width / frame.width * 0.65, CGFloat(ChordEvent.minimumManualHorizontalScale), accuracy: 0.001)
        XCTAssertEqual(huge.width / frame.width * 0.65, CGFloat(ChordEvent.maximumManualHorizontalScale), accuracy: 0.001)
        XCTAssertEqual(tiny.height, frame.height)
        XCTAssertEqual(huge.height, frame.height)
    }

    func testChordResizePreviewCommitAndReopenMatchInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let sizes: [(horizontal: Double?, legacyScale: Double?, legacyWidth: Double?)] = [
                (0.35, nil, nil), (0.65, nil, nil), (1, nil, nil),
                (nil, 0.1, nil), (nil, 1.8, nil), (nil, nil, 18), (nil, nil, 240)
            ]
            for size in sizes {
                var chart = Chart.blank(title: "Persistent size", measureCount: 4, layoutStyle: style)
                let measureID = try XCTUnwrap(chart.measures.first?.id)
                let chordID = try XCTUnwrap(chart.appendRecognizedChordEvent(
                    try ChordSymbolParser.parse("Bbmaj7(#11)/D"), rawInput: "Bbmaj7(#11)/D", to: measureID, atFraction: 0.25
                ))
                if let horizontal = size.horizontal {
                    _ = chart.setChordEventManualHorizontalScale(horizontal, for: chordID)
                } else if let legacyScale = size.legacyScale {
                    _ = chart.setChordEventManualDisplayScale(legacyScale, for: chordID)
                } else {
                    _ = chart.setChordEventManualDisplayWidth(size.legacyWidth, for: chordID)
                }
                let beforeEvent = try XCTUnwrap(chart.chordEvent(id: chordID))
                let before = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: CGSize(width: 900, height: 1200))
                let original = try XCTUnwrap(before.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == chordID })
                for delta: CGFloat in [-1.25, -0.2, 0.2, 1.25, 30] {
                    var drag = ActiveChordResizeDrag(
                        chordID: chordID, sourcePageLayout: before, edge: .trailing,
                        initialFrame: original.frame, currentFrame: original.frame,
                        startLocation: CGPoint(x: original.frame.maxX, y: original.frame.midY),
                        initialHorizontalScale: original.horizontalCompressionScale
                    )
                    drag.currentFrame = LeadSheetChordResizeDragPolicy.previewFrame(
                        for: drag, at: CGPoint(x: drag.startLocation.x + delta, y: drag.startLocation.y), boundedBy: before.paperFrame
                    )
                    var resized = chart
                    let scale = LeadSheetChordResizeDragPolicy.horizontalScale(for: drag)
                    _ = resized.setChordEventManualHorizontalScale(scale, for: chordID)
                    let placement = try XCTUnwrap(LeadSheetChordResizeDragPolicy.visualPlacement(for: drag))
                    XCTAssertTrue(resized.moveChordEventInCommittedChordLane(
                        chordID, to: placement.measureID, atFraction: nil,
                        visualFraction: placement.fraction, preserveMusicalPlacement: true
                    ))
                    resized = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(resized))
                    let after = LeadSheetPageLayoutEngine.pageLayout(for: resized, pageSize: CGSize(width: 900, height: 1200))
                    let committed = try XCTUnwrap(after.systems.flatMap(\.measures).flatMap(\.chordLayouts).first { $0.id == chordID })
                    XCTAssertEqual(committed.frame.minX, drag.currentFrame.minX, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.midY, drag.currentFrame.midY, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.width, drag.currentFrame.width, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.height, drag.currentFrame.height, accuracy: 0.001)
                    XCTAssertEqual(try XCTUnwrap(committed.renderFontSize), original.baseFontSize, accuracy: 0.001)
                    XCTAssertEqual(committed.frame.height, original.frame.height, accuracy: 0.001)
                    XCTAssertEqual(committed.horizontalCompressionScale, CGFloat(scale), accuracy: 0.001)
                    XCTAssertEqual(after.systems.flatMap(\.measures).map(\.frame), before.systems.flatMap(\.measures).map(\.frame))
                    var expected = beforeEvent
                    expected.manualHorizontalScale = scale
                    expected.manualDisplayScale = nil
                    expected.manualDisplayWidth = nil
                    expected.manualVisualLaneFraction = placement.fraction
                    XCTAssertEqual(resized.chordEvent(id: chordID), expected)
                }
            }
        }
    }

    func testBrowseModeKeepsCueTextEditable() {
        XCTAssertTrue(EditorCanvasMode.browse.allowsCueTextEditing)
    }

    func testRhythmChordInkScopeKeepsThinLaneAboveStaff() throws {
        let chart = Chart.blank(title: "Top Lane Chord", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let inkCenterX = measure.chordBandFrame.midX
        let inkStartInView = CGPoint(
            x: inkCenterX - 8,
            y: laneFrame.midY - 8
        )
        let inkEndInView = CGPoint(
            x: inkCenterX + 8,
            y: laneFrame.midY + 4
        )
        let localStart = CGPoint(
            x: inkStartInView.x - chordFrame.minX,
            y: inkStartInView.y - chordFrame.minY
        )
        let localEnd = CGPoint(
            x: inkEndInView.x - chordFrame.minX,
            y: inkEndInView.y - chordFrame.minY
        )

        XCTAssertLessThan(laneFrame.height, measure.chordWritingFrame.height)
        XCTAssertTrue(laneFrame.contains(CGPoint(x: measure.chordBandFrame.midX, y: measure.chordBandFrame.midY)))
        XCTAssertLessThan(laneFrame.maxY, measure.staffFrame.minY)
        XCTAssertFalse(laneFrame.contains(CGPoint(x: measure.staffFrame.midX, y: measure.staffFrame.minY + 4)))

        let drawing = PKDrawing(strokes: [
            stroke(points: [localStart, localEnd], creationDate: Date(timeIntervalSince1970: 30))
        ])
        let target = try XCTUnwrap(
            LeadSheetChordInkRecognitionTargeting.target(
                for: drawing,
                chordFrame: chordFrame,
                pageLayout: layout
            )
        )

        XCTAssertEqual(target.measureID, measureID)
        XCTAssertGreaterThanOrEqual(target.fraction, 0)
        XCTAssertLessThan(target.fraction, 1)
    }

    func testChordTargetingUsesRhythmFirstMeasureBodyAfterSetupExtension() throws {
        let chart = Chart.blank(title: "Top Lane Chord", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let setupExtensionPoint = CGPoint(
            x: measure.frame.minX + 20,
            y: measure.chordWritingFrame.midY
        )
        let inkStartX = measure.staffFrame.minX + measure.staffFrame.width * 0.08
        let drawing = PKDrawing(strokes: [
            chordStroke(
                in: measure,
                fromX: inkStartX,
                toX: inkStartX + 16,
                chordFrame: chordFrame
            )
        ])

        XCTAssertGreaterThan(measure.staffFrame.minX, measure.frame.minX)
        XCTAssertEqual(measure.chordWritingFrame.minX, measure.staffFrame.minX + 2, accuracy: 0.001)
        XCTAssertLessThan(measure.chordWritingFrame.width, measure.frame.width)
        XCTAssertFalse(LeadSheetCanvasInteractionTargeting.chordWritingBandContains(setupExtensionPoint, in: layout))

        let target = try XCTUnwrap(
            LeadSheetChordInkRecognitionTargeting.target(
                for: drawing,
                chordFrame: chordFrame,
                pageLayout: layout
            )
        )

        XCTAssertEqual(target.measureID, measureID)
        XCTAssertGreaterThanOrEqual(target.fraction, 0)
        XCTAssertLessThan(target.fraction, 0.2)
    }

    func testRhythmChordBatchTargetingUsesDraftBarlineSegmentsInsideThinLane() throws {
        var chart = Chart.draft(title: "Rhythm Draft Boundary Chords", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Rhythm Draft Boundary Chords",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let barlineFraction = 0.52
        let barlineX = laneFrame.minX + laneFrame.width * CGFloat(barlineFraction)
        let y = laneFrame.midY
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: barlineX - 46 - chordFrame.minX, y: y - 14 - chordFrame.minY),
                    CGPoint(x: barlineX - 22 - chordFrame.minX, y: y + 12 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: barlineX + 22 - chordFrame.minX, y: y - 14 - chordFrame.minY),
                    CGPoint(x: barlineX + 46 - chordFrame.minX, y: y + 12 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            )
        ])

        XCTAssertLessThan(measure.chordBandFrame.height, measure.chordWritingFrame.height)
        XCTAssertTrue(measure.chordWritingFrame.contains(measure.chordBandFrame))

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            draftBarlines: [
                DraftBarline(
                    measureID: measureID,
                    measureIndex: measure.index,
                    fraction: barlineFraction,
                    laneLocation: ChordInkDraftLaneLocation(systemIndex: 0, fraction: barlineFraction),
                    metrics: DraftBarlineGestureMetrics(
                        height: Double(laneFrame.height),
                        width: 2,
                        angleDegreesFromVertical: 0,
                        straightness: 1,
                        laneCoverage: 1
                    )
                )
            ]
        )

        XCTAssertEqual(
            result.targets.count,
            2,
            "route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount)"
        )
        XCTAssertEqual(result.diagnostics.selectedRoute, "draft_barline_lane")
        XCTAssertEqual(result.targets.map(\.measureID), [measureID, measureID])
        XCTAssertLessThan(result.targets[0].laneLocation?.fraction ?? 1, barlineFraction)
        XCTAssertGreaterThan(result.targets[1].laneLocation?.fraction ?? 0, barlineFraction)
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)
    }

    func testChordBoundaryHypothesisValidatesCanonicalExhaustiveOwnership() throws {
        let hypothesis = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 5,
                targetRecognitionStrokeIndices: [[2, 0], [3]]
            )
        )

        XCTAssertEqual(hypothesis.schemaVersion, 1)
        XCTAssertEqual(hypothesis.targetRecognitionStrokeIndices, [[0, 2], [3]])
        XCTAssertEqual(hypothesis.unassignedRecognitionStrokeIndices, [1, 4])
        XCTAssertEqual(
            hypothesis.canonicalPartitionSignature,
            LeadSheetChordInkBoundaryPartitionSignature(
                targetRecognitionStrokeIndices: [[0, 2], [3]],
                unassignedRecognitionStrokeIndices: [1, 4]
            )
        )
        XCTAssertNil(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 5,
                targetRecognitionStrokeIndices: []
            )
        )
        XCTAssertNil(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 5,
                targetRecognitionStrokeIndices: [[0, 0]]
            )
        )
        XCTAssertNil(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 5,
                targetRecognitionStrokeIndices: [[0, 1], [1, 2]]
            )
        )
        XCTAssertNil(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 5,
                targetRecognitionStrokeIndices: [[5]]
            )
        )
        XCTAssertNil(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 65,
                targetRecognitionStrokeIndices: (0..<65).map { [$0] }
            )
        )
    }

    func testChordBoundaryHypothesisSetDeduplicatesEquivalentPartitions() throws {
        let selected = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 3,
                targetRecognitionStrokeIndices: [[2], [0, 1]]
            )
        )
        let equivalent = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .measureLane,
                recognitionStrokeCount: 3,
                targetRecognitionStrokeIndices: [[1, 0], [2]]
            )
        )
        let wholeInk = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .wholeRecognitionInk,
                recognitionStrokeCount: 3,
                targetRecognitionStrokeIndices: [[0, 1, 2]]
            )
        )
        let set = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesisSet(
                recognitionStrokeCount: 3,
                candidates: [selected, equivalent, wholeInk]
            )
        )

        XCTAssertEqual(set.schemaVersion, 1)
        XCTAssertEqual(set.hypotheses.count, 2)
        XCTAssertEqual(set.hypotheses.map(\.route), [.gapFallback, .wholeRecognitionInk])
        XCTAssertEqual(
            Set(set.hypotheses.map(\.canonicalPartitionSignature)).count,
            set.hypotheses.count
        )
    }

    func testChordBatchTargetingStopsBeforeAdditionalClusteringWhenCancelled() throws {
        var chart = Chart.draft(title: "Cancelled Batch Targeting", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Cancelled Batch Targeting",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: laneFrame.minX + 40 - chordFrame.minX, y: laneFrame.minY - chordFrame.minY),
                    CGPoint(x: laneFrame.minX + 55 - chordFrame.minX, y: laneFrame.maxY - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            )
        ])
        var continuationChecks = 0

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            shouldContinue: {
                continuationChecks += 1
                return continuationChecks < 3
            }
        )

        XCTAssertTrue(result.isCancelled)
        XCTAssertTrue(result.targets.isEmpty)
        XCTAssertNil(result.boundaryHypothesisSet)
        XCTAssertEqual(result.diagnostics.selectedRoute, "cancelled")
        XCTAssertEqual(continuationChecks, 3)
    }

    func testChordTargetingUsesCommittedSimpleTerminalSpan() throws {
        let fixture = try committedTerminalSpanFixture()
        let measureID = try XCTUnwrap(fixture.measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: fixture.layout)
        let localCenter = CGPoint(
            x: fixture.location.x - chordFrame.minX,
            y: fixture.location.y - chordFrame.minY
        )
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: localCenter.x - 9, y: localCenter.y - 9),
                    CGPoint(x: localCenter.x + 9, y: localCenter.y + 9)
                ],
                creationDate: Date(timeIntervalSince1970: 30)
            )
        ])

        let target = try XCTUnwrap(
            LeadSheetChordInkRecognitionTargeting.target(
                for: drawing,
                chordFrame: chordFrame,
                pageLayout: fixture.layout
            )
        )
        XCTAssertEqual(target.measureID, measureID)
        XCTAssertGreaterThan(target.fraction, 0.8)
    }

    func testChordBatchTargetingSplitsAdjacentMeasureChordGroups() throws {
        let chart = Chart.blank(title: "Batch Chords", measureCount: 4, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measures = Array(layout.systems.flatMap(\.measures).prefix(3))
        XCTAssertEqual(measures.count, 3)
        let measureIDs = try measures.map { measure in
            try XCTUnwrap(measure.sourceMeasureID)
        }
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let drawing = PKDrawing(strokes: [
            chordStroke(in: measures[0], fromX: measures[0].chordWritingFrame.maxX - 24, toX: measures[0].chordWritingFrame.maxX - 10, chordFrame: chordFrame),
            chordStroke(in: measures[1], fromX: measures[1].chordWritingFrame.minX + 10, toX: measures[1].chordWritingFrame.minX + 24, chordFrame: chordFrame),
            chordStroke(in: measures[2], fromX: measures[2].chordWritingFrame.minX + 10, toX: measures[2].chordWritingFrame.minX + 24, chordFrame: chordFrame)
        ])

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(targets.count, 3)
        XCTAssertEqual(targets.map(\.measureID), measureIDs)
    }

    func testChordBatchTargetingDoesNotSplitSingleGlyphFragmentsIntoMultipleDraftTargets() throws {
        let chart = Chart.blank(title: "Single Glyph", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let baselineY = laneFrame.midY
        let stemX = laneFrame.minX + 72
        let bowlStartX = stemX + 45
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: stemX - chordFrame.minX, y: baselineY - 22 - chordFrame.minY),
                    CGPoint(x: stemX - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: bowlStartX - chordFrame.minX, y: baselineY - 21 - chordFrame.minY),
                    CGPoint(x: bowlStartX + 24 - chordFrame.minX, y: baselineY - 2 - chordFrame.minY),
                    CGPoint(x: bowlStartX - chordFrame.minX, y: baselineY + 21 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            )
        ])

        XCTAssertEqual(ChordInkBatchClusterer.clusters(for: PencilKitInkAdapter.inkStrokes(from: drawing)).count, 2)
        XCTAssertTrue(
            LeadSheetChordInkRecognitionTargeting.batchTargets(
                for: drawing,
                chordFrame: chordFrame,
                pageLayout: layout
            ).isEmpty
        )
    }

    func testChordBatchTargetingSplitsClearlySeparatedOpenLaneChordGroups() throws {
        var chart = Chart.draft(title: "Open Lane Chords", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Open Lane Chords",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let baselineY = laneFrame.midY
        let firstX = laneFrame.minX + 70
        let secondX = firstX + 130
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: firstX - chordFrame.minX, y: baselineY - 22 - chordFrame.minY),
                    CGPoint(x: firstX + 26 - chordFrame.minX, y: baselineY - 4 - chordFrame.minY),
                    CGPoint(x: firstX + 4 - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: secondX - chordFrame.minX, y: baselineY - 22 - chordFrame.minY),
                    CGPoint(x: secondX + 26 - chordFrame.minX, y: baselineY - 4 - chordFrame.minY),
                    CGPoint(x: secondX + 4 - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            )
        ])

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(result.targets.count, 2)
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)

        let hypothesisSet = try XCTUnwrap(result.boundaryHypothesisSet)
        let selectedSignature = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .gapFallback,
                recognitionStrokeCount: 2,
                targetRecognitionStrokeIndices: result.targets.map(\.recognitionStrokeIndices)
            )
        ).canonicalPartitionSignature
        let wholeInkSignature = try XCTUnwrap(
            LeadSheetChordInkBoundaryHypothesis(
                route: .wholeRecognitionInk,
                recognitionStrokeCount: 2,
                targetRecognitionStrokeIndices: [[0, 1]]
            )
        ).canonicalPartitionSignature
        let signatures = Set(hypothesisSet.hypotheses.map(\.canonicalPartitionSignature))

        XCTAssertEqual(hypothesisSet.recognitionStrokeCount, 2)
        XCTAssertGreaterThanOrEqual(hypothesisSet.hypotheses.count, 2)
        XCTAssertTrue(signatures.contains(selectedSignature))
        XCTAssertTrue(signatures.contains(wholeInkSignature))
        for hypothesis in hypothesisSet.hypotheses {
            let accountedIndices = hypothesis.targetRecognitionStrokeIndices.flatMap { $0 }
                + hypothesis.unassignedRecognitionStrokeIndices
            XCTAssertEqual(accountedIndices.sorted(), [0, 1])
            XCTAssertEqual(Set(accountedIndices).count, accountedIndices.count)
        }
    }

    func testChordBatchTargetingFallsBackWhenLaneRootSequenceWouldDropContinuationLaneStroke() throws {
        var chart = Chart.draft(title: "Partial Lane Root Sequence", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Partial Lane Root Sequence",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let openMeasureID = try XCTUnwrap(chart.measures.first(where: { $0.authoringState == .open })?.id)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400),
            includesChordInkContinuationLanes: true
        )
        let chordRegion = LeadSheetActiveInkScope.chordWritingRegion(for: layout)
        let firstLane = try XCTUnwrap(chordRegion.inputFrames.first)
        let continuationLane = try XCTUnwrap(chordRegion.inputFrames.dropFirst().first)
        let firstBaselineY = firstLane.midY
        let continuationBaselineY = continuationLane.midY
        let firstX = firstLane.minX + 70
        let secondX = firstX + 130
        let continuationX = continuationLane.minX + 90
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: firstX - chordRegion.frame.minX, y: firstBaselineY - 22 - chordRegion.frame.minY),
                    CGPoint(x: firstX + 26 - chordRegion.frame.minX, y: firstBaselineY - 4 - chordRegion.frame.minY),
                    CGPoint(x: firstX + 4 - chordRegion.frame.minX, y: firstBaselineY + 22 - chordRegion.frame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: secondX - chordRegion.frame.minX, y: firstBaselineY - 22 - chordRegion.frame.minY),
                    CGPoint(x: secondX + 26 - chordRegion.frame.minX, y: firstBaselineY - 4 - chordRegion.frame.minY),
                    CGPoint(x: secondX + 4 - chordRegion.frame.minX, y: firstBaselineY + 22 - chordRegion.frame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            ),
            stroke(
                points: [
                    CGPoint(x: continuationX - chordRegion.frame.minX, y: continuationBaselineY - 22 - chordRegion.frame.minY),
                    CGPoint(x: continuationX + 26 - chordRegion.frame.minX, y: continuationBaselineY - 4 - chordRegion.frame.minY),
                    CGPoint(x: continuationX + 4 - chordRegion.frame.minX, y: continuationBaselineY + 22 - chordRegion.frame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 42)
            )
        ])

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordRegion.frame,
            pageLayout: layout
        )

        XCTAssertEqual(result.diagnostics.selectedRoute, "measure_lane")
        XCTAssertEqual(result.diagnostics.laneSequentialClusterCount, 0)
        XCTAssertEqual(result.targets.count, 3)
        XCTAssertEqual(result.targets.map(\.measureID), [openMeasureID, openMeasureID, openMeasureID])
        XCTAssertEqual(result.targets.map { $0.laneLocation?.systemIndex }, [0, 0, 1])
        XCTAssertEqual(result.targets.flatMap(\.strokes).count, 3)
    }

    func testChordBatchTargetingKeepsDetachedPendingConstructionAfterCompletedRootForBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.draft(title: "Completed Root Then Construction", layoutStyle: style)
            chart.completeInitialSetup(
                title: "Completed Root Then Construction",
                key: .cMajor,
                meter: Meter(numerator: 4, denominator: 4),
                staffStyle: .fiveLine,
                startingMeasureCount: 1
            )
            let layout = LeadSheetPageLayoutEngine.pageLayout(
                for: chart,
                pageSize: CGSize(width: 900, height: 1200)
            )
            let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
            let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
            let pointSets = deviceCThenDetachedDPointSets(
                offsetX: laneFrame.minX + 64 - chordFrame.minX - 193.9,
                offsetY: laneFrame.midY - chordFrame.minY - 68
            )
            let strokes = pointSets.enumerated().map { index, points in
                stroke(points: points, creationDate: Date(timeIntervalSince1970: 80 + TimeInterval(index)))
            }

            for count in 2...3 {
                let drawing = PKDrawing(strokes: Array(strokes.prefix(count)))
                let adaptedStrokes = PencilKitInkAdapter.inkStrokes(from: drawing)
                let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
                    for: drawing,
                    chordFrame: chordFrame,
                    pageLayout: layout
                )
                XCTAssertEqual(result.targets.count, 2, "style=\(style) prefix=\(count) route=\(result.diagnostics.selectedRoute)")
                guard result.targets.count == 2 else { continue }
                XCTAssertEqual(result.targets[0].strokes, [adaptedStrokes[0]])
                XCTAssertEqual(result.targets[1].strokes, Array(adaptedStrokes.dropFirst()))
                XCTAssertEqual(
                    ChordInkRecognizer().recognize(strokes: result.targets[0].strokes).match?.displayText,
                    "C",
                    "style=\(style) prefix=\(count)"
                )
            }
        }
    }

    func testChordBatchTargetingDoesNotAbsorbDetachedDIntoPriorCOpenLaneRoot() throws {
        var chart = Chart.draft(title: "Open Lane C Then D", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Open Lane C Then D",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = deviceCThenDetachedDPointSets(
            offsetX: laneFrame.minX + 64 - chordFrame.minX - 193.9,
            offsetY: laneFrame.midY - chordFrame.minY - 68
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 80 + TimeInterval(index))
            )
        })

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets[0].strokes.count, 1)
        XCTAssertEqual(targets[1].strokes.count, 2)
        XCTAssertLessThan(targets[0].visualOrder, targets[1].visualOrder)
    }

    func testChordBatchTargetingDoesNotAbsorbRepeatDeviceDIntoPriorCOpenLaneRoot() throws {
        var chart = Chart.draft(title: "Open Lane C Then D Repeat", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Open Lane C Then D Repeat",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = repeatDeviceCThenDetachedDPointSets(
            offsetX: laneFrame.minX + 120 - chordFrame.minX - 168.1,
            offsetY: laneFrame.midY - chordFrame.minY - 70
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 90 + TimeInterval(index))
            )
        })

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets[0].strokes.count, 1)
        XCTAssertEqual(targets[1].strokes.count, 2)
        XCTAssertLessThan(targets[0].visualOrder, targets[1].visualOrder)
    }

    func testRhythmChordBatchTargetingDoesNotCollapseDeviceCThenDIntoSingleRead() throws {
        var chart = Chart.draft(title: "Rhythm C Then D", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Rhythm C Then D",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = repeatDeviceCThenDetachedDPointSets(
            offsetX: measure.chordWritingFrame.minX + 60 - chordFrame.minX - 168.1,
            offsetY: laneFrame.midY - chordFrame.minY - 70
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 110 + TimeInterval(index))
            )
        })

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(
            result.targets.count,
            2,
            "route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount)"
        )
        XCTAssertEqual(result.diagnostics.selectedRoute, "lane_root_sequence")
        XCTAssertEqual(result.diagnostics.laneSequentialClusterCount, 2)
        XCTAssertEqual(result.targets.map(\.strokes.count), [1, 2])
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)
    }

    func testRhythmChordBatchTargetingKeepsLatestLooseCThenFragmentedDSeparate() throws {
        var chart = Chart.draft(title: "Rhythm Current Device C Then D", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Rhythm Current Device C Then D",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = latestRhythmLooseCThenFragmentedDPointSets(
            offsetX: measure.chordWritingFrame.minX + 50 - chordFrame.minX - 56.7126,
            offsetY: laneFrame.midY - chordFrame.minY - 34
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 112 + TimeInterval(index))
            )
        })

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(
            result.targets.count,
            2,
            "route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount)"
        )
        XCTAssertNotEqual(result.diagnostics.selectedRoute, "measure_lane_collapsed")
        XCTAssertEqual(result.targets.map(\.strokes.count), [1, 3])
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)
    }

    func testRhythmChordBatchTargetingKeepsLatestCloseCThenFragmentedFSeparate() throws {
        var chart = Chart.draft(title: "Rhythm Current Device C Then F", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Rhythm Current Device C Then F",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = latestRhythmCloseCThenFragmentedFPointSets(
            offsetX: measure.chordWritingFrame.minX + 48 - chordFrame.minX - 52.6261,
            offsetY: laneFrame.midY - chordFrame.minY - 30
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 116 + TimeInterval(index))
            )
        })

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(
            result.targets.count,
            2,
            "route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount)"
        )
        XCTAssertNotEqual(result.diagnostics.selectedRoute, "measure_lane_collapsed")
        XCTAssertEqual(result.targets.map(\.strokes.count), [1, 3])
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)
    }

    func testRhythmChordBatchTargetingDoesNotSplitAttachedFlatAsDetachedRoot() throws {
        var chart = Chart.draft(title: "Rhythm C Flat Guard", layoutStyle: .rhythmSectionSheet)
        chart.completeInitialSetup(
            title: "Rhythm C Flat Guard",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1,
            clef: .bass
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let baseX = measure.chordWritingFrame.minX + 50 - chordFrame.minX
        let baseY = laneFrame.midY - chordFrame.minY - 34
        let transformedStrokes = try transformedTemplatePointSets(
            "C",
            offsetX: baseX,
            offsetY: baseY,
            scale: 0.72
        ) + transformedTemplatePointSets(
            "b",
            offsetX: baseX + 33,
            offsetY: baseY + 3,
            scale: 0.34
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 120 + TimeInterval(index))
            )
        })

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertTrue(
            result.targets.isEmpty,
            "attached flat should remain a single recognition target route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount) strokeCounts=\(result.targets.map(\.strokes.count))"
        )
        XCTAssertNotEqual(result.diagnostics.selectedRoute, "lane_root_sequence")
        XCTAssertNotEqual(result.diagnostics.selectedRoute, "measure_lane_root_sequence")
    }

    func testChordBatchTargetingDoesNotAbsorbRepeatDeviceDIntoPriorCWithLeftNeighbors() throws {
        var chart = Chart.draft(title: "Open Lane A B C Then D Repeat", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Open Lane A B C Then D Repeat",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let transformedStrokes = repeatDeviceABCDPointSets(
            offsetX: laneFrame.minX + 40 - chordFrame.minX - 21.9,
            offsetY: laneFrame.midY - chordFrame.minY - 75
        )
        let drawing = PKDrawing(strokes: transformedStrokes.enumerated().map { index, points in
            stroke(
                points: points,
                creationDate: Date(timeIntervalSince1970: 100 + TimeInterval(index))
            )
        })

        let result = LeadSheetChordInkRecognitionTargeting.batchTargetingResult(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )
        let adaptedStrokes = PencilKitInkAdapter.inkStrokes(from: drawing)
        let sequentialGroups = ChordInkSequentialGrouper().groups(
            for: adaptedStrokes.enumerated().map {
                (index: $0.offset, stroke: $0.element)
            }
        )
        let sequentialGroupSummary = sequentialGroups.map { group in
            let rootText = group.rootText ?? "nil"
            let rootConfidence = group.rootConfidence.map { String($0) } ?? "nil"
            return "indices=\(group.strokeIndices) root=\(rootText) confidence=\(rootConfidence) modifierLed=\(group.rootWasModifierLed) rootBounds=\(group.rootBounds) bounds=\(group.bounds)"
        }.joined(separator: " | ")
        let glyphSummary = StrokeClusterer().indexedClusters(adaptedStrokes).map { cluster in
            let candidates = GestureTemplateRecognizer().rankedCandidates(
                for: cluster.cluster,
                templates: ChordGlyphTemplateLibrary.initialTemplates,
                limit: 8
            )
            let candidateSummary = candidates.map { "\($0.text):\($0.confidence)" }
            return "indices=\(cluster.originalIndexes) bounds=\(cluster.cluster.bounds) candidates=\(candidateSummary)"
        }.joined(separator: " | ")
        let expectedChunkSummary = [[0, 1, 2], [3, 4], [5], [6, 7]].map { indices in
            let cluster = InkCluster(strokes: indices.map { adaptedStrokes[$0] })
            let candidates = GestureTemplateRecognizer().rankedCandidates(
                for: cluster,
                templates: ChordGlyphTemplateLibrary.initialTemplates,
                limit: 8
            )
            let candidateSummary = candidates.map { "\($0.text):\($0.confidence)" }
            return "indices=\(indices) candidates=\(candidateSummary)"
        }.joined(separator: " | ")

        XCTAssertEqual(
            result.targets.count,
            4,
            "route=\(result.diagnostics.selectedRoute) draft=\(result.diagnostics.draftBarlineClusterCount) laneSequence=\(result.diagnostics.laneSequentialClusterCount) measure=\(result.diagnostics.measureLaneClusterCount) fallback=\(result.diagnostics.fallbackClusterCount) selected=\(result.diagnostics.selectedClusterCount) groups=[\(sequentialGroupSummary)] glyphs=[\(glyphSummary)] expectedChunks=[\(expectedChunkSummary)]"
        )
        XCTAssertEqual(result.diagnostics.selectedRoute, "lane_root_sequence")
        XCTAssertEqual(result.diagnostics.laneSequentialClusterCount, 4)
        XCTAssertEqual(result.targets.map(\.strokes.count), [3, 2, 1, 2])
        XCTAssertLessThan(result.targets[0].visualOrder, result.targets[1].visualOrder)
        XCTAssertLessThan(result.targets[1].visualOrder, result.targets[2].visualOrder)
        XCTAssertLessThan(result.targets[2].visualOrder, result.targets[3].visualOrder)
    }

    func testChordBatchTargetingPreservesStrokeOrderAndOwnershipIndicesInsideTargets() throws {
        var chart = Chart.draft(title: "Batch Stroke Order", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Batch Stroke Order",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let baselineY = laneFrame.midY
        let firstX = laneFrame.minX + 72
        let secondX = firstX + 128
        let firstBody = stroke(
            points: [
                CGPoint(x: firstX + 3 - chordFrame.minX, y: baselineY - 23 - chordFrame.minY),
                CGPoint(x: firstX + 21 - chordFrame.minX, y: baselineY - 21 - chordFrame.minY),
                CGPoint(x: firstX + 34 - chordFrame.minX, y: baselineY - 10 - chordFrame.minY),
                CGPoint(x: firstX + 39 - chordFrame.minX, y: baselineY + 4 - chordFrame.minY),
                CGPoint(x: firstX + 34 - chordFrame.minX, y: baselineY + 17 - chordFrame.minY),
                CGPoint(x: firstX + 20 - chordFrame.minX, y: baselineY + 23 - chordFrame.minY),
                CGPoint(x: firstX + 3 - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
            ],
            creationDate: Date(timeIntervalSince1970: 40)
        )
        let firstStem = stroke(
            points: [
                CGPoint(x: firstX - chordFrame.minX, y: baselineY - 24 - chordFrame.minY),
                CGPoint(x: firstX - chordFrame.minX, y: baselineY + 24 - chordFrame.minY)
            ],
            creationDate: Date(timeIntervalSince1970: 41)
        )
        let secondRoot = stroke(
            points: [
                CGPoint(x: secondX - chordFrame.minX, y: baselineY - 22 - chordFrame.minY),
                CGPoint(x: secondX + 26 - chordFrame.minX, y: baselineY - 4 - chordFrame.minY),
                CGPoint(x: secondX + 4 - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
            ],
            creationDate: Date(timeIntervalSince1970: 42)
        )
        let drawing = PKDrawing(strokes: [firstBody, firstStem, secondRoot])

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout
        )

        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets.map(\.recognitionStrokeIndices), [[0, 1], [2]])
        XCTAssertEqual(targets[0].strokes.count, 2)
        XCTAssertGreaterThan(targets[0].strokes[0].bounds.minX, targets[0].strokes[1].bounds.minX)
        XCTAssertEqual(
            PencilKitInkAdapter.inkStrokes(from: targets[0].drawing).map(\.bounds.minX),
            targets[0].strokes.map(\.bounds.minX)
        )
    }

    func testChordBatchTargetingSplitsSameOpenLaneGroupsAtDraftBarline() throws {
        var chart = Chart.draft(title: "Draft Boundary Chords", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Draft Boundary Chords",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let barlineFraction = 0.54
        let barlineX = laneFrame.minX + laneFrame.width * CGFloat(barlineFraction)
        let y = laneFrame.midY
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: barlineX - 20 - chordFrame.minX, y: y - chordFrame.minY),
                    CGPoint(x: barlineX - 10 - chordFrame.minX, y: y + 5 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: barlineX + 10 - chordFrame.minX, y: y - chordFrame.minY),
                    CGPoint(x: barlineX + 20 - chordFrame.minX, y: y + 5 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            )
        ])

        XCTAssertTrue(
            LeadSheetChordInkRecognitionTargeting.batchTargets(
                for: drawing,
                chordFrame: chordFrame,
                pageLayout: layout
            ).isEmpty
        )

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            draftBarlines: [
                DraftBarline(
                    measureID: measureID,
                    measureIndex: measure.index,
                    fraction: barlineFraction,
                    metrics: DraftBarlineGestureMetrics(
                        height: Double(laneFrame.height),
                        width: 2,
                        angleDegreesFromVertical: 0,
                        straightness: 1,
                        laneCoverage: 1
                    )
                )
            ]
        )

        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets.map(\.measureID), [measureID, measureID])
        XCTAssertEqual(targets.map(\.strokes.count), [1, 1])
        XCTAssertLessThan(targets[0].fraction, targets[1].fraction)
        XCTAssertLessThan(targets[0].visualOrder, targets[1].visualOrder)
    }

    func testChordBatchTargetingKeepsMultipleChordGroupsInsideDraftBarlineSegments() throws {
        var chart = Chart.draft(title: "Draft Segment Groups", layoutStyle: .simpleChordSheet)
        chart.completeInitialSetup(
            title: "Draft Segment Groups",
            key: .cMajor,
            meter: Meter(numerator: 4, denominator: 4),
            staffStyle: .fiveLine,
            startingMeasureCount: 1
        )
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let barlineFraction = 0.52
        let y = laneFrame.midY
        let chordXs = [0.12, 0.30, 0.64, 0.82].map { fraction in
            laneFrame.minX + laneFrame.width * CGFloat(fraction)
        }
        let drawing = PKDrawing(strokes: chordXs.enumerated().map { index, x in
            stroke(
                points: [
                    CGPoint(x: x - chordFrame.minX, y: y - 22 - chordFrame.minY),
                    CGPoint(x: x + 24 - chordFrame.minX, y: y - 4 - chordFrame.minY),
                    CGPoint(x: x + 4 - chordFrame.minX, y: y + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: TimeInterval(40 + index))
            )
        })

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            draftBarlines: [
                DraftBarline(
                    measureID: measureID,
                    measureIndex: measure.index,
                    fraction: barlineFraction,
                    metrics: DraftBarlineGestureMetrics(
                        height: Double(laneFrame.height),
                        width: 2,
                        angleDegreesFromVertical: 0,
                        straightness: 1,
                        laneCoverage: 1
                    )
                )
            ]
        )

        XCTAssertEqual(targets.count, 4)
        XCTAssertEqual(targets.map(\.measureID), [measureID, measureID, measureID, measureID])
        XCTAssertEqual(targets.map(\.strokes.count), [1, 1, 1, 1])
        XCTAssertTrue(targets.prefix(2).allSatisfy { $0.laneLocation?.fraction ?? 1 < barlineFraction })
        XCTAssertTrue(targets.suffix(2).allSatisfy { $0.laneLocation?.fraction ?? 0 > barlineFraction })
        XCTAssertEqual(targets.map(\.visualOrder), targets.map(\.visualOrder).sorted())
    }

    func testChordBatchTargetingSplitsTightChordGroupsInsideDraftBarlineSegment() throws {
        let chart = Chart.blank(title: "Tight Draft Segment Groups", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let barlineFraction = 0.52
        let y = laneFrame.midY
        let firstX = laneFrame.minX + 70
        let secondX = firstX + 78
        let strokes = [
            stroke(
                points: [
                    CGPoint(x: firstX - chordFrame.minX, y: y - 22 - chordFrame.minY),
                    CGPoint(x: firstX + 24 - chordFrame.minX, y: y - 4 - chordFrame.minY),
                    CGPoint(x: firstX + 4 - chordFrame.minX, y: y + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: firstX + 30 - chordFrame.minX, y: y - 18 - chordFrame.minY),
                    CGPoint(x: firstX + 42 - chordFrame.minX, y: y - 2 - chordFrame.minY),
                    CGPoint(x: firstX + 32 - chordFrame.minX, y: y + 18 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            ),
            stroke(
                points: [
                    CGPoint(x: secondX - chordFrame.minX, y: y - 22 - chordFrame.minY),
                    CGPoint(x: secondX + 24 - chordFrame.minX, y: y - 4 - chordFrame.minY),
                    CGPoint(x: secondX + 4 - chordFrame.minX, y: y + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 42)
            ),
            stroke(
                points: [
                    CGPoint(x: secondX + 30 - chordFrame.minX, y: y - 18 - chordFrame.minY),
                    CGPoint(x: secondX + 42 - chordFrame.minX, y: y - 2 - chordFrame.minY),
                    CGPoint(x: secondX + 32 - chordFrame.minX, y: y + 18 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 43)
            )
        ]
        let drawing = PKDrawing(strokes: strokes)

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            draftBarlines: [
                DraftBarline(
                    measureID: measureID,
                    measureIndex: measure.index,
                    fraction: barlineFraction,
                    metrics: DraftBarlineGestureMetrics(
                        height: Double(laneFrame.height),
                        width: 2,
                        angleDegreesFromVertical: 0,
                        straightness: 1,
                        laneCoverage: 1
                    )
                )
            ]
        )

        XCTAssertEqual(targets.count, 2)
        XCTAssertEqual(targets.map(\.measureID), [measureID, measureID])
        XCTAssertEqual(targets.map(\.strokes.count), [2, 2])
        XCTAssertTrue(targets.allSatisfy { $0.laneLocation?.fraction ?? 1 < barlineFraction })
        XCTAssertLessThan(targets[0].visualOrder, targets[1].visualOrder)
    }

    func testChordBatchTargetingCollapsesSingleGlyphFragmentsInsideDraftBarlineSegment() throws {
        let chart = Chart.blank(title: "Draft Fragment Collapse", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let measureID = try XCTUnwrap(measure.sourceMeasureID)
        let chordFrame = LeadSheetActiveInkScope.chordWritingFrame(for: layout)
        let laneFrame = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingInputFrames(for: layout).first)
        let baselineY = laneFrame.midY
        let stemX = laneFrame.minX + 72
        let bowlStartX = stemX + 45
        let drawing = PKDrawing(strokes: [
            stroke(
                points: [
                    CGPoint(x: stemX - chordFrame.minX, y: baselineY - 22 - chordFrame.minY),
                    CGPoint(x: stemX - chordFrame.minX, y: baselineY + 22 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 40)
            ),
            stroke(
                points: [
                    CGPoint(x: bowlStartX - chordFrame.minX, y: baselineY - 21 - chordFrame.minY),
                    CGPoint(x: bowlStartX + 24 - chordFrame.minX, y: baselineY - 2 - chordFrame.minY),
                    CGPoint(x: bowlStartX - chordFrame.minX, y: baselineY + 21 - chordFrame.minY)
                ],
                creationDate: Date(timeIntervalSince1970: 41)
            )
        ])

        let targets = LeadSheetChordInkRecognitionTargeting.batchTargets(
            for: drawing,
            chordFrame: chordFrame,
            pageLayout: layout,
            draftBarlines: [
                DraftBarline(
                    measureID: measureID,
                    measureIndex: measure.index,
                    fraction: 0.54,
                    metrics: DraftBarlineGestureMetrics(
                        height: Double(laneFrame.height),
                        width: 2,
                        angleDegreesFromVertical: 0,
                        straightness: 1,
                        laneCoverage: 1
                    )
                )
            ]
        )

        XCTAssertTrue(targets.isEmpty)
    }

    func testChordActiveInkScopeUsesExpandedChordLanesInsteadOfWholePage() throws {
        let chart = Chart.blank(title: "Scoped Chord Lane", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let firstMeasure = try XCTUnwrap(layout.systems.first?.measures.first)

        let scope = LeadSheetActiveInkScope.resolve(
            interactionMode: .chordEntry,
            chartLayoutStyle: chart.layoutStyle,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: layout
        )

        guard case .chords(let frame, let inputFrames) = scope else {
            XCTFail("Chord mode should resolve a scoped chord ink region.")
            return
        }

        XCTAssertNotEqual(frame, LeadSheetActiveInkScope.pageWritingFrame(for: layout))
        let firstInputFrame = try XCTUnwrap(inputFrames.first)
        XCTAssertLessThan(firstInputFrame.height, firstMeasure.chordWritingFrame.height)
        XCTAssertTrue(firstInputFrame.contains(CGPoint(x: firstMeasure.chordBandFrame.midX, y: firstMeasure.chordBandFrame.midY)))
        XCTAssertLessThan(firstInputFrame.maxY, firstMeasure.staffFrame.minY)
        XCTAssertEqual(try XCTUnwrap(inputFrames.first).maxX, layout.paperFrame.insetBy(dx: 14, dy: 0).maxX)
        XCTAssertFalse(
            inputFrames.contains {
                $0.contains(CGPoint(x: firstMeasure.frame.minX + 16, y: firstMeasure.chordWritingFrame.midY))
            }
        )
        XCTAssertFalse(inputFrames.contains { $0.contains(CGPoint(x: firstMeasure.staffFrame.midX, y: firstMeasure.frame.maxY - 2)) })
    }

    func testChordWritingBandContainsExpandedLaneOutsideRenderedBand() throws {
        let chart = Chart.blank(title: "Simple Lane", measureCount: 1, layoutStyle: .simpleChordSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let expandedLanePoint = CGPoint(
            x: measure.chordWritingFrame.midX,
            y: (measure.chordWritingFrame.minY + measure.chordBandFrame.minY) / 2
        )

        XCTAssertTrue(measure.chordWritingFrame.contains(expandedLanePoint))
        XCTAssertFalse(measure.chordBandFrame.contains(expandedLanePoint))
        XCTAssertTrue(LeadSheetCanvasInteractionTargeting.chordWritingBandContains(expandedLanePoint, in: layout))
    }

    func testCueTextInSixEightMovesFreelyWithACompatibleSubdivisionForOlderBuilds() throws {
        var chart = Chart.blank(title: "Cue Move", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        chart.defaultMeter = Meter(numerator: 6, denominator: 8)
        let measureID = chart.measures[0].id
        let cueID = try XCTUnwrap(chart.addCueText("Cue", anchorMeasureID: measureID))
        let pageSize = CGSize(width: 900, height: 1200)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let measure = try XCTUnwrap(layout.systems.first?.measures.first)
        let cue = try XCTUnwrap(measure.cueTextLayouts.first)
        let start = CGPoint(x: cue.frame.midX, y: cue.frame.midY)
        let targetX = measure.staffFrame.minX + measure.staffFrame.width * 0.10
        var drag = try XCTUnwrap(ActiveCueTextMoveDrag(cueTextID: cueID, chart: chart, pageLayout: layout,
            pageSize: pageSize, startLocation: start))

        LeadSheetCueTextMoveDragPolicy.update(&drag,
            at: CGPoint(x: start.x + targetX - cue.frame.minX, y: start.y))
        let move = try XCTUnwrap(drag.currentProjection)
        XCTAssertEqual(move.measureID, measureID)
        XCTAssertEqual(move.cueLayout.frame.minX, targetX, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(move.horizontalPlacement).fraction, 0.10, accuracy: 0.0001)
        XCTAssertTrue(LeadSheetCueTextMoveDragPolicy.commit(drag, in: &chart))
        XCTAssertEqual(try XCTUnwrap(chart.cueText(id: cueID)?.beatFraction), 1.0 / 12.0, accuracy: 0.0001)
    }

    func testOnlyOutsideChordLaneTapConfirmsWaitingChordInk() {
        let chart = Chart.blank(title: "Confirm Drag", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let outsideLaneStart = CGPoint(x: layout.paperFrame.midX, y: layout.paperFrame.maxY - 28)
        let insideLaneStart = CGPoint(
            x: layout.systems[0].measures[0].chordWritingFrame.midX,
            y: layout.systems[0].measures[0].chordWritingFrame.midY
        )

        XCTAssertTrue(
            ChordInkTapConfirmGesturePolicy.shouldConfirmOutsideLaneTap(
                location: outsideLaneStart,
                pageLayout: layout,
                hasChordInk: true
            )
        )
        XCTAssertFalse(
            ChordInkTapConfirmGesturePolicy.shouldConfirmOutsideLaneTap(
                location: insideLaneStart,
                pageLayout: layout,
                hasChordInk: true
            )
        )
        XCTAssertFalse(
            ChordInkTapConfirmGesturePolicy.shouldConfirmOutsideLaneTap(
                location: outsideLaneStart,
                pageLayout: layout,
                hasChordInk: false
            )
        )
    }

    func testBrowseEditModeEditsRenderedChordsWithoutInkCanvasOrIdleBoxes() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .browse)

        XCTAssertFalse(policy.pageInkCanvasInteractionEnabled)
        XCTAssertTrue(policy.renderedEditTapEnabled)
        XCTAssertTrue(policy.renderedObjectMovePanEnabled)
        XCTAssertFalse(policy.renderedEditOverlayHidden)
        XCTAssertTrue(EditorCanvasMode.browse.allowsChordObjectEditing)
        XCTAssertTrue(EditorCanvasMode.browse.requiresChordSelectionBeforeObjectActions)
        XCTAssertFalse(EditorCanvasMode.browse.drawsAllChordObjectEditBoxes)
        XCTAssertFalse(EditorCanvasMode.browse.drawsAllChordObjectEditControls)
    }

    func testBrowseEditModeSupportsSelectedMeasureResizeWithoutActiveToolControls() {
        let policy = LeadSheetInteractionModeStatePolicy.resolve(for: .browse)

        XCTAssertTrue(policy.measureResizePanEnabled)
        XCTAssertFalse(policy.clearsMeasureResizeDrag)
        XCTAssertTrue(EditorCanvasMode.browse.showsMeasureResizeHandles)
        XCTAssertFalse(EditorCanvasMode.browse.showsActiveToolControls)
    }

    func testBrowseEditModeRoutesHeaderTapsToHeaderAuthoring() {
        let chart = Chart.blank(title: "Header Tap", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1200)
        )
        let headerPoint = CGPoint(
            x: layout.header.handwrittenFrame.midX,
            y: layout.header.handwrittenFrame.midY
        )
        let measurePoint = CGPoint(
            x: layout.systems[0].measures[0].frame.midX,
            y: layout.systems[0].measures[0].frame.midY
        )

        XCTAssertTrue(EditorCanvasMode.browse.allowsHeaderAuthoringSelection)
        XCTAssertFalse(EditorCanvasMode.measureEdit.allowsHeaderAuthoringSelection)
        XCTAssertFalse(EditorCanvasMode.headerEntry.allowsHeaderAuthoringSelection)
        XCTAssertTrue(
            LeadSheetCanvasInteractionTargeting.headerAuthoringContains(headerPoint, in: layout)
        )
        XCTAssertFalse(
            LeadSheetCanvasInteractionTargeting.headerAuthoringContains(measurePoint, in: layout)
        )
    }

    func testOnlyInkModesRestrictPageScrollToOutsideMargins() {
        XCTAssertFalse(EditorCanvasMode.browse.restrictsPageScrollToOutsideMargins)
        XCTAssertFalse(EditorCanvasMode.measureEdit.restrictsPageScrollToOutsideMargins)
        XCTAssertFalse(EditorCanvasMode.repeatEdit.restrictsPageScrollToOutsideMargins)
        XCTAssertFalse(EditorCanvasMode.timeSignatureEdit.restrictsPageScrollToOutsideMargins)
        XCTAssertFalse(EditorCanvasMode.rhythmicNotationEdit.restrictsPageScrollToOutsideMargins)
        XCTAssertTrue(EditorCanvasMode.headerEntry.restrictsPageScrollToOutsideMargins)
        XCTAssertTrue(EditorCanvasMode.chordEntry.restrictsPageScrollToOutsideMargins)
        XCTAssertTrue(EditorCanvasMode.noteEdit.restrictsPageScrollToOutsideMargins)
        XCTAssertTrue(EditorCanvasMode.freeHand.restrictsPageScrollToOutsideMargins)
    }

    func testInkInputCoalescingUsesOneInternalCadence() {
        XCTAssertEqual(
            LeadSheetInkSchedulingCoordinator.inputCoalescingDelay,
            0.017,
            accuracy: 0.001
        )
    }

    func testPassiveInkPersistenceDelayAdaptsToDensePages() {
        let pageScope = LeadSheetActiveInkScope.page(
            frame: CGRect(x: 0, y: 0, width: 640, height: 1_040)
        )
        let sparseDelay = LeadSheetPassiveInkPersistencePolicy.idleDelay(
            for: pageScope,
            strokeCount: 24
        )
        let denseDelay = LeadSheetPassiveInkPersistencePolicy.idleDelay(
            for: pageScope,
            strokeCount: 96
        )
        let cappedDelay = LeadSheetPassiveInkPersistencePolicy.idleDelay(
            for: pageScope,
            strokeCount: 1_000
        )

        XCTAssertEqual(sparseDelay, LeadSheetPassiveInkPersistencePolicy.defaultIdleDelay, accuracy: 0.001)
        XCTAssertGreaterThan(denseDelay, sparseDelay)
        XCTAssertEqual(cappedDelay, LeadSheetPassiveInkPersistencePolicy.maximumIdleDelay, accuracy: 0.001)
    }

    func testInkToolSymbolStaysStableWhenActive() {
        XCTAssertEqual(EditorCanvasMode.freeHand.freeHandTabSymbol, "pencil.and.scribble")
    }

    func testActiveToolControlsAreShownOutsideBrowseMode() {
        XCTAssertFalse(EditorCanvasMode.browse.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.measureEdit.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.repeatEdit.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.timeSignatureEdit.showsActiveToolControls)
        XCTAssertFalse(EditorCanvasMode.rhythmicNotationEdit.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.headerEntry.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.chordEntry.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.noteEdit.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.freeHand.showsActiveToolControls)
        XCTAssertTrue(EditorCanvasMode.textEdit.showsActiveToolControls)
    }

    func testActiveToolMetadataMatchesPrimaryEditorModes() {
        XCTAssertEqual(EditorCanvasMode.browse.activeToolTitle, "Select")
        XCTAssertEqual(EditorCanvasMode.measureEdit.activeToolTitle, "Measures")
        XCTAssertEqual(EditorCanvasMode.repeatEdit.activeToolTitle, "Repeats")
        XCTAssertEqual(EditorCanvasMode.timeSignatureEdit.activeToolTitle, "Time Signature")
        XCTAssertEqual(EditorCanvasMode.rhythmicNotationEdit.activeToolTitle, "Rhythm")
        XCTAssertEqual(EditorCanvasMode.headerEntry.activeToolTitle, "Header")
        XCTAssertEqual(EditorCanvasMode.chordEntry.activeToolTitle, "Write & Render")
        XCTAssertEqual(EditorCanvasMode.freeHand.activeToolTitle, "Free Ink")
        XCTAssertEqual(EditorCanvasMode.textEdit.activeToolTitle, "Text")
    }

    func testWritingToolNamesExplainTheirPurposeWithoutChangingInputRoutingOrTelemetry() {
        for style in ChartLayoutStyle.allCases {
            for manual in [false, true] {
                let guidance = EditorCanvasMode.chordEntry.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual)
                XCTAssertEqual(guidance.steps.count, 2,
                    "Writing starts with a short sequence instead of a paragraph of constraints")
                XCTAssertTrue(guidance.steps[0].contains("Apple Pencil"))
                XCTAssertTrue(guidance.steps[0].contains("highlighted lane"))
                XCTAssertEqual(guidance.context, manual ? "Rendering: Manual" : "Rendering: Automatic")
                if manual {
                    XCTAssertTrue(guidance.steps[1].contains("previews"))
                    XCTAssertTrue(guidance.steps[1].contains("Tap Render for ready ink"))
                    XCTAssertTrue(guidance.steps[1].contains("Review & Render"))
                } else {
                    XCTAssertTrue(guidance.steps[1].contains("Chords render as you write"))
                    XCTAssertTrue(guidance.steps[1].contains("Pause for the last chord"))
                    XCTAssertTrue(guidance.steps[1].contains("follow any review prompts"))
                }
                XCTAssertFalse(guidance.accessibilitySummary.contains("note crosses"),
                    "Barline restrictions belong in local help, after the immediate writing action")
                let reference = guidance.referenceText
                XCTAssertEqual(EditorCanvasMode.chordEntry.activeToolInstruction(
                    layoutStyle: style, manualRenderWithPreview: manual), reference)
                XCTAssertTrue(reference.contains("Use Repeats for measure repeats or ranges."))
                XCTAssertTrue(reference.contains("chord-repeat symbols (%)"))
                XCTAssertTrue(reference.contains("Drawn bar-and-dot repeat signs are not recognized."))
                XCTAssertFalse(reference.contains("stacked dots beside the middle"))
                XCTAssertFalse(reference.contains("Right dots start; left dots end."))
                XCTAssertTrue(reference.contains("Finish any handwriting left in the lane."))
                if style == .rhythmSectionSheet {
                    XCTAssertTrue(reference.contains("Draw a barline at a beat"))
                    XCTAssertTrue(reference.contains("If a note crosses the split, erase the barline and try again between notes."))
                    XCTAssertTrue(reference.contains("Use Measures to edit existing measures."))
                }
                if style == .simpleChordSheet || style == .rhythmSectionSheet {
                    XCTAssertTrue(reference.contains("beat 1"))
                }
            }
        }
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let freeInk = EditorCanvasMode.freeHand.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertEqual(freeInk.title, "Write notes and reminders on the page")
            XCTAssertTrue(freeInk.steps[0].contains("Staff notes stay handwritten"))
            XCTAssertTrue(freeInk.accessibilitySummary.contains("fermata (arch over a dot)"),
                "The quick Free Ink explainer must show the supported drawn symbols")
            XCTAssertTrue(freeInk.accessibilitySummary.contains("accent (>)"))
            XCTAssertTrue(freeInk.referenceText.contains("pause to convert"))
            XCTAssertEqual(freeInk.referenceText.contains("marcato"), style == .rhythmSectionSheet)
            let withoutMarks = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let withMarks = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false, hasFreeInkArticulations: true)
            XCTAssertTrue(withoutMarks.referenceText.contains("To merge two measures, tap the single barline between them"))
            XCTAssertTrue(withoutMarks.referenceText.contains("To change a double barline to a single barline, tap it and choose Make Single or the red X."))
            XCTAssertFalse(withoutMarks.referenceText.contains("Tap a converted mark"))
            XCTAssertTrue(withMarks.referenceText.contains("Tap a converted mark, then drag to move it."))
            XCTAssertTrue(withMarks.referenceText.contains("To attach the mark, lift the Pencil when the line appears."))
            XCTAssertTrue(withMarks.referenceText.contains("Tap its red X to delete."))
        }
        XCTAssertTrue(EditorCanvasMode.chordEntry.allowsChordInkEditing)
        XCTAssertFalse(EditorCanvasMode.chordEntry.allowsPageInkEditing)
        XCTAssertTrue(EditorCanvasMode.freeHand.allowsPageInkEditing)
        XCTAssertFalse(EditorCanvasMode.freeHand.allowsChordInkEditing)
        XCTAssertEqual(EditorCanvasMode.chordEntry.telemetryValue, "chord_entry")
        XCTAssertEqual(EditorCanvasMode.freeHand.telemetryValue, "free_hand")
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .chordEntry), .chords)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .freeHand), .ink)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryControlCount, 5)
    }

    func testScrollMarginPolicyBlocksPaperGesturesOnlyWhenRestricted() {
        let paperFrame = CGRect(x: 100, y: 80, width: 300, height: 420)

        XCTAssertTrue(
            LeadSheetScrollMarginPolicy.allowsPageScrollStart(
                at: CGPoint(x: 180, y: 140),
                paperFrame: paperFrame,
                restrictsToOutsideMargins: false
            )
        )
        XCTAssertFalse(
            LeadSheetScrollMarginPolicy.allowsPageScrollStart(
                at: CGPoint(x: 180, y: 140),
                paperFrame: paperFrame,
                restrictsToOutsideMargins: true
            )
        )
        XCTAssertTrue(
            LeadSheetScrollMarginPolicy.allowsPageScrollStart(
                at: CGPoint(x: 70, y: 140),
                paperFrame: paperFrame,
                restrictsToOutsideMargins: true
            )
        )
        XCTAssertFalse(
            LeadSheetScrollMarginPolicy.allowsPageScrollStart(
                at: CGPoint(x: paperFrame.minX - LeadSheetScrollMarginPolicy.paperHitSlop / 2, y: 140),
                paperFrame: paperFrame,
                restrictsToOutsideMargins: true
            )
        )
    }

    func testScrollMarginPolicyExposesVisibleDragAreaFramesOutsidePaper() {
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 600)
        let paperFrame = CGRect(x: 100, y: 80, width: 300, height: 420)

        let dragAreaFrames = LeadSheetScrollMarginPolicy.dragAreaFrames(
            in: bounds,
            paperFrame: paperFrame
        )

        XCTAssertTrue(dragAreaFrames.contains { $0.contains(CGPoint(x: 40, y: 300)) })
        XCTAssertTrue(dragAreaFrames.contains { $0.contains(CGPoint(x: 460, y: 300)) })
        XCTAssertTrue(dragAreaFrames.contains { $0.contains(CGPoint(x: 250, y: 40)) })
        XCTAssertTrue(dragAreaFrames.contains { $0.contains(CGPoint(x: 250, y: 560)) })
        XCTAssertFalse(dragAreaFrames.contains { $0.contains(CGPoint(x: 250, y: 300)) })
        XCTAssertFalse(dragAreaFrames.contains { $0.intersects(paperFrame) })
    }

    func testRenderedObjectMoveDoesNotRecognizeSimultaneouslyWithParentScroll() {
        XCTAssertFalse(
            LeadSheetRenderedObjectMoveScrollLockPolicy.allowsSimultaneousRecognition(
                involvesRenderedObjectMove: true,
                involvesParentScroll: true
            )
        )
        XCTAssertTrue(
            LeadSheetRenderedObjectMoveScrollLockPolicy.allowsSimultaneousRecognition(
                involvesRenderedObjectMove: true,
                involvesParentScroll: false
            )
        )
        XCTAssertTrue(
            LeadSheetRenderedObjectMoveScrollLockPolicy.allowsSimultaneousRecognition(
                involvesRenderedObjectMove: false,
                involvesParentScroll: true
            )
        )
    }

    func testMeasureResizePreviewPolicyComputesRightEdgeWidth() {
        XCTAssertEqual(
            LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                initialWidth: 180,
                edge: .right,
                translationX: 32
            ),
            212
        )
    }

    func testMeasureResizePreviewPolicyComputesLeftEdgeWidth() {
        XCTAssertEqual(
            LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                initialWidth: 180,
                edge: .left,
                translationX: -32
            ),
            212
        )
        XCTAssertEqual(
            LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                initialWidth: 180,
                edge: .left,
                translationX: 32
            ),
            148
        )
    }

    func testMeasureResizePreviewPolicyClampsModelWidth() {
        XCTAssertEqual(
            LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                initialWidth: 120,
                edge: .right,
                translationX: -200
            ),
            Measure.minimumManualLayoutWidth
        )
        XCTAssertEqual(
            LeadSheetMeasureResizePreviewPolicy.proposedModelWidth(
                initialWidth: 200,
                edge: .right,
                translationX: 1_200
            ),
            Measure.maximumManualLayoutWidth
        )
    }

    func testMeasureResizePreviewPolicyKeepsLeftEdgeStableForRightResize() {
        let initialFrame = CGRect(x: 100, y: 20, width: 180, height: 44)
        let previewFrame = LeadSheetMeasureResizePreviewPolicy.previewFrame(
            initialFrame: initialFrame,
            edge: .right,
            translationX: 40
        )

        XCTAssertEqual(previewFrame.minX, 100)
        XCTAssertEqual(previewFrame.width, 220)
    }

    func testMeasureResizePreviewPolicyKeepsRightEdgeStableForLeftResize() {
        let initialFrame = CGRect(x: 100, y: 20, width: 180, height: 44)
        let previewFrame = LeadSheetMeasureResizePreviewPolicy.previewFrame(
            initialFrame: initialFrame,
            edge: .left,
            translationX: -40
        )

        XCTAssertEqual(previewFrame.maxX, initialFrame.maxX)
        XCTAssertEqual(previewFrame.minX, 60)
        XCTAssertEqual(previewFrame.width, 220)
    }

    func testMeasureResizeTransactionBalancesRightEdgeWithNearestNeighbor() throws {
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()
        let transaction = try XCTUnwrap(
            LeadSheetMeasureResizeTransaction(
                selectedMeasureID: firstID,
                edge: .right,
                rowMeasures: [
                    measureResizeSnapshot(firstID, x: 100, width: 180),
                    measureResizeSnapshot(secondID, x: 280, width: 180),
                    measureResizeSnapshot(thirdID, x: 460, width: 180)
                ],
                displayedToManualWidthScale: 1
            )
        )

        let preview = transaction.preview(for: 40)

        XCTAssertEqual(preview.frame(for: firstID)?.minX, 100)
        XCTAssertEqual(preview.frame(for: firstID)?.width, 220)
        XCTAssertEqual(preview.frame(for: secondID)?.minX, 320)
        XCTAssertEqual(preview.frame(for: secondID)?.width, 140)
        XCTAssertEqual(preview.frame(for: thirdID)?.minX, 460)
        XCTAssertEqual(preview.frame(for: thirdID)?.width, 180)
        XCTAssertEqual(preview.affectedMeasureIDs, [firstID, secondID])
        XCTAssertEqual(preview.committedManualWidths[firstID], 220)
        XCTAssertEqual(preview.committedManualWidths[secondID], 140)
        XCTAssertNil(preview.committedManualWidths[thirdID])
    }

    func testMeasureResizeTransactionKeepsGuidesAvailableWithoutSnappingAtDragStart() throws {
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()
        let transaction = try XCTUnwrap(
            LeadSheetMeasureResizeTransaction(
                selectedMeasureID: firstID,
                edge: .right,
                rowMeasures: [
                    measureResizeSnapshot(firstID, x: 100, width: 180),
                    measureResizeSnapshot(secondID, x: 280, width: 180),
                    measureResizeSnapshot(thirdID, x: 460, width: 180)
                ],
                displayedToManualWidthScale: 1
            )
        )

        let alignedPreview = transaction.preview(for: 0)
        let unalignedPreview = transaction.preview(for: 40)

        XCTAssertEqual(alignedPreview.evenDivisionGuideXs.count, 2)
        XCTAssertEqual(alignedPreview.evenDivisionGuideXs[0], 280)
        XCTAssertEqual(alignedPreview.evenDivisionGuideXs[1], 460)
        XCTAssertNil(alignedPreview.activeEvenDivisionGuideX)
        XCTAssertEqual(alignedPreview.affectedMeasureIDs, [firstID, secondID])
        XCTAssertNil(alignedPreview.committedManualWidths[thirdID])
        XCTAssertNil(unalignedPreview.activeEvenDivisionGuideX)
        XCTAssertEqual(unalignedPreview.committedManualWidths[firstID], 220)
        XCTAssertEqual(unalignedPreview.committedManualWidths[secondID], 140)
    }

    func testMeasureResizeTransactionAllowsFractionalPairEditsStartingAtEvenBoundary() throws {
        let ids = (0..<4).map { _ in UUID() }
        let snapshots = ids.enumerated().map { index, id in
            measureResizeSnapshot(id, x: 100 + CGFloat(index) * 180, width: 180)
        }
        for edge in [ActiveMeasureResizeDrag.Edge.left, .right] {
            let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                selectedMeasureID: edge == .right ? ids[0] : ids[1],
                edge: edge,
                rowMeasures: snapshots,
                displayedToManualWidthScale: 1.25
            ))
            for delta in [CGFloat(-1.25), -0.2, 0, 0.2, 1.25] {
                let preview = transaction.preview(for: delta)
                XCTAssertNil(preview.activeEvenDivisionGuideX)
                XCTAssertEqual(preview.affectedMeasureIDs, [ids[0], ids[1]])
                XCTAssertEqual(try XCTUnwrap(preview.frame(for: ids[0])).width, 180 + delta, accuracy: 0.0001)
                XCTAssertEqual(try XCTUnwrap(preview.frame(for: ids[1])).width, 180 - delta, accuracy: 0.0001)
                XCTAssertEqual(try XCTUnwrap(preview.committedManualWidths[ids[0]]), (180 + delta) * 1.25, accuracy: 0.0001)
                XCTAssertEqual(try XCTUnwrap(preview.committedManualWidths[ids[1]]), (180 - delta) * 1.25, accuracy: 0.0001)
                for untouchedIndex in 2..<4 {
                    XCTAssertEqual(preview.frame(for: ids[untouchedIndex]), snapshots[untouchedIndex].frame)
                    XCTAssertNil(preview.committedManualWidths[ids[untouchedIndex]])
                }
            }
        }
    }

    func testMeasureResizeTransactionAllowsFineTuningNearEvenBoundaryWithoutStickyZone() throws {
        let ids = (0..<3).map { _ in UUID() }
        let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
            selectedMeasureID: ids[0],
            edge: .right,
            rowMeasures: [
                measureResizeSnapshot(ids[0], x: 100, width: 183),
                measureResizeSnapshot(ids[1], x: 283, width: 177),
                measureResizeSnapshot(ids[2], x: 460, width: 180)
            ],
            displayedToManualWidthScale: 1
        ))
        for delta in [CGFloat(-4), -3, -1, 0, 1] {
            let preview = transaction.preview(for: delta)
            XCTAssertNil(preview.activeEvenDivisionGuideX)
            XCTAssertEqual(try XCTUnwrap(preview.frame(for: ids[0])).width, 183 + delta, accuracy: 0.0001)
            XCTAssertEqual(try XCTUnwrap(preview.frame(for: ids[1])).width, 177 - delta, accuracy: 0.0001)
            XCTAssertEqual(preview.frame(for: ids[2]), transaction.rowMeasures[2].frame)
        }
    }

    func testMeasureResizeEvenSnapRequiresDeliberateApproachAndHasNarrowScreenPointTolerance() throws {
        let ids = (0..<3).map { _ in UUID() }
        let snapshots = [
            measureResizeSnapshot(ids[0], x: 100, width: 200),
            measureResizeSnapshot(ids[1], x: 300, width: 160),
            measureResizeSnapshot(ids[2], x: 460, width: 180)
        ]
        let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
            selectedMeasureID: ids[0],
            edge: .right,
            rowMeasures: snapshots,
            displayedToManualWidthScale: 1,
            screenPointsPerDisplayedPoint: 2
        ))
        XCTAssertNil(transaction.preview(for: 0).activeEvenDivisionGuideX)
        XCTAssertNil(transaction.preview(for: 5).activeEvenDivisionGuideX)
        XCTAssertNil(transaction.preview(for: -18.75).activeEvenDivisionGuideX)
        XCTAssertEqual(transaction.preview(for: -19.25).activeEvenDivisionGuideX, 280)
        XCTAssertEqual(transaction.preview(for: -20.75).activeEvenDivisionGuideX, 280)
        XCTAssertNil(transaction.preview(for: -21.25).activeEvenDivisionGuideX)

        let snapped = transaction.preview(for: -20)
        XCTAssertEqual(snapped.affectedMeasureIDs, ids)
        XCTAssertTrue(ids.allSatisfy { snapped.frame(for: $0)?.width == 180 })
    }

    func testMeasureResizeCommitThresholdPreservesSubPointAdjustmentsWhileIgnoringNoDrag() {
        XCTAssertFalse(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(0))
        XCTAssertFalse(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(0.05))
        XCTAssertTrue(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(0.2))
        XCTAssertTrue(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(-0.2))
        XCTAssertTrue(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(0.06, screenPointsPerDisplayedPoint: 2))
        XCTAssertFalse(LeadSheetMeasureResizePreviewPolicy.hasMeaningfulTranslation(0.1, screenPointsPerDisplayedPoint: 0.5))
    }

    func testMeasureResizeFractionalPairCommitRendersWithoutMovingUntouchedBarsInBothStyles() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for delta in [CGFloat(-1.25), -0.2, 0.2, 1.25] {
                var chart = Chart.blank(title: "Precise Resize", measureCount: 4, layoutStyle: style)
                // Store exact equal widths so Rhythm has a full four-bar row
                // and exercises exiting persistent Equal Row intent.
                for measure in chart.measures {
                    _ = chart.setMeasureManualLayoutWidth(140, for: measure.id)
                }
                let pageSize = CGSize(width: 900, height: 1400)
                let before = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
                let row = try XCTUnwrap(before.systems.first)
                XCTAssertEqual(row.measures.count, 4)
                let snapshots = row.measures.compactMap { measure -> LeadSheetMeasureResizeMeasureSnapshot? in
                    guard let id = measure.sourceMeasureID else { return nil }
                    return LeadSheetMeasureResizeMeasureSnapshot(
                        measureID: id,
                        frame: LeadSheetMeasureResizeGeometry.editableMeasureLayout(measure, layoutStyle: style).frame
                    )
                }
                let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
                    selectedMeasureID: snapshots[0].measureID,
                    edge: .right,
                    rowMeasures: snapshots,
                    displayedToManualWidthScale: LeadSheetMeasureResizeGeometry.displayedToManualWidthScale(
                        rowMeasures: snapshots,
                        chart: chart,
                        maxSystemWidth: before.paperFrame(for: row).width - 68
                    ),
                    baselineCommitManualWidths: LeadSheetMeasureResizeGeometry.baselineManualWidthsForPrecisionEdit(
                        rowMeasures: snapshots,
                        chart: chart
                    )
                ))
                let preview = transaction.preview(for: delta)
                let originalMeasures = chart.measures
                XCTAssertNil(preview.activeEvenDivisionGuideX)
                for (id, width) in preview.committedManualWidths {
                    _ = chart.setMeasureManualLayoutWidth(width, for: id)
                }
                let restored = try JSONDecoder().decode(Chart.self, from: JSONEncoder().encode(chart))
                let after = LeadSheetPageLayoutEngine.pageLayout(for: restored, pageSize: pageSize)
                let afterRow = try XCTUnwrap(after.systems.first)
                XCTAssertEqual(afterRow.measures.compactMap(\.sourceMeasureID), snapshots.map(\.measureID))
                for index in snapshots.indices {
                    let rendered = LeadSheetMeasureResizeGeometry.editableMeasureLayout(afterRow.measures[index], layoutStyle: style).frame
                    let expected = try XCTUnwrap(preview.frame(for: snapshots[index].measureID))
                    XCTAssertEqual(rendered.minX, expected.minX, accuracy: 0.001, "\(style) bar \(index) should commit where it previewed")
                    XCTAssertEqual(rendered.width, expected.width, accuracy: 0.001, "\(style) bar \(index) should preserve its exact fractional width")
                    if index >= 2 {
                        var expectedSource = originalMeasures[index]
                        if style == .rhythmSectionSheet {
                            expectedSource.manualLayoutWidth = Double(snapshots[index].frame.width)
                        }
                        XCTAssertEqual(restored.measures[index], expectedSource)
                    }
                }
            }
        }
    }

    func testSimpleMeasureResizeUsesEffectiveScaleForAlreadyCompressedImplicitRow() throws {
        var chart = Chart.blank(title: "Packed Resize", measureCount: 6, layoutStyle: .simpleChordSheet)
        let pageSize = CGSize(width: 900, height: 1400)
        let before = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let row = try XCTUnwrap(before.systems.first)
        XCTAssertEqual(row.measures.count, 6)
        let snapshots = row.measures.compactMap { measure -> LeadSheetMeasureResizeMeasureSnapshot? in
            guard let id = measure.sourceMeasureID else { return nil }
            return LeadSheetMeasureResizeMeasureSnapshot(measureID: id, frame: measure.frame)
        }
        let scale = LeadSheetMeasureResizeGeometry.displayedToManualWidthScale(
            rowMeasures: snapshots,
            chart: chart,
            maxSystemWidth: before.paperFrame(for: row).width - 68
        )
        let standardScale = LeadSheetPageLayoutEngine.simpleChordSheetManualLayoutWidthScale(
            chart: chart,
            maxSystemWidth: before.paperFrame(for: row).width - 68
        )
        XCTAssertGreaterThan(scale, standardScale)
        let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
            selectedMeasureID: snapshots[0].measureID,
            edge: .right,
            rowMeasures: snapshots,
            displayedToManualWidthScale: scale
        ))
        let preview = transaction.preview(for: 1.25)
        for (id, width) in preview.committedManualWidths {
            _ = chart.setMeasureManualLayoutWidth(width, for: id)
        }
        let after = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let afterRow = try XCTUnwrap(after.systems.first)
        XCTAssertEqual(afterRow.measures.count, 6)
        for index in snapshots.indices {
            let expected = try XCTUnwrap(preview.frame(for: snapshots[index].measureID))
            XCTAssertEqual(afterRow.measures[index].frame.minX, expected.minX, accuracy: 0.001)
            XCTAssertEqual(afterRow.measures[index].frame.width, expected.width, accuracy: 0.001)
            if index >= 2 {
                XCTAssertNil(chart.measures[index].manualLayoutWidth)
            }
        }
    }

    func testRhythmMeasureResizeUsesModelScaleForBodiesCompressedBelowDisplayedMinimum() throws {
        var chart = Chart.blank(title: "Compressed Rhythm Resize", key: .cFlatMajor, measureCount: 5, layoutStyle: .rhythmSectionSheet)
        for measure in chart.measures {
            _ = chart.setMeasureManualLayoutWidth(100, for: measure.id)
        }
        let pageSize = CGSize(width: 720, height: 1400)
        let before = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let row = try XCTUnwrap(before.systems.first)
        XCTAssertEqual(row.measures.count, 5)
        let snapshots = row.measures.compactMap { measure -> LeadSheetMeasureResizeMeasureSnapshot? in
            guard let id = measure.sourceMeasureID else { return nil }
            return LeadSheetMeasureResizeMeasureSnapshot(
                measureID: id,
                frame: LeadSheetMeasureResizeGeometry.editableMeasureLayout(measure, layoutStyle: chart.layoutStyle).frame
            )
        }
        XCTAssertLessThan(snapshots[0].frame.width, Measure.minimumManualLayoutWidth)
        let scale = LeadSheetMeasureResizeGeometry.displayedToManualWidthScale(
            rowMeasures: snapshots,
            chart: chart,
            maxSystemWidth: before.paperFrame(for: row).width - 68
        )
        XCTAssertGreaterThan(scale, 1)
        let baselineWidths = LeadSheetMeasureResizeGeometry.baselineManualWidthsForPrecisionEdit(
            rowMeasures: snapshots,
            chart: chart,
            displayedToManualWidthScale: scale
        )
        XCTAssertEqual(try XCTUnwrap(baselineWidths[snapshots[0].measureID]), 100, accuracy: 0.001)
        let transaction = try XCTUnwrap(LeadSheetMeasureResizeTransaction(
            selectedMeasureID: snapshots[0].measureID,
            edge: .right,
            rowMeasures: snapshots,
            displayedToManualWidthScale: scale,
            baselineCommitManualWidths: baselineWidths
        ))
        let preview = transaction.preview(for: 0.2)
        for (id, width) in preview.committedManualWidths {
            XCTAssertGreaterThanOrEqual(width, Measure.minimumManualLayoutWidth)
            _ = chart.setMeasureManualLayoutWidth(width, for: id)
        }
        let after = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let afterRow = try XCTUnwrap(after.systems.first)
        XCTAssertEqual(afterRow.measures.compactMap(\.sourceMeasureID), snapshots.map(\.measureID))
        for index in snapshots.indices {
            let rendered = LeadSheetMeasureResizeGeometry.editableMeasureLayout(afterRow.measures[index], layoutStyle: chart.layoutStyle).frame
            let expected = try XCTUnwrap(preview.frame(for: snapshots[index].measureID))
            XCTAssertEqual(rendered.minX, expected.minX, accuracy: 0.001)
            XCTAssertEqual(rendered.width, expected.width, accuracy: 0.001)
        }
    }

    func testMeasureResizeTransactionEvenDivisionGuideEqualizesWholeRow() throws {
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()
        let transaction = try XCTUnwrap(
            LeadSheetMeasureResizeTransaction(
                selectedMeasureID: firstID,
                edge: .right,
                rowMeasures: [
                    measureResizeSnapshot(firstID, x: 100, width: 240),
                    measureResizeSnapshot(secondID, x: 340, width: 120),
                    measureResizeSnapshot(thirdID, x: 460, width: 240)
                ],
                displayedToManualWidthScale: 1,
                evenDivisionCommitManualWidths: [
                    firstID: 501,
                    secondID: 502,
                    thirdID: 490
                ]
            )
        )

        let preview = transaction.preview(for: -40)

        XCTAssertEqual(preview.activeEvenDivisionGuideX, 300)
        XCTAssertEqual(preview.affectedMeasureIDs, [firstID, secondID, thirdID])
        XCTAssertEqual(preview.frame(for: firstID)?.minX, 100)
        XCTAssertEqual(preview.frame(for: firstID)?.width, 200)
        XCTAssertEqual(preview.frame(for: secondID)?.minX, 300)
        XCTAssertEqual(preview.frame(for: secondID)?.width, 200)
        XCTAssertEqual(preview.frame(for: thirdID)?.minX, 500)
        XCTAssertEqual(preview.frame(for: thirdID)?.width, 200)
        XCTAssertEqual(preview.committedManualWidths[firstID], 501)
        XCTAssertEqual(preview.committedManualWidths[secondID], 502)
        XCTAssertEqual(preview.committedManualWidths[thirdID], 490)
    }

    func testMeasureResizeTransactionBalancesLeftEdgeWithNearestNeighbor() throws {
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()
        let transaction = try XCTUnwrap(
            LeadSheetMeasureResizeTransaction(
                selectedMeasureID: secondID,
                edge: .left,
                rowMeasures: [
                    measureResizeSnapshot(firstID, x: 100, width: 180),
                    measureResizeSnapshot(secondID, x: 280, width: 180),
                    measureResizeSnapshot(thirdID, x: 460, width: 180)
                ],
                displayedToManualWidthScale: 1
            )
        )

        let preview = transaction.preview(for: -30)

        XCTAssertEqual(preview.frame(for: firstID)?.minX, 100)
        XCTAssertEqual(preview.frame(for: firstID)?.width, 150)
        XCTAssertEqual(preview.frame(for: secondID)?.minX, 250)
        XCTAssertEqual(preview.frame(for: secondID)?.width, 210)
        XCTAssertEqual(preview.frame(for: thirdID)?.minX, 460)
        XCTAssertEqual(preview.frame(for: thirdID)?.width, 180)
        XCTAssertEqual(preview.affectedMeasureIDs, [firstID, secondID])
        XCTAssertEqual(preview.committedManualWidths[firstID], 150)
        XCTAssertEqual(preview.committedManualWidths[secondID], 210)
        XCTAssertNil(preview.committedManualWidths[thirdID])
    }

    func testMeasureResizeTransactionClampsBeforeNeighborCollapses() throws {
        let firstID = UUID()
        let secondID = UUID()
        let transaction = try XCTUnwrap(
            LeadSheetMeasureResizeTransaction(
                selectedMeasureID: firstID,
                edge: .right,
                rowMeasures: [
                    measureResizeSnapshot(firstID, x: 100, width: 180),
                    measureResizeSnapshot(secondID, x: 280, width: 110)
                ],
                displayedToManualWidthScale: 1
            )
        )

        let preview = transaction.preview(for: 90)

        XCTAssertEqual(preview.frame(for: firstID)?.width, 194)
        XCTAssertEqual(preview.frame(for: secondID)?.minX, 294)
        XCTAssertEqual(preview.frame(for: secondID)?.width, Measure.minimumManualLayoutWidth)
        XCTAssertEqual(preview.committedManualWidths[firstID], 194)
        XCTAssertEqual(preview.committedManualWidths[secondID], Measure.minimumManualLayoutWidth)
    }

    func testInkCanvasSyncPolicyPreservesDirtyChordInkFromStaleModelReload() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .chords(
                    frame: CGRect(x: 0, y: 0, width: 100, height: 40),
                    inputFrames: [CGRect(x: 0, y: 0, width: 100, height: 40)]
                ),
                interactionMode: .chordEntry,
                sessionState: dirtyInkSessionState(.chord),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
    }

    func testInkCanvasSyncPolicyPersistsOutgoingFreehandInkWhenEnteringEditInkScope() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPersistOutgoingCanvas(
                previousActiveInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                nextActiveInkScope: .noteSelection(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotPersistOutgoingCanvasWhenScopeIdentityIsUnchanged() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPersistOutgoingCanvas(
                previousActiveInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                nextActiveInkScope: .page(frame: CGRect(x: 4, y: 4, width: 320, height: 480))
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotPersistTemporaryNoteSelectionInkWhenChangingScopes() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPersistOutgoingCanvas(
                previousActiveInkScope: .noteSelection(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                nextActiveInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            )
        )
    }

    func testInkCanvasSyncPolicyPreservesDirtyFreehandInkBeforeDataComparison() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveDirtyActiveCanvas(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                interactionMode: .freeHand,
                sessionState: dirtyInkSessionState(.passive)
            )
        )
    }

    func testInkCanvasSyncPolicyPreservesDirtyHeaderInkBeforeDataComparison() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveDirtyActiveCanvas(
                activeInkScope: .header(frame: CGRect(x: 0, y: 0, width: 320, height: 80)),
                interactionMode: .headerEntry,
                sessionState: dirtyInkSessionState(.passive)
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotPreserveDirtyCanvasBeforeDataComparisonAfterScopeSwitch() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveDirtyActiveCanvas(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                interactionMode: .freeHand,
                sessionState: dirtyInkSessionState(.passive),
                didSwitchInkScope: true
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotPreserveCleanCanvasBeforeDataComparison() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveDirtyActiveCanvas(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                interactionMode: .freeHand,
                sessionState: dirtyInkSessionState()
            )
        )
    }

    func testInkCanvasSyncPolicyReprojectsOnlyResidentDrawingForTargetScope() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldReprojectActiveCanvas(
                currentScopeIdentity: .page,
                targetScopeIdentity: .page,
                shouldPreserveDirtyActiveCanvas: false
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldReprojectActiveCanvas(
                currentScopeIdentity: nil,
                targetScopeIdentity: .chords,
                shouldPreserveDirtyActiveCanvas: false
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldReprojectActiveCanvas(
                currentScopeIdentity: .page,
                targetScopeIdentity: .chords,
                shouldPreserveDirtyActiveCanvas: false
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotReprojectDirtyResidentDrawing() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldReprojectActiveCanvas(
                currentScopeIdentity: .page,
                targetScopeIdentity: .page,
                shouldPreserveDirtyActiveCanvas: true
            )
        )
    }

    func testInkCanvasSyncPolicyLoadsFreshOrSwitchedScopeWithoutSerializingStaleCanvas() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldLoadIncomingCanvasDirectly(
                currentScopeIdentity: nil,
                targetScopeIdentity: .chords
            )
        )
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldLoadIncomingCanvasDirectly(
                currentScopeIdentity: .page,
                targetScopeIdentity: .chords
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldLoadIncomingCanvasDirectly(
                currentScopeIdentity: .page,
                targetScopeIdentity: .page
            )
        )
    }

    @MainActor
    func testCanvasKeepsSavedPageInkInPassiveVectorSurfaceAcrossToolSwitches() throws {
        var chart = Chart.blank(
            title: "Passive Page Ink",
            measureCount: 8,
            layoutStyle: .simpleChordSheet
        )
        let pageSize = CGSize(width: 800, height: 1_200)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
        let coordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
            for: layout,
            relativeTo: pageFrame
        )
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        chart.pageHandwrittenNotationData = drawing.dataRepresentation()
        chart.pageHandwrittenNotationCoordinateSpace = coordinateSpace

        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        let inkCanvases = view.subviews.compactMap { $0 as? PKCanvasView }
        XCTAssertEqual(inkCanvases.count, 3)
        let savedHeaderCanvas = inkCanvases[0]
        let savedPageCanvas = inkCanvases[1]
        let authoringCanvas = try XCTUnwrap(inkCanvases.last)

        XCTAssertTrue(
            waitForMainRunLoop {
                !savedPageCanvas.isHidden && savedPageCanvas.drawing.strokes.count == 1
            },
            "Saved page ink should finish its background preparation without blocking chart setup."
        )
        XCTAssertTrue(savedHeaderCanvas.isHidden)
        XCTAssertFalse(savedPageCanvas.isUserInteractionEnabled)
        XCTAssertFalse(savedPageCanvas.isHidden)
        XCTAssertEqual(savedPageCanvas.drawing.strokes.count, 1)
        XCTAssertTrue(authoringCanvas.isHidden)

        view.interactionMode = .freeHand

        XCTAssertTrue(waitForMainRunLoop { !authoringCanvas.isHidden },
            "Responder-affecting availability settles after the editor update returns.")
        XCTAssertTrue(savedPageCanvas.isHidden)
        XCTAssertFalse(authoringCanvas.isHidden)
        XCTAssertEqual(authoringCanvas.drawing.strokes.count, 1)

        view.interactionMode = .browse

        XCTAssertTrue(waitForMainRunLoop { authoringCanvas.isHidden })
        XCTAssertFalse(savedPageCanvas.isHidden)
        XCTAssertEqual(savedPageCanvas.drawing.strokes.count, 1)
        XCTAssertTrue(authoringCanvas.isHidden)
    }

    @MainActor
    func testCanvasKeepsSavedHeaderInkInPassiveVectorSurfaceAcrossToolSwitches() throws {
        var chart = Chart.blank(
            title: "Passive Header Ink",
            measureCount: 8,
            layoutStyle: .rhythmSectionSheet
        )
        chart.headerInputMode = .handwritten
        let pageSize = CGSize(width: 800, height: 1_200)
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
        let headerFrame = layout.header.handwrittenFrame
        let coordinateSpace = LeadSheetPersistentInkCoordinateSpacePolicy.coordinateSpace(
            for: headerFrame
        )
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 20))])
        chart.pageHandwrittenHeaderData = drawing.dataRepresentation()
        chart.pageHandwrittenHeaderCoordinateSpace = coordinateSpace

        let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
        view.chart = chart
        let inkCanvases = view.subviews.compactMap { $0 as? PKCanvasView }
        XCTAssertEqual(inkCanvases.count, 3)
        let savedHeaderCanvas = inkCanvases[0]
        let savedPageCanvas = inkCanvases[1]
        let authoringCanvas = try XCTUnwrap(inkCanvases.last)

        XCTAssertTrue(
            waitForMainRunLoop {
                !savedHeaderCanvas.isHidden && savedHeaderCanvas.drawing.strokes.count == 1
            },
            "Saved header ink should finish its background preparation without blocking chart setup."
        )
        XCTAssertFalse(savedHeaderCanvas.isUserInteractionEnabled)
        XCTAssertFalse(savedHeaderCanvas.isHidden)
        XCTAssertEqual(savedHeaderCanvas.drawing.strokes.count, 1)
        XCTAssertTrue(savedPageCanvas.isHidden)
        XCTAssertTrue(authoringCanvas.isHidden)

        view.interactionMode = .headerEntry

        XCTAssertTrue(waitForMainRunLoop { !authoringCanvas.isHidden },
            "Responder-affecting availability settles after the editor update returns.")
        XCTAssertTrue(savedHeaderCanvas.isHidden)
        XCTAssertFalse(authoringCanvas.isHidden)
        XCTAssertEqual(authoringCanvas.drawing.strokes.count, 1)

        view.interactionMode = .browse

        XCTAssertTrue(waitForMainRunLoop { authoringCanvas.isHidden })
        XCTAssertFalse(savedHeaderCanvas.isHidden)
        XCTAssertEqual(savedHeaderCanvas.drawing.strokes.count, 1)
        XCTAssertTrue(authoringCanvas.isHidden)
    }

    @MainActor
    func testCanvasEnteringChordModeReplacesDenseStalePageCanvasForBothChartStyles() throws {
        for layoutStyle in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(
                title: "Dense Scope Switch",
                measureCount: 32,
                layoutStyle: layoutStyle
            )
            let pageSize = CGSize(width: 800, height: 1_200)
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
            let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
            let pageDrawing = PKDrawing(strokes: (0..<320).map { index in
                let x = CGFloat((index % 20) * 28 + 10)
                let y = CGFloat((index / 20) * 34 + 10)
                return stroke(
                    points: [CGPoint(x: x, y: y), CGPoint(x: x + 12, y: y + 9)],
                    creationDate: Date(timeIntervalSince1970: TimeInterval(4_000 + index))
                )
            })
            let chordDrawing = PKDrawing(strokes: [
                stroke(
                    points: [CGPoint(x: 20, y: 20), CGPoint(x: 42, y: 54)],
                    creationDate: Date(timeIntervalSince1970: 5_000)
                )
            ])
            chart.pageHandwrittenNotationData = pageDrawing.dataRepresentation()
            chart.pageHandwrittenNotationCoordinateSpace =
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                    for: layout,
                    relativeTo: pageFrame
                )
            chart.pageHandwrittenChordData = chordDrawing.dataRepresentation()
            chart.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(
                size: LeadSheetActiveInkScope.chordWritingFrame(for: layout).size
            )

            let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
            view.chart = chart
            let inkCanvases = view.subviews.compactMap { $0 as? PKCanvasView }
            let savedPageCanvas = inkCanvases[1]
            let authoringCanvas = try XCTUnwrap(inkCanvases.last)
            XCTAssertTrue(
                waitForMainRunLoop {
                    savedPageCanvas.drawing.strokes.count == 320
                }
            )

            view.interactionMode = .freeHand
            XCTAssertEqual(authoringCanvas.drawing.strokes.count, 320)
            view.interactionMode = .browse
            XCTAssertEqual(savedPageCanvas.drawing.strokes.count, 320)

            view.interactionMode = .chordEntry
            XCTAssertEqual(authoringCanvas.drawing.strokes.count, 1)
            XCTAssertEqual(
                LeadSheetInkDrawingSnapshot(drawing: authoringCanvas.drawing),
                LeadSheetInkDrawingSnapshot(drawing: chordDrawing)
            )
        }
    }

    @MainActor
    func testDirectDirtyPageToChordSwitchPersistsPendingStrokeBeforeCanvasReuseForBothChartStyles() throws {
        for layoutStyle in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            var chart = Chart.blank(
                title: "Dirty Scope Switch",
                measureCount: 32,
                layoutStyle: layoutStyle
            )
            let pageSize = CGSize(width: 800, height: 1_200)
            let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart, pageSize: pageSize)
            let pageFrame = LeadSheetActiveInkScope.pageWritingFrame(for: layout)
            let originalPageDrawing = PKDrawing(strokes: (0..<24).map { index in
                let x = CGFloat((index % 8) * 36 + 10)
                let y = CGFloat((index / 8) * 42 + 10)
                return stroke(
                    points: [CGPoint(x: x, y: y), CGPoint(x: x + 14, y: y + 11)],
                    creationDate: Date(timeIntervalSince1970: TimeInterval(6_000 + index))
                )
            })
            let pendingStroke = stroke(
                points: [CGPoint(x: 410, y: 280), CGPoint(x: 438, y: 302)],
                creationDate: Date(timeIntervalSince1970: 7_000)
            )
            let expectedPageDrawing = PKDrawing(
                strokes: originalPageDrawing.strokes + [pendingStroke]
            )
            let chordDrawing = PKDrawing(strokes: [
                stroke(
                    points: [CGPoint(x: 20, y: 20), CGPoint(x: 42, y: 54)],
                    creationDate: Date(timeIntervalSince1970: 8_000)
                )
            ])
            chart.pageHandwrittenNotationData = originalPageDrawing.dataRepresentation()
            chart.pageHandwrittenNotationCoordinateSpace =
                LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                    for: layout,
                    relativeTo: pageFrame
                )
            chart.pageHandwrittenChordData = chordDrawing.dataRepresentation()
            chart.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(
                size: LeadSheetActiveInkScope.chordWritingFrame(for: layout).size
            )

            let view = LeadSheetCanvasUIKitView(frame: CGRect(origin: .zero, size: pageSize))
            view.chart = chart
            let authoringCanvas = try XCTUnwrap(
                view.subviews.compactMap { $0 as? PKCanvasView }.last
            )

            view.interactionMode = .freeHand
            XCTAssertEqual(authoringCanvas.drawing.strokes.count, 24)
            authoringCanvas.drawing = expectedPageDrawing
            view.canvasViewDrawingDidChange(authoringCanvas)

            view.interactionMode = .chordEntry

            let persistedPageData = try XCTUnwrap(view.chart.pageHandwrittenNotationData)
            let persistedPageDrawing = try PKDrawing(data: persistedPageData)
            XCTAssertEqual(persistedPageDrawing.strokes.count, 25)
            XCTAssertEqual(
                LeadSheetInkDrawingSnapshot(drawing: persistedPageDrawing),
                LeadSheetInkDrawingSnapshot(drawing: expectedPageDrawing)
            )
            XCTAssertEqual(authoringCanvas.drawing.strokes.count, 1)
            XCTAssertEqual(
                LeadSheetInkDrawingSnapshot(drawing: authoringCanvas.drawing),
                LeadSheetInkDrawingSnapshot(drawing: chordDrawing)
            )
        }
    }

    func testLiveInkNormalizationPolicyNeverNormalizesPassiveCanvas() {
        XCTAssertFalse(
            LeadSheetLiveInkNormalizationPolicy.shouldNormalizeLiveCanvas(
                activeInkRole: .passive,
                sessionState: dirtyInkSessionState()
            )
        )
        XCTAssertFalse(
            LeadSheetLiveInkNormalizationPolicy.shouldNormalizeLiveCanvas(
                activeInkRole: .passive,
                sessionState: dirtyInkSessionState(.passive)
            )
        )
    }

    func testLiveInkNormalizationPolicyOnlyNormalizesCleanSemanticCanvas() {
        XCTAssertTrue(
            LeadSheetLiveInkNormalizationPolicy.shouldNormalizeLiveCanvas(
                activeInkRole: .chord,
                sessionState: dirtyInkSessionState()
            )
        )
        XCTAssertFalse(
            LeadSheetLiveInkNormalizationPolicy.shouldNormalizeLiveCanvas(
                activeInkRole: .chord,
                sessionState: dirtyInkSessionState(.chord)
            )
        )
    }

    func testPendingPersistedInkPolicyAppliesStaleIncomingInk() {
        let pendingErase = LeadSheetPendingPersistedInk(
            drawingData: nil,
            coordinateSpace: nil
        )
        let staleIncomingInk = LeadSheetPendingPersistedInk(
            drawingData: Data([0x01]),
            coordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480)
        )

        XCTAssertTrue(
            LeadSheetPendingPersistedInkPolicy.shouldApplyPendingInk(
                incomingInk: staleIncomingInk,
                pendingInk: pendingErase
            )
        )
        XCTAssertTrue(
            LeadSheetPendingPersistedInkPolicy.shouldRetainPendingInk(
                incomingInk: staleIncomingInk,
                pendingInk: pendingErase
            )
        )
    }

    func testPendingPersistedInkPolicyRetiresWhenParentEchoesPendingInk() {
        let pendingErase = LeadSheetPendingPersistedInk(
            drawingData: nil,
            coordinateSpace: nil
        )

        XCTAssertFalse(
            LeadSheetPendingPersistedInkPolicy.shouldApplyPendingInk(
                incomingInk: pendingErase,
                pendingInk: pendingErase
            )
        )
        XCTAssertFalse(
            LeadSheetPendingPersistedInkPolicy.shouldRetainPendingInk(
                incomingInk: pendingErase,
                pendingInk: pendingErase
            )
        )
    }

    func testPendingPersistedInkPolicyRecordsDirtyPersistedEraseTombstone() {
        XCTAssertTrue(
            LeadSheetPendingPersistedInkPolicy.shouldRecordEraseTombstone(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                drawingData: nil,
                isDirtyAuthoringRole: true
            )
        )
    }

    func testPendingPersistedInkPolicyDoesNotRecordCleanOrTemporaryEraseTombstone() {
        XCTAssertFalse(
            LeadSheetPendingPersistedInkPolicy.shouldRecordEraseTombstone(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                drawingData: nil,
                isDirtyAuthoringRole: false
            )
        )
        XCTAssertFalse(
            LeadSheetPendingPersistedInkPolicy.shouldRecordEraseTombstone(
                activeInkScope: .noteSelection(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                drawingData: nil,
                isDirtyAuthoringRole: true
            )
        )
        XCTAssertFalse(
            LeadSheetPendingPersistedInkPolicy.shouldRecordEraseTombstone(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                drawingData: Data([0x01]),
                isDirtyAuthoringRole: true
            )
        )
    }

    func testInkPersistenceDedupePolicySkipsUnchangedPassiveInk() {
        let persistedSnapshot = LeadSheetPersistedInkSnapshot(
            inkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [12, 24]),
            coordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480)
        )

        XCTAssertTrue(
            LeadSheetInkPersistenceDedupePolicy.shouldSkipPersistence(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                currentSnapshot: persistedSnapshot,
                lastPersistedSnapshot: persistedSnapshot
            )
        )
    }

    func testInkPersistenceDedupePolicyDoesNotSkipChangedPassiveInk() {
        let lastPersistedSnapshot = LeadSheetPersistedInkSnapshot(
            inkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [12]),
            coordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480)
        )
        let currentSnapshot = LeadSheetPersistedInkSnapshot(
            inkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [12, 24]),
            coordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480)
        )

        XCTAssertFalse(
            LeadSheetInkPersistenceDedupePolicy.shouldSkipPersistence(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                currentSnapshot: currentSnapshot,
                lastPersistedSnapshot: lastPersistedSnapshot
            )
        )
    }

    func testInkPersistenceDedupePolicyDoesNotSkipSemanticInk() {
        let persistedSnapshot = LeadSheetPersistedInkSnapshot(
            inkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [12, 24]),
            coordinateSpace: PersistentInkCoordinateSpace(width: 320, height: 480)
        )

        XCTAssertFalse(
            LeadSheetInkPersistenceDedupePolicy.shouldSkipPersistence(
                activeInkScope: .chords(
                    frame: CGRect(x: 0, y: 0, width: 320, height: 80),
                    inputFrames: [CGRect(x: 0, y: 0, width: 320, height: 80)]
                ),
                currentSnapshot: persistedSnapshot,
                lastPersistedSnapshot: persistedSnapshot
            )
        )
    }

    func testActiveInkScopeIdentityAppliesPendingChordEraseOverStaleChart() throws {
        var staleChart = Chart.blank(title: "Erase Guard", measureCount: 1)
        staleChart.pageHandwrittenChordData = Data([0x01])
        staleChart.pageHandwrittenChordCoordinateSpace = PersistentInkCoordinateSpace(width: 320, height: 480)

        let updatedChart = try XCTUnwrap(
            LeadSheetActiveInkScope.Identity.chords.chartByPersistingDrawingData(
                nil,
                coordinateSpace: nil,
                in: staleChart
            )
        )

        XCTAssertNil(updatedChart.pageHandwrittenChordData)
        XCTAssertNil(updatedChart.pageHandwrittenChordCoordinateSpace)
    }

    func testInkCanvasSyncPolicyDoesNotPreserveDirtyRetiredRhythmInkFromStaleModelReload() {
        XCTAssertFalse(EditorCanvasMode.rhythmicNotationEdit.allowsDirectRhythmicNotationInk)
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .rhythmicMeasure(
                    measureID: UUID(),
                    frame: CGRect(x: 0, y: 0, width: 100, height: 40)
                ),
                interactionMode: .rhythmicNotationEdit,
                sessionState: dirtyInkSessionState(.rhythm),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
    }

    func testInkCanvasSyncPolicyPreservesDirtyHeaderInkFromStaleModelReload() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .header(frame: CGRect(x: 0, y: 0, width: 320, height: 80)),
                interactionMode: .headerEntry,
                sessionState: dirtyInkSessionState(.passive),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
    }

    func testInkCanvasSyncPolicyPreservesDirtyFreehandInkFromStaleModelReload() {
        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .page(frame: CGRect(x: 0, y: 0, width: 320, height: 480)),
                interactionMode: .freeHand,
                sessionState: dirtyInkSessionState(.passive),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
    }

    func testInkCanvasSyncPolicyDoesNotPreserveDirtyPassiveInkAfterScopeSwitch() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .header(frame: CGRect(x: 0, y: 0, width: 320, height: 80)),
                interactionMode: .headerEntry,
                sessionState: dirtyInkSessionState(.passive),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02]),
                didSwitchInkScope: true
            )
        )
    }

    func testInkCanvasSyncPolicyAllowsPassiveInkReloadWhenCleanOrSynced() {
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .header(frame: CGRect(x: 0, y: 0, width: 320, height: 80)),
                interactionMode: .headerEntry,
                sessionState: dirtyInkSessionState(),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: .header(frame: CGRect(x: 0, y: 0, width: 320, height: 80)),
                interactionMode: .headerEntry,
                sessionState: dirtyInkSessionState(.passive),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x01])
            )
        )
    }

    func testInkCanvasSyncPolicyAllowsModelReloadWhenRhythmInkIsCleanOrAlreadySynced() {
        let activeScope = LeadSheetActiveInkScope.rhythmicMeasure(
            measureID: UUID(),
            frame: CGRect(x: 0, y: 0, width: 100, height: 40)
        )

        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: activeScope,
                interactionMode: .rhythmicNotationEdit,
                sessionState: dirtyInkSessionState(),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x02])
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldPreserveActiveCanvas(
                activeInkScope: activeScope,
                interactionMode: .rhythmicNotationEdit,
                sessionState: dirtyInkSessionState(.rhythm),
                currentDrawingData: Data([0x01]),
                desiredDrawingData: Data([0x01])
            )
        )
    }

    func testInkCanvasSyncPolicyTreatsEquivalentSerializedDrawingAsSynced() {
        let currentDrawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let desiredDrawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 20))])

        XCTAssertTrue(
            LeadSheetInkCanvasSyncPolicy.shouldTreatCanvasAsSynced(
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(drawing: currentDrawing),
                desiredDrawingData: desiredDrawing.dataRepresentation()
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldTreatCanvasAsSynced(
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [99]),
                desiredDrawingData: desiredDrawing.dataRepresentation()
            )
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldTreatCanvasAsSynced(
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(drawing: currentDrawing),
                desiredDrawingData: nil
            )
        )
    }

    func testInkDrawingSnapshotDistinguishesInteriorBitmapMaskChanges() throws {
        let points = [
            CGPoint(x: 0, y: 20),
            CGPoint(x: 10, y: 20),
            CGPoint(x: 20, y: 20),
            CGPoint(x: 30, y: 20),
            CGPoint(x: 40, y: 20),
            CGPoint(x: 50, y: 20)
        ]
        let endpointMask = UIBezierPath()
        endpointMask.append(UIBezierPath(rect: CGRect(x: -2, y: 10, width: 18, height: 20)))
        endpointMask.append(UIBezierPath(rect: CGRect(x: 34, y: 10, width: 18, height: 20)))
        let endpointAndMiddleMask = UIBezierPath()
        endpointAndMiddleMask.append(endpointMask)
        endpointAndMiddleMask.append(
            UIBezierPath(rect: CGRect(x: 18, y: 10, width: 14, height: 20))
        )
        let endpointDrawing = PKDrawing(strokes: [
            stroke(
                points: points,
                creationDate: Date(timeIntervalSinceReferenceDate: 1_000),
                mask: endpointMask
            )
        ])
        let endpointAndMiddleDrawing = PKDrawing(strokes: [
            stroke(
                points: points,
                creationDate: Date(timeIntervalSinceReferenceDate: 1_000),
                mask: endpointAndMiddleMask
            )
        ])

        XCTAssertEqual(
            try XCTUnwrap(endpointDrawing.strokes.first).renderBounds,
            try XCTUnwrap(endpointAndMiddleDrawing.strokes.first).renderBounds
        )
        let endpointSnapshot = try XCTUnwrap(
            LeadSheetInkDrawingSnapshot(drawing: endpointDrawing)
        )
        let endpointAndMiddleSnapshot = try XCTUnwrap(
            LeadSheetInkDrawingSnapshot(drawing: endpointAndMiddleDrawing)
        )

        XCTAssertNotEqual(endpointSnapshot, endpointAndMiddleSnapshot)
        XCTAssertFalse(
            LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: endpointAndMiddleSnapshot,
                scheduledInkSnapshot: endpointSnapshot
            ),
            "An interior bitmap erase must invalidate work scheduled for the earlier visible path."
        )
        XCTAssertFalse(
            LeadSheetInkCanvasSyncPolicy.shouldTreatCanvasAsSynced(
                currentInkSnapshot: endpointSnapshot,
                desiredDrawingData: endpointAndMiddleDrawing.dataRepresentation()
            ),
            "A mask-only edit must not be skipped as archive-metadata churn during canvas sync."
        )
        XCTAssertTrue(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: endpointAndMiddleDrawing.dataRepresentation(),
                isDirtyChordInk: false,
                currentInkSnapshot: endpointAndMiddleSnapshot,
                lastBootstrappedSnapshot: endpointSnapshot
            ),
            "Restored chord preview must revisit the drawing after a mask-only semantic change."
        )
    }

    func testInkDrawingSnapshotDistinguishesTransformsWithEqualRenderBounds() throws {
        let points = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: 10, y: 0),
            CGPoint(x: 10, y: 20)
        ]
        let identityDrawing = PKDrawing(strokes: [
            stroke(
                points: points,
                creationDate: Date(timeIntervalSinceReferenceDate: 1_000)
            )
        ])
        let reflectedDrawing = PKDrawing(strokes: [
            stroke(
                points: points,
                creationDate: Date(timeIntervalSinceReferenceDate: 1_000),
                transform: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 10, ty: 0)
            )
        ])

        XCTAssertEqual(
            try XCTUnwrap(identityDrawing.strokes.first).renderBounds,
            try XCTUnwrap(reflectedDrawing.strokes.first).renderBounds
        )
        XCTAssertNotEqual(
            LeadSheetInkDrawingSnapshot(drawing: identityDrawing),
            LeadSheetInkDrawingSnapshot(drawing: reflectedDrawing)
        )
    }

    func testRestoredChordDraftPreviewPolicyBootstrapsCleanSavedChordInkInChordEntry() {
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertTrue(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
    }

    func testRestoredChordDraftPreviewPolicyRejectsUnavailableRestoreInputs() {
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .browse,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: false,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: nil,
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data(),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: nil,
                lastBootstrappedSnapshot: nil
            )
        )
    }

    func testRestoredChordDraftPreviewPolicyRejectsDirtyExistingOrRepeatedPreviewWork() {
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])
        var previewState = ChordPreviewState()
        previewState.replaceDraftBarlines(with: [
            DraftBarline(
                measureID: UUID(),
                measureIndex: 0,
                fraction: 0.5,
                metrics: DraftBarlineGestureMetrics(
                    height: 48,
                    width: 2,
                    angleDegreesFromVertical: 1,
                    straightness: 0.95,
                    laneCoverage: 0.8
                )
            )
        ])

        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: true,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: previewState,
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: nil
            )
        )
        XCTAssertFalse(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: snapshot
            )
        )
        XCTAssertTrue(
            ChordInkRestoredDraftPreviewPolicy.shouldBootstrap(
                interactionMode: .chordEntry,
                recognizesChordInk: true,
                previewState: ChordPreviewState(),
                restoredDrawingData: Data([0x01]),
                isDirtyChordInk: false,
                currentInkSnapshot: snapshot,
                lastBootstrappedSnapshot: LeadSheetInkDrawingSnapshot(testValues: [3, 4])
            )
        )
    }

    func testChordEmptyDraftPreviewPolicyHandlesOnlyErasedChordInk() {
        XCTAssertTrue(
            ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
                interactionMode: .chordEntry,
                activeRole: .chord,
                strokeCount: 0
            )
        )
        XCTAssertFalse(
            ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
                interactionMode: .chordEntry,
                activeRole: .chord,
                strokeCount: 1
            )
        )
        XCTAssertFalse(
            ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
                interactionMode: .browse,
                activeRole: .chord,
                strokeCount: 0
            )
        )
        XCTAssertFalse(
            ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
                interactionMode: .chordEntry,
                activeRole: .passive,
                strokeCount: 0
            )
        )
        XCTAssertFalse(
            ChordInkEmptyDraftPreviewPolicy.shouldHandleEmptyChordInk(
                interactionMode: .chordEntry,
                activeRole: nil,
                strokeCount: 0
            )
        )
    }

    func testChordEmptyDraftPreviewPolicyDiscardsOnlyNonEmptyPreview() {
        var previewState = ChordPreviewState()

        XCTAssertFalse(ChordInkEmptyDraftPreviewPolicy.shouldDiscardDraftPreview(previewState))

        previewState.replaceDraftChords(with: [
            ChordInkDraftInput(
                measureID: UUID(),
                measureIndex: 0,
                targetFraction: 0.2,
                drawingData: Data([0x01]),
                candidateTexts: ["C"],
                bestCandidateText: "C",
                confidence: 0.8,
                strokeCount: 1
            )
        ])

        XCTAssertTrue(ChordInkEmptyDraftPreviewPolicy.shouldDiscardDraftPreview(previewState))
    }

    func testCanvasLayoutInvalidationPolicyRefreshesWhenChordLaneModeChanges() {
        XCTAssertTrue(
            LeadSheetCanvasLayoutInvalidationPolicy.requiresLayoutRefresh(
                previousMode: .browse,
                nextMode: .chordEntry
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasLayoutInvalidationPolicy.requiresLayoutRefresh(
                previousMode: .chordEntry,
                nextMode: .browse
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasLayoutInvalidationPolicy.requiresLayoutRefresh(
                previousMode: .browse,
                nextMode: .measureEdit
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasLayoutInvalidationPolicy.requiresLayoutRefresh(
                previousMode: .freeHand,
                nextMode: .headerEntry
            )
        )
    }

    func testCanvasChartUpdatePolicySkipsLayoutForPageInkPersistenceOnly() {
        let original = Chart.blank(title: "Ink", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        var inkUpdate = original
        inkUpdate.pageHandwrittenNotationData = Data([0x01, 0x02])
        inkUpdate.pageHandwrittenNotationCoordinateSpace = PersistentInkCoordinateSpace(
            width: 640,
            height: 1_040
        )
        inkUpdate.updatedAt = original.updatedAt.addingTimeInterval(1)

        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: original,
                nextChart: inkUpdate
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: original,
                nextChart: inkUpdate,
                activeInkScopeIdentity: .page
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: original,
                nextChart: inkUpdate,
                activeInkScopeIdentity: .chords
            )
        )

        var headerInkUpdate = inkUpdate
        headerInkUpdate.pageHandwrittenHeaderData = Data([0x03, 0x04])
        headerInkUpdate.pageHandwrittenHeaderCoordinateSpace = PersistentInkCoordinateSpace(
            width: 640,
            height: 140
        )
        headerInkUpdate.updatedAt = inkUpdate.updatedAt.addingTimeInterval(1)
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: inkUpdate,
                nextChart: headerInkUpdate
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: inkUpdate,
                nextChart: headerInkUpdate,
                activeInkScopeIdentity: .header
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: inkUpdate,
                nextChart: headerInkUpdate,
                activeInkScopeIdentity: .page
            )
        )

        var rhythmicInkUpdate = headerInkUpdate
        XCTAssertTrue(
            rhythmicInkUpdate.setMeasureHandwrittenRhythmicNotationDrawing(
                Data([0x05, 0x06]),
                coordinateSpace: PersistentInkCoordinateSpace(width: 180, height: 80),
                for: rhythmicInkUpdate.measures[0].id
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: headerInkUpdate,
                nextChart: rhythmicInkUpdate
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: headerInkUpdate,
                nextChart: rhythmicInkUpdate,
                activeInkScopeIdentity: .rhythmicMeasure(rhythmicInkUpdate.measures[0].id)
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: headerInkUpdate,
                nextChart: rhythmicInkUpdate,
                activeInkScopeIdentity: .rhythmicMeasure(rhythmicInkUpdate.measures[1].id)
            )
        )

        var timestampOnlyUpdate = rhythmicInkUpdate
        timestampOnlyUpdate.updatedAt = rhythmicInkUpdate.updatedAt.addingTimeInterval(1)
        XCTAssertFalse(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: rhythmicInkUpdate,
                nextChart: timestampOnlyUpdate,
                activeInkScopeIdentity: nil
            )
        )

        var layoutUpdate = rhythmicInkUpdate
        _ = layoutUpdate.setMeasureManualLayoutWidth(180, for: layoutUpdate.measures[0].id)
        XCTAssertTrue(
            LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
                previousChart: rhythmicInkUpdate,
                nextChart: layoutUpdate
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
                previousChart: rhythmicInkUpdate,
                nextChart: layoutUpdate,
                activeInkScopeIdentity: .rhythmicMeasure(rhythmicInkUpdate.measures[0].id)
            )
        )
    }

    func testCanvasChartUpdatePolicyKeepsLayoutWhenCloudBackupFinishes() {
        let original = Chart.blank(title: "Pending review", measureCount: 8, layoutStyle: .rhythmSectionSheet)
        var acknowledged = original
        acknowledged.markBackedUpToCloud(ownerID: UUID(), at: Date(timeIntervalSinceReferenceDate: 800_000_000))
        XCTAssertNotEqual(original.cloudBackupStatus, acknowledged.cloudBackupStatus)
        XCTAssertFalse(LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
            previousChart: original, nextChart: acknowledged
        ))
        XCTAssertFalse(LeadSheetCanvasChartUpdatePolicy.requiresBackingDisplayRefresh(
            previousChart: original, nextChart: acknowledged, activeInkScopeIdentity: .chords
        ))

        _ = acknowledged.setMeasureManualLayoutWidth(180, for: original.measures[0].id)
        XCTAssertTrue(LeadSheetCanvasChartUpdatePolicy.requiresLayoutRefresh(
            previousChart: original, nextChart: acknowledged
        ))
    }

    func testCanvasChartUpdateReasonsSkipLiveInkPersistenceRedrawsOnly() {
        XCTAssertTrue(LeadSheetCanvasChartUpdateReason.persistActiveInk.isLiveInkPersistenceOnly)
        XCTAssertTrue(LeadSheetCanvasChartUpdateReason.persistRhythmOnFinalize.isLiveInkPersistenceOnly)
        XCTAssertTrue(LeadSheetCanvasChartUpdateReason.persistRhythmStable.isLiveInkPersistenceOnly)
        XCTAssertFalse(LeadSheetCanvasChartUpdateReason.moveChord.isLiveInkPersistenceOnly)
        XCTAssertFalse(LeadSheetCanvasChartUpdateReason.finalizeRhythmTapRender.isLiveInkPersistenceOnly)
    }

    func testCanvasBoundsLayoutPolicySkipsRepeatedSameSizeLayoutPasses() {
        let size = CGSize(width: 900, height: 1_400)

        XCTAssertTrue(
            LeadSheetCanvasBoundsLayoutPolicy.requiresLayoutRefresh(
                previousSize: nil,
                currentSize: size,
                hasLayout: false
            )
        )
        XCTAssertFalse(
            LeadSheetCanvasBoundsLayoutPolicy.requiresLayoutRefresh(
                previousSize: size,
                currentSize: size,
                hasLayout: true
            )
        )
        XCTAssertTrue(
            LeadSheetCanvasBoundsLayoutPolicy.requiresLayoutRefresh(
                previousSize: size,
                currentSize: CGSize(width: 1_366, height: 1_024),
                hasLayout: true
            )
        )
    }

    func testViewportAnchorKeepsSameMeasureAtTopAcrossOrientation() throws {
        let chart = Chart.blank(
            title: "Rotation Anchor",
            measureCount: 32,
            layoutStyle: .rhythmSectionSheet
        )
        let portraitLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_400)
        )
        let landscapeLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 1_366, height: 1_024)
        )
        let sourceSystem = try XCTUnwrap(portraitLayout.systems.dropFirst(2).first)
        let sourceMeasureID = try XCTUnwrap(sourceSystem.measures.first?.sourceMeasureID)
        let sourceVisibleTopY = sourceSystem.frame.minY + 18

        let anchor = LeadSheetViewportAnchorPolicy.anchor(
            forVisibleTopY: sourceVisibleTopY,
            in: portraitLayout
        )
        let targetVisibleTopY = LeadSheetViewportAnchorPolicy.visibleTopY(
            for: anchor,
            in: landscapeLayout
        )
        let targetSystem = try XCTUnwrap(landscapeLayout.systems.first(where: { system in
            system.measures.contains(where: { $0.sourceMeasureID == sourceMeasureID })
        }))

        XCTAssertEqual(anchor.reference, .measure(sourceMeasureID))
        XCTAssertEqual(targetVisibleTopY, targetSystem.frame.minY + 18, accuracy: 0.001)
    }

    func testSimpleChordViewportAnchorKeepsSameMeasureAtTopAcrossOrientation() throws {
        let chart = Chart.blank(
            title: "Simple Rotation Anchor",
            measureCount: 140,
            layoutStyle: .simpleChordSheet
        )
        let portraitLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_400)
        )
        let landscapeLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 1_366, height: 1_024)
        )
        let sourceSystem = try XCTUnwrap(portraitLayout.systems.dropFirst(2).first)
        let sourceMeasureID = try XCTUnwrap(sourceSystem.measures.first?.sourceMeasureID)
        let sourceVisibleTopY = sourceSystem.frame.minY + 18

        let anchor = LeadSheetViewportAnchorPolicy.anchor(
            forVisibleTopY: sourceVisibleTopY,
            in: portraitLayout
        )
        let targetVisibleTopY = LeadSheetViewportAnchorPolicy.visibleTopY(
            for: anchor,
            in: landscapeLayout
        )
        let targetSystem = try XCTUnwrap(landscapeLayout.systems.first(where: { system in
            system.measures.contains(where: { $0.sourceMeasureID == sourceMeasureID })
        }))

        XCTAssertEqual(anchor.reference, .measure(sourceMeasureID))
        XCTAssertEqual(targetVisibleTopY, targetSystem.frame.minY + 18, accuracy: 0.001)
    }

    func testViewportAnchorKeepsHeaderVisiblePositionAcrossOrientation() {
        let chart = Chart.blank(
            title: "Header Anchor",
            measureCount: 8,
            layoutStyle: .rhythmSectionSheet
        )
        let portraitLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_400)
        )
        let landscapeLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 1_366, height: 1_024)
        )
        let visibleTopY = portraitLayout.header.frame.minY + 12

        let anchor = LeadSheetViewportAnchorPolicy.anchor(
            forVisibleTopY: visibleTopY,
            in: portraitLayout
        )

        XCTAssertEqual(anchor.reference, .documentTop)
        XCTAssertEqual(
            LeadSheetViewportAnchorPolicy.visibleTopY(for: anchor, in: landscapeLayout),
            visibleTopY,
            accuracy: 0.001
        )
    }

    func testSimpleChordViewportAnchorKeepsHeaderVisiblePositionAcrossOrientation() {
        let chart = Chart.blank(
            title: "Simple Header Anchor",
            measureCount: 8,
            layoutStyle: .simpleChordSheet
        )
        let portraitLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_400)
        )
        let landscapeLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 1_366, height: 1_024)
        )
        let visibleTopY = portraitLayout.header.frame.minY + 12
        let anchor = LeadSheetViewportAnchorPolicy.anchor(
            forVisibleTopY: visibleTopY,
            in: portraitLayout
        )

        XCTAssertEqual(anchor.reference, .documentTop)
        XCTAssertEqual(
            LeadSheetViewportAnchorPolicy.visibleTopY(for: anchor, in: landscapeLayout),
            visibleTopY,
            accuracy: 0.001
        )
    }

    func testChordDiagnosticPreviewScrollAcceptsPencilInput() {
        XCTAssertFalse(ChordDiagnosticPreviewScrollPolicy.isScrollEnabled(itemCount: 0))
        XCTAssertTrue(ChordDiagnosticPreviewScrollPolicy.isScrollEnabled(itemCount: 1))

        let simulatorTouchTypes = Set(
            ChordDiagnosticPreviewScrollPolicy
                .allowedTouchTypes(environment: .simulator)
                .map { Int($0.intValue) }
        )

        XCTAssertEqual(
            simulatorTouchTypes,
            Set([
                UITouch.TouchType.direct.rawValue,
                UITouch.TouchType.pencil.rawValue
            ])
        )

        let deviceTouchTypes = Set(
            ChordDiagnosticPreviewScrollPolicy
                .allowedTouchTypes(environment: .device)
                .map { Int($0.intValue) }
        )
        XCTAssertEqual(
            deviceTouchTypes,
            Set([UITouch.TouchType.pencil.rawValue])
        )
    }

    func testFreehandActiveInkScopeUsesRawPageInkForAllV1Styles() {
        let simplePage = LeadSheetPageLayoutEngine.pageLayout(
            for: Chart.blank(title: "Simple", measureCount: 1, layoutStyle: .simpleChordSheet),
            pageSize: CGSize(width: 900, height: 1400)
        )
        let rhythmPage = LeadSheetPageLayoutEngine.pageLayout(
            for: Chart.blank(title: "Rhythm", measureCount: 1, layoutStyle: .rhythmSectionSheet),
            pageSize: CGSize(width: 900, height: 1400)
        )
        let leadPage = LeadSheetPageLayoutEngine.pageLayout(
            for: Chart.blank(title: "Lead", measureCount: 1, layoutStyle: .leadSheet),
            pageSize: CGSize(width: 900, height: 1400)
        )

        let simpleScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .freeHand,
            chartLayoutStyle: .simpleChordSheet,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: simplePage
        )
        let rhythmScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .freeHand,
            chartLayoutStyle: .rhythmSectionSheet,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: rhythmPage
        )
        let leadScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .freeHand,
            chartLayoutStyle: .leadSheet,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: leadPage
        )

        guard case .page(let simpleFrame) = simpleScope,
              case .page(let rhythmFrame) = rhythmScope,
              case .page(let leadFrame) = leadScope else {
            XCTFail("Free-Write should resolve to raw page ink scopes")
            return
        }
        XCTAssertEqual(simpleFrame, LeadSheetActiveInkScope.pageWritingFrame(for: simplePage))
        XCTAssertEqual(rhythmFrame, LeadSheetActiveInkScope.pageWritingFrame(for: rhythmPage))
        XCTAssertEqual(leadFrame, LeadSheetActiveInkScope.pageWritingFrame(for: leadPage))
    }

    func testDenseRhythmFreehandCoordinateSpaceDoesNotChangeWithViewportHeight() throws {
        let chart = Chart.blank(
            title: "Stable Rhythm Ink Coordinates",
            measureCount: 32,
            layoutStyle: .rhythmSectionSheet
        )
        let compactViewportLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_100)
        )
        let tallViewportLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 3_200)
        )
        let compactFrame = LeadSheetActiveInkScope.pageWritingFrame(for: compactViewportLayout)
        let tallFrame = LeadSheetActiveInkScope.pageWritingFrame(for: tallViewportLayout)
        let compactCoordinates = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: compactViewportLayout,
                relativeTo: compactFrame
            )
        )
        let tallCoordinates = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: tallViewportLayout,
                relativeTo: tallFrame
            )
        )

        XCTAssertEqual(compactViewportLayout.pages.count, tallViewportLayout.pages.count)
        XCTAssertEqual(compactFrame, tallFrame)
        XCTAssertEqual(compactCoordinates, tallCoordinates)
        XCTAssertEqual(compactCoordinates.measureAnchors?.count, 32)
    }

    func testDenseSimpleFreehandCoordinateSpaceDoesNotChangeWithViewportHeight() throws {
        let chart = Chart.blank(
            title: "Stable Simple Ink Coordinates",
            measureCount: 140,
            layoutStyle: .simpleChordSheet
        )
        let compactViewportLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1_100)
        )
        let tallViewportLayout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 3_200)
        )
        let compactFrame = LeadSheetActiveInkScope.pageWritingFrame(for: compactViewportLayout)
        let tallFrame = LeadSheetActiveInkScope.pageWritingFrame(for: tallViewportLayout)
        let compactCoordinates = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: compactViewportLayout,
                relativeTo: compactFrame
            )
        )
        let tallCoordinates = try XCTUnwrap(
            LeadSheetPersistentInkCoordinateSpacePolicy.pageCoordinateSpace(
                for: tallViewportLayout,
                relativeTo: tallFrame
            )
        )

        XCTAssertEqual(compactViewportLayout.pages.count, tallViewportLayout.pages.count)
        XCTAssertEqual(compactFrame, tallFrame)
        XCTAssertEqual(compactCoordinates, tallCoordinates)
        XCTAssertEqual(compactCoordinates.measureAnchors?.count, 140)
    }

    func testHeaderActiveInkScopeUsesHeaderFrameForAllV1Styles() {
        let simplePage = LeadSheetPageLayoutEngine.pageLayout(
            for: Chart.blank(title: "Simple", measureCount: 1, layoutStyle: .simpleChordSheet),
            pageSize: CGSize(width: 900, height: 1400)
        )
        let rhythmPage = LeadSheetPageLayoutEngine.pageLayout(
            for: Chart.blank(title: "Rhythm", measureCount: 1, layoutStyle: .rhythmSectionSheet),
            pageSize: CGSize(width: 900, height: 1400)
        )

        let simpleScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .headerEntry,
            chartLayoutStyle: .simpleChordSheet,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: simplePage
        )
        let rhythmScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .headerEntry,
            chartLayoutStyle: .rhythmSectionSheet,
            selectedMeasureID: nil,
            selectedMeasureLayout: nil,
            pageLayout: rhythmPage
        )

        guard case .header(let simpleFrame) = simpleScope,
              case .header(let rhythmFrame) = rhythmScope else {
            XCTFail("Header writing should resolve a header ink scope")
            return
        }

        XCTAssertEqual(simpleFrame, simplePage.header.handwrittenFrame)
        XCTAssertEqual(rhythmFrame, rhythmPage.header.handwrittenFrame)
    }

    func testRhythmicNotationActiveInkScopeIsRetiredEvenForRhythmCapableProfiles() throws {
        let simpleChart = Chart.blank(title: "Simple", measureCount: 1, layoutStyle: .simpleChordSheet)
        let rhythmChart = Chart.blank(title: "Rhythm", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let leadChart = Chart.blank(title: "Lead", measureCount: 1, layoutStyle: .leadSheet)
        let simplePage = LeadSheetPageLayoutEngine.pageLayout(
            for: simpleChart,
            pageSize: CGSize(width: 900, height: 1400)
        )
        let rhythmPage = LeadSheetPageLayoutEngine.pageLayout(
            for: rhythmChart,
            pageSize: CGSize(width: 900, height: 1400)
        )
        let leadPage = LeadSheetPageLayoutEngine.pageLayout(
            for: leadChart,
            pageSize: CGSize(width: 900, height: 1400)
        )

        let simpleMeasureLayout = try XCTUnwrap(simplePage.systems.first?.measures.first)
        let rhythmMeasureLayout = try XCTUnwrap(rhythmPage.systems.first?.measures.first)
        let leadMeasureLayout = try XCTUnwrap(leadPage.systems.first?.measures.first)
        let simpleMeasureID = try XCTUnwrap(simpleChart.measures.first?.id)
        let rhythmMeasureID = try XCTUnwrap(rhythmChart.measures.first?.id)
        let leadMeasureID = try XCTUnwrap(leadChart.measures.first?.id)

        let simpleScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .rhythmicNotationEdit,
            chartLayoutStyle: .simpleChordSheet,
            selectedMeasureID: simpleMeasureID,
            selectedMeasureLayout: simpleMeasureLayout,
            pageLayout: simplePage
        )
        let rhythmScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .rhythmicNotationEdit,
            chartLayoutStyle: .rhythmSectionSheet,
            selectedMeasureID: rhythmMeasureID,
            selectedMeasureLayout: rhythmMeasureLayout,
            pageLayout: rhythmPage
        )
        let leadScope = LeadSheetActiveInkScope.resolve(
            interactionMode: .rhythmicNotationEdit,
            chartLayoutStyle: .leadSheet,
            selectedMeasureID: leadMeasureID,
            selectedMeasureLayout: leadMeasureLayout,
            pageLayout: leadPage
        )

        XCTAssertNil(simpleScope)
        XCTAssertNil(rhythmScope)
        XCTAssertNil(leadScope)
    }

    func testParkedRhythmicNotationCapturePolicyUsesExpandedCaptureFrame() throws {
        let chart = Chart.blank(title: "Rhythm", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let page = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400)
        )
        let measureLayout = try XCTUnwrap(page.systems.first?.measures.first)

        let captureFrame = LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: measureLayout)
        let legacyFrame = measureLayout.writableFrame.insetBy(dx: 2, dy: 2)
        XCTAssertEqual(
            captureFrame,
            LeadSheetRhythmicNotationInkCapturePolicy.captureFrame(for: measureLayout)
        )
        XCTAssertTrue(captureFrame.contains(measureLayout.writableFrame))
        XCTAssertLessThan(captureFrame.minX, legacyFrame.minX)
        XCTAssertLessThan(captureFrame.minY, legacyFrame.minY)
        XCTAssertGreaterThan(captureFrame.maxX, legacyFrame.maxX)
        XCTAssertGreaterThan(captureFrame.maxY, legacyFrame.maxY)
    }

    func testRhythmTapFinalizeUsesExpandedCaptureFrame() throws {
        let chart = Chart.blank(title: "Rhythm", measureCount: 1, layoutStyle: .rhythmSectionSheet)
        let page = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400)
        )
        let measureLayout = try XCTUnwrap(page.systems.first?.measures.first)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let oldTapFrame = measureLayout.writableFrame.insetBy(dx: -8, dy: -8)
        let expandedTapFrame = LeadSheetRhythmicNotationInkCapturePolicy.tapFinalizeFrame(
            for: measureLayout
        )
        XCTAssertGreaterThan(expandedTapFrame.maxY, oldTapFrame.maxY)

        let stillWritingLocation = CGPoint(
            x: expandedTapFrame.midX,
            y: (oldTapFrame.maxY + expandedTapFrame.maxY) / 2
        )
        XCTAssertFalse(oldTapFrame.contains(stillWritingLocation))
        XCTAssertTrue(expandedTapFrame.contains(stillWritingLocation))
        XCTAssertFalse(
            LeadSheetRhythmicNotationFinalization.shouldFinalizeTap(
                interactionMode: .rhythmicNotationEdit,
                selectedMeasureID: measureID,
                activeMeasureLayout: measureLayout,
                location: stillWritingLocation,
                nextMeasureID: measureID
            )
        )
    }

    func testSimpleRowGroupAffordanceGroupsSelectedMeasureThroughCurrentRow() throws {
        var chart = Chart.blank(title: "Manual Rows", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        XCTAssertTrue(chart.insertSimpleSystemBreak(before: measureIDs[4]))
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400)
        )

        let affordance = try XCTUnwrap(
            LeadSheetSimpleRowGroupAffordanceGeometry.affordance(
                for: measureIDs[1],
                in: layout,
                layoutStyle: chart.layoutStyle
            )
        )
        let selectedMeasure = try XCTUnwrap(
            layout.systems[0].measures.first { $0.sourceMeasureID == measureIDs[1] }
        )
        let lastGroupedMeasure = try XCTUnwrap(
            layout.systems[0].measures.first { $0.sourceMeasureID == measureIDs[3] }
        )
        let displayedLastGroupedMeasure = LeadSheetSimpleChordTerminalBarlineGeometry.displayMeasure(
            lastGroupedMeasure,
            in: layout.systems[0],
            paperFrame: layout.paperFrame,
            layoutStyle: chart.layoutStyle
        )

        XCTAssertEqual(affordance.selectedMeasureID, measureIDs[1])
        XCTAssertEqual(affordance.groupedMeasureIDs, Array(measureIDs[1..<4]))
        XCTAssertEqual(affordance.groupFrame.minX, selectedMeasure.frame.minX, accuracy: 0.001)
        XCTAssertEqual(affordance.groupFrame.maxX, displayedLastGroupedMeasure.frame.maxX, accuracy: 0.001)
        XCTAssertLessThan(affordance.guideY, affordance.groupFrame.midY)
    }

    func testSimpleRowGroupAffordanceIsSimpleOnly() throws {
        let chart = Chart.blank(title: "Pocket", measureCount: 4, layoutStyle: .rhythmSectionSheet)
        let measureID = try XCTUnwrap(chart.measures.first?.id)
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 900, height: 1400)
        )

        XCTAssertNil(
            LeadSheetSimpleRowGroupAffordanceGeometry.affordance(
                for: measureID,
                in: layout,
                layoutStyle: chart.layoutStyle
            )
        )
        XCTAssertNil(
            LeadSheetSimpleRowGroupAffordanceGeometry.affordance(
                for: nil,
                in: layout,
                layoutStyle: .simpleChordSheet
            )
        )
    }

    func testRhythmAdvisoryRequiresStableNonEmptyScheduledSnapshot() {
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertTrue(
            LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [1, 3]),
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: nil,
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: nil,
                scheduledInkSnapshot: nil
            )
        )
    }

    func testInkAuthoringSessionPolicyRequiresStableSnapshotForScheduledRecognitionWork() {
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertTrue(
            LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [1, 3]),
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: nil
            )
        )
        XCTAssertTrue(
            LeadSheetInkAuthoringSessionPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: nil,
                scheduledInkSnapshot: nil
            )
        )
    }

    func testRhythmLiveAdvisoryRecognitionStaysDisabledWhileToolIsRetired() {
        let measureID = UUID()
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertFalse(LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.persistsLiveInkDuringAdvisory)
        XCTAssertFalse(
            LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldAnalyzeStableInk(
                interactionMode: .rhythmicNotationEdit,
                selectedMeasureID: measureID,
                targetMeasureID: measureID,
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: snapshot
            )
        )
    }

    func testRhythmLiveAdvisoryRecognitionRejectsStaleOrUnselectedInk() {
        let measureID = UUID()
        let otherMeasureID = UUID()
        let snapshot = LeadSheetInkDrawingSnapshot(testValues: [1, 2])

        XCTAssertFalse(
            LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldAnalyzeStableInk(
                interactionMode: .rhythmicNotationEdit,
                selectedMeasureID: measureID,
                targetMeasureID: measureID,
                currentInkSnapshot: LeadSheetInkDrawingSnapshot(testValues: [1, 3]),
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldAnalyzeStableInk(
                interactionMode: .rhythmicNotationEdit,
                selectedMeasureID: otherMeasureID,
                targetMeasureID: measureID,
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: snapshot
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldAnalyzeStableInk(
                interactionMode: .browse,
                selectedMeasureID: measureID,
                targetMeasureID: measureID,
                currentInkSnapshot: snapshot,
                scheduledInkSnapshot: snapshot
            )
        )
    }

    func testRhythmAdvisorySnapshotIgnoresSerializedDrawingMetadata() {
        let firstDrawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let secondDrawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 20))])
        let firstSnapshot = LeadSheetInkDrawingSnapshot(drawing: firstDrawing)
        let secondSnapshot = LeadSheetInkDrawingSnapshot(drawing: secondDrawing)

        XCTAssertNotNil(firstSnapshot)
        XCTAssertNotNil(secondSnapshot)
        XCTAssertTrue(
            LeadSheetRhythmicNotationAdvisoryPolicy.canUseScheduledSnapshot(
                currentInkSnapshot: firstSnapshot,
                scheduledInkSnapshot: secondSnapshot
            )
        )
    }

    func testRhythmReadyToRenderRequiresNaturalExactFitAfterErase() {
        let naturallyExactProposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .half],
            safety: .readyToRender,
            isNaturalExactFit: true
        )
        let stretchedProposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .half],
            safety: .readyToRender,
            isNaturalExactFit: false
        )

        XCTAssertFalse(
            LeadSheetRhythmicNotationAdvisoryPolicy.canRenderProposal(
                stretchedProposal,
                requiresNaturalExactFitAfterErase: true
            )
        )
        XCTAssertTrue(
            LeadSheetRhythmicNotationAdvisoryPolicy.canRenderProposal(
                naturallyExactProposal,
                requiresNaturalExactFitAfterErase: true
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationAdvisoryPolicy.canRenderProposal(
                stretchedProposal,
                requiresNaturalExactFitAfterErase: false
            )
        )
    }

    func testRhythmTapToRenderAdvisoryUsesReadableDelay() {
        XCTAssertGreaterThanOrEqual(
            LeadSheetRhythmicNotationAdvisoryPolicy.tapToRenderAdvisoryDelay,
            0.5
        )
        XCTAssertLessThanOrEqual(
            LeadSheetRhythmicNotationAdvisoryPolicy.tapToRenderAdvisoryDelay,
            1.3
        )
    }

    func testRhythmLiveDecisionRouteMarksSafeProposalReadyUntilUserTap() {
        let proposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .quarter, .quarter],
            safety: .readyToRender,
            isNaturalExactFit: true
        )
        let decision = RhythmRecognitionDecision.commit(
            proposal,
            completedRhythmPhrase(values: proposal.values)
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        guard case .readyToRender(let renderedProposal) = route else {
            return XCTFail("Expected a safe full-measure phrase to wait for tap-to-render.")
        }
        XCTAssertEqual(renderedProposal, proposal)
    }

    func testRhythmLiveDecisionRouteCommitsSafeProposalDuringTapFinalization() {
        let proposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .quarter, .quarter],
            safety: .readyToRender,
            isNaturalExactFit: true
        )
        let decision = RhythmRecognitionDecision.commit(
            proposal,
            completedRhythmPhrase(values: proposal.values)
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false,
            allowsCommit: true
        )

        guard case .commit(let renderedProposal) = route else {
            return XCTFail("Expected tap finalization to commit a safe full-measure phrase.")
        }
        XCTAssertEqual(renderedProposal, proposal)
    }

    func testRhythmLiveAdvisoryRecognitionNeverCommitsRenderedValues() {
        let proposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .quarter, .quarter],
            safety: .readyToRender,
            isNaturalExactFit: true
        )
        let decision = RhythmRecognitionDecision.commit(
            proposal,
            completedRhythmPhrase(values: proposal.values)
        )
        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        XCTAssertEqual(route, .readyToRender(proposal: proposal))
        XCTAssertFalse(
            LeadSheetRhythmicNotationLiveAdvisoryRecognitionPolicy.shouldCommitFromAdvisoryRoute(route)
        )
    }

    func testRhythmLiveDecisionRoutePreservesManualReviewWithoutConfirmationFallback() {
        let proposal = RhythmicNotationMeasureProposal(
            values: [.quarter, .quarter, .quarter, .quarter],
            safety: .manualReview,
            isNaturalExactFit: true
        )
        let decision = RhythmRecognitionDecision.needsReview(
            .manualReview,
            completedRhythmPhrase(values: proposal.values),
            proposal
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        XCTAssertEqual(route, .preserveInk(showsUnreadFeedback: true))
    }

    func testRhythmLiveDecisionRouteShowsUnderfilledFeedbackWhenInkWasRecognized() {
        let decision = RhythmRecognitionDecision.keepWriting(
            .underfilled,
            RhythmPhraseHypothesis(
                source: .gridFirst,
                symbols: [],
                uncoveredStrokeIndices: [],
                naturalValues: [.quarter, .quarter],
                naturalUnits: 4,
                targetUnits: 8,
                passesCompendium: false
            )
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        XCTAssertEqual(route, .preserveInk(showsUnreadFeedback: true))
        XCTAssertEqual(
            LeadSheetRhythmicNotationFeedbackPolicy.feedbackMessage(for: decision),
            "Needs 2 more beats"
        )
    }

    func testRhythmUnderfilledFeedbackNamesSingleMissingBeat() {
        let decision = RhythmRecognitionDecision.keepWriting(
            .underfilled,
            RhythmPhraseHypothesis(
                source: .gridFirst,
                symbols: [
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [0],
                        bounds: CGRect(x: 12, y: 48, width: 16, height: 22),
                        candidateValues: [.eighth],
                        selectedValue: .eighth
                    )
                ],
                uncoveredStrokeIndices: [],
                naturalValues: [.eighth, .eighth, .half],
                naturalUnits: 6,
                targetUnits: 8,
                passesCompendium: false
            )
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        XCTAssertEqual(route, .preserveInk(showsUnreadFeedback: true))
        XCTAssertEqual(
            LeadSheetRhythmicNotationFeedbackPolicy.feedbackMessage(for: decision),
            "Needs 1 more beat"
        )
    }

    func testRhythmLiveDecisionRouteLocalizesUnreadFeedbackForCompleteFailedPhrase() {
        let decision = RhythmRecognitionDecision.keepWriting(
            .unsupported,
            RhythmPhraseHypothesis(
                source: .gridFirst,
                symbols: [
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [0],
                        bounds: CGRect(x: 12, y: 48, width: 16, height: 22),
                        candidateValues: [.quarter],
                        selectedValue: .quarter
                    ),
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [1],
                        bounds: CGRect(x: 46, y: 48, width: 16, height: 22),
                        candidateValues: [.quarter],
                        selectedValue: .quarter
                    ),
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [2],
                        bounds: CGRect(x: 80, y: 48, width: 16, height: 22),
                        candidateValues: [.quarter],
                        selectedValue: .quarter
                    ),
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [3],
                        bounds: CGRect(x: 114, y: 48, width: 16, height: 22),
                        candidateValues: [.quarter],
                        selectedValue: .quarter
                    ),
                    RhythmSymbolHypothesis(
                        coveredStrokeIndices: [4],
                        bounds: CGRect(x: 150, y: 18, width: 10, height: 30),
                        candidateValues: [],
                        selectedValue: nil
                    )
                ],
                uncoveredStrokeIndices: [],
                naturalValues: [.quarter, .quarter, .quarter, .quarter],
                naturalUnits: 8,
                targetUnits: 8,
                passesCompendium: true
            )
        )

        let route = LeadSheetRhythmicNotationLiveDecisionPolicy.route(
            for: decision,
            requiresNaturalExactFitAfterErase: false
        )

        XCTAssertEqual(route, .preserveInk(showsUnreadFeedback: true))
    }

    func testRhythmUnreadInkFeedbackWaitsForCompletedTargetedDecision() {
        XCTAssertFalse(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .keepWriting(.unsupported, nil)
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .needsReview(.ambiguousPhrase, nil, nil)
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .keepWriting(.underfilled, nil)
            )
        )
        XCTAssertFalse(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .keepWriting(.noInk, nil)
            )
        )
    }

    func testRhythmUnreadInkFeedbackDoesNotFallbackToWholeCanvasFrame() {
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let feedbackFrame = LeadSheetRhythmicNotationFeedbackPolicy.unreadInkFrame(
            for: drawing,
            decision: .keepWriting(.unsupported, nil),
            canvasFrame: CGRect(x: 30, y: 40, width: 120, height: 80)
        )

        XCTAssertNil(feedbackFrame)
    }

    func testRhythmUnreadInkFeedbackFramesUnderfilledInkImmediately() {
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let decision = RhythmRecognitionDecision.keepWriting(
            .underfilled,
            RhythmPhraseHypothesis(
                source: .gridFirst,
                symbols: [],
                uncoveredStrokeIndices: [],
                naturalValues: [.quarter, .quarter],
                naturalUnits: 4,
                targetUnits: 8,
                passesCompendium: false
            )
        )

        XCTAssertTrue(LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(for: decision))

        let feedbackFrame = LeadSheetRhythmicNotationFeedbackPolicy.unreadInkFrame(
            for: drawing,
            decision: decision,
            canvasFrame: CGRect(x: 30, y: 40, width: 140, height: 90),
            padding: 4
        )

        XCTAssertNotNil(feedbackFrame)
        XCTAssertTrue(feedbackFrame?.contains(CGPoint(x: 38, y: 92)) ?? false)
        XCTAssertTrue(feedbackFrame?.contains(CGPoint(x: 50, y: 68)) ?? false)
        XCTAssertFalse(feedbackFrame?.contains(CGPoint(x: 160, y: 120)) ?? true)
    }

    func testRhythmUnreadInkFeedbackTargetsUncoveredStrokeFrameWhenAvailable() {
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let phrase = RhythmPhraseHypothesis(
            source: .gridFirst,
            glyphEvidence: [
                RhythmGlyphEvidence(
                    kind: .slash,
                    strokeIndices: [0],
                    bounds: CGRect(x: 8, y: 52, width: 12, height: 18),
                    confidence: 0.05
                ),
                RhythmGlyphEvidence(
                    kind: .unknownStroke,
                    strokeIndices: [1],
                    bounds: CGRect(x: 78, y: 20, width: 6, height: 24),
                    confidence: 1.0
                )
            ],
            symbols: [],
            uncoveredStrokeIndices: [1],
            naturalValues: [.slash, .slash, .slash, .slash],
            naturalUnits: 8,
            targetUnits: 8,
            passesCompendium: true
        )

        let feedbackFrame = LeadSheetRhythmicNotationFeedbackPolicy.unreadInkFrame(
            for: drawing,
            decision: .keepWriting(.uncoveredStrokes, phrase),
            canvasFrame: CGRect(x: 30, y: 40, width: 140, height: 90),
            padding: 4
        )

        XCTAssertNotNil(feedbackFrame)
        XCTAssertTrue(feedbackFrame?.contains(CGPoint(x: 111, y: 72)) ?? false)
        XCTAssertFalse(feedbackFrame?.contains(CGPoint(x: 44, y: 101)) ?? true)
    }

    func testRhythmUnreadInkFeedbackDoesNotTargetUnreadV4SymbolBeforeMeasureIsComplete() {
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let phrase = RhythmPhraseHypothesis(
            source: .gridFirst,
            symbols: [
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [0],
                    bounds: CGRect(x: 12, y: 48, width: 16, height: 22),
                    candidateValues: [.quarter],
                    selectedValue: .quarter
                ),
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [1],
                    bounds: CGRect(x: 86, y: 18, width: 10, height: 30),
                    candidateValues: [],
                    selectedValue: nil
                )
            ],
            uncoveredStrokeIndices: [],
            naturalValues: [.quarter],
            naturalUnits: 2,
            targetUnits: 8,
            passesCompendium: false
        )

        XCTAssertFalse(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .keepWriting(.unsupported, phrase)
            )
        )
        let feedbackFrame = LeadSheetRhythmicNotationFeedbackPolicy.unreadInkFrame(
            for: drawing,
            decision: .keepWriting(.unsupported, phrase),
            canvasFrame: CGRect(x: 30, y: 40, width: 140, height: 90),
            padding: 4
        )

        XCTAssertNil(feedbackFrame)
    }

    func testRhythmUnreadInkFeedbackTargetsUnreadV4SymbolFrameWhenMeasureIsComplete() {
        let drawing = PKDrawing(strokes: [snapshotStroke(creationDate: Date(timeIntervalSince1970: 10))])
        let phrase = RhythmPhraseHypothesis(
            source: .gridFirst,
            symbols: [
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [0],
                    bounds: CGRect(x: 12, y: 48, width: 16, height: 22),
                    candidateValues: [.quarter],
                    selectedValue: .quarter
                ),
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [1],
                    bounds: CGRect(x: 46, y: 48, width: 16, height: 22),
                    candidateValues: [.quarter],
                    selectedValue: .quarter
                ),
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [2],
                    bounds: CGRect(x: 80, y: 48, width: 16, height: 22),
                    candidateValues: [.quarter],
                    selectedValue: .quarter
                ),
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [3],
                    bounds: CGRect(x: 114, y: 48, width: 16, height: 22),
                    candidateValues: [.quarter],
                    selectedValue: .quarter
                ),
                RhythmSymbolHypothesis(
                    coveredStrokeIndices: [4],
                    bounds: CGRect(x: 150, y: 18, width: 10, height: 30),
                    candidateValues: [],
                    selectedValue: nil
                )
            ],
            uncoveredStrokeIndices: [],
            naturalValues: [.quarter, .quarter, .quarter, .quarter],
            naturalUnits: 8,
            targetUnits: 8,
            passesCompendium: true
        )

        XCTAssertTrue(
            LeadSheetRhythmicNotationFeedbackPolicy.shouldHighlightUnreadInk(
                for: .keepWriting(.unsupported, phrase)
            )
        )
        let feedbackFrame = LeadSheetRhythmicNotationFeedbackPolicy.unreadInkFrame(
            for: drawing,
            decision: .keepWriting(.unsupported, phrase),
            canvasFrame: CGRect(x: 30, y: 40, width: 180, height: 90),
            padding: 4
        )

        XCTAssertNotNil(feedbackFrame)
        XCTAssertTrue(feedbackFrame?.contains(CGPoint(x: 184, y: 62)) ?? false)
        XCTAssertFalse(feedbackFrame?.contains(CGPoint(x: 45, y: 93)) ?? true)
    }

    private func completedRhythmPhrase(values: [RhythmValue]) -> RhythmPhraseHypothesis {
        RhythmPhraseHypothesis(
            source: .gridFirst,
            symbols: [],
            uncoveredStrokeIndices: [],
            naturalValues: values,
            naturalUnits: 8,
            targetUnits: 8,
            passesCompendium: true
        )
    }

    private func measureResizeSnapshot(
        _ measureID: UUID,
        x: CGFloat,
        width: CGFloat
    ) -> LeadSheetMeasureResizeMeasureSnapshot {
        LeadSheetMeasureResizeMeasureSnapshot(
            measureID: measureID,
            frame: CGRect(x: x, y: 120, width: width, height: 90)
        )
    }

    private func dirtyInkSessionState(
        _ roles: LeadSheetInkAuthoringSessionRole...
    ) -> LeadSheetInkAuthoringSessionState {
        var state = LeadSheetInkAuthoringSessionState()
        roles.forEach { state.markDirty($0) }
        return state
    }

    private func snapshotStroke(creationDate: Date) -> PKStroke {
        stroke(
            points: [
                CGPoint(x: 8, y: 52),
                CGPoint(x: 20, y: 28)
            ],
            creationDate: creationDate
        )
    }

    private func committedTerminalSpanFixture(
        pageSize: CGSize = CGSize(width: 900, height: 1400)
    ) throws -> (
        chart: Chart,
        layout: LeadSheetPageLayout,
        system: LeadSheetSystemLayout,
        measure: LeadSheetMeasureLayout,
        location: CGPoint
    ) {
        var chart = Chart.blank(title: "Committed Row End", measureCount: 6, layoutStyle: .simpleChordSheet)
        let measureIDs = chart.measures.map(\.id)
        XCTAssertTrue(chart.insertSimpleSystemBreak(before: measureIDs[4]))
        let layout = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: pageSize
        )
        let system = try XCTUnwrap(layout.systems.first)
        let measure = try XCTUnwrap(system.measures.last)
        let laneFrame = try XCTUnwrap(
            LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
                for: system,
                paperFrame: layout.paperFrame
            )
        )
        let terminalFrame = try XCTUnwrap(
            LeadSheetSimpleChordTerminalBarlineGeometry.barlineFrame(
                for: system,
                paperFrame: layout.paperFrame,
                layoutStyle: chart.layoutStyle
            )
        )
        let location = CGPoint(
            x: (measure.frame.maxX + terminalFrame.midX) / 2,
            y: laneFrame.midY
        )

        XCTAssertFalse(measure.isOpen)
        XCTAssertFalse(
            LeadSheetSimpleChordTerminalBarlineGeometry.containsTerminalFiller(
                location,
                in: system,
                paperFrame: layout.paperFrame,
                layoutStyle: chart.layoutStyle
            )
        )

        return (chart, layout, system, measure, location)
    }

    private func chordStroke(
        in measure: LeadSheetMeasureLayout,
        fromX: CGFloat,
        toX: CGFloat,
        chordFrame: CGRect
    ) -> PKStroke {
        let start = CGPoint(
            x: fromX - chordFrame.minX,
            y: measure.chordWritingFrame.midY - chordFrame.minY
        )
        let end = CGPoint(
            x: toX - chordFrame.minX,
            y: measure.chordWritingFrame.midY + 8 - chordFrame.minY
        )
        return stroke(
            points: [start, end],
            creationDate: Date(timeIntervalSince1970: 30)
        )
    }

    private func assertPersistentInkColor(_ color: UIColor, file: StaticString = #filePath, line: UInt = #line) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), file: file, line: line)
        XCTAssertEqual(red, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertEqual(green, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertEqual(blue, 0.06, accuracy: 0.015, file: file, line: line)
        XCTAssertGreaterThanOrEqual(alpha, 0.98, file: file, line: line)
    }

    private func medianVisiblePixelLuminance(in cgImage: CGImage?) -> Double? {
        guard let cgImage else {
            return nil
        }

        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }

            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else {
            return nil
        }

        let luminances = stride(from: 0, to: pixels.count, by: 4).compactMap { index -> Double? in
            let alpha = Double(pixels[index + 3]) / 255.0
            guard alpha > 0.05 else {
                return nil
            }

            let red = min(1, Double(pixels[index]) / 255.0 / alpha)
            let green = min(1, Double(pixels[index + 1]) / 255.0 / alpha)
            let blue = min(1, Double(pixels[index + 2]) / 255.0 / alpha)
            return 0.2126 * red + 0.7152 * green + 0.0722 * blue
        }.sorted()

        guard !luminances.isEmpty else {
            return nil
        }

        return luminances[luminances.count / 2]
    }

    private func visiblePixelCoverage(in cgImage: CGImage?) -> Double? {
        guard let cgImage else {
            return nil
        }

        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }

            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else {
            return nil
        }

        let visiblePixelCount = stride(from: 0, to: pixels.count, by: 4).filter { index in
            Double(pixels[index + 3]) / 255.0 > 0.05
        }.count
        return Double(visiblePixelCount) / Double(width * height)
    }

    private func darkPixelCoverage(in cgImage: CGImage?) -> Double? {
        guard let cgImage else {
            return nil
        }

        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }

            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else {
            return nil
        }

        let darkPixelCount = stride(from: 0, to: pixels.count, by: 4).filter { index in
            let alpha = Double(pixels[index + 3]) / 255.0
            guard alpha > 0.05 else {
                return false
            }

            let red = min(1, Double(pixels[index]) / 255.0 / alpha)
            let green = min(1, Double(pixels[index + 1]) / 255.0 / alpha)
            let blue = min(1, Double(pixels[index + 2]) / 255.0 / alpha)
            let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            return luminance < 0.25
        }.count
        return Double(darkPixelCount) / Double(width * height)
    }

    private func strokeImage(color: UIColor, size: CGSize, scale: CGFloat) -> UIImage {
        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = scale
        rendererFormat.opaque = false
        return UIGraphicsImageRenderer(size: size, format: rendererFormat).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 6, y: size.height - 8))
            path.addLine(to: CGPoint(x: size.width / 2, y: 6))
            path.addLine(to: CGPoint(x: size.width - 6, y: size.height - 10))
            path.lineWidth = 5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            color.setStroke()
            path.stroke()
        }
    }

    private func simpleChordFreeWriteRotationReproChart() throws -> Chart {
        var chart = Chart.blank(title: "Free Write Rotation", measureCount: 3, layoutStyle: .simpleChordSheet)
        XCTAssertGreaterThanOrEqual(chart.systems.count, 1)
        XCTAssertGreaterThanOrEqual(chart.systems[0].measures.count, 2)
        let measureID = chart.systems[0].measures[1].id
        chart.systems[0].measures[1].chordEvents = [
            chordEvent(
                id: UUID(),
                symbol: ChordSymbol(
                    root: .a,
                    accidental: .natural,
                    quality: "",
                    extensions: ["7"],
                    alterations: [],
                    slashBass: nil
                ),
                rawInput: "A7",
                beat: 1,
                subdivision: 0,
                subdivisionsPerBeat: 1
            ),
            chordEvent(
                id: UUID(),
                symbol: ChordSymbol(
                    root: .d,
                    accidental: .natural,
                    quality: "-",
                    extensions: ["11"],
                    alterations: [],
                    slashBass: nil
                ),
                rawInput: "D-11",
                beat: 2,
                subdivision: 1,
                subdivisionsPerBeat: 2
            )
        ]
        XCTAssertEqual(chart.systems[0].measures[1].id, measureID)
        return chart
    }

    private func chordEvent(
        id: UUID,
        symbol: ChordSymbol,
        rawInput: String,
        beat: Int,
        subdivision: Int,
        subdivisionsPerBeat: Int
    ) -> ChordEvent {
        ChordEvent(
            id: id,
            symbol: symbol,
            spellingIntent: .explicit,
            spellingOverrideSource: .userSelection,
            startPosition: BeatPosition(
                beat: beat,
                subdivision: subdivision,
                subdivisionsPerBeat: subdivisionsPerBeat
            ),
            duration: .quarter,
            rhythmPlacement: .inline,
            tieOut: false,
            hitStyle: .none,
            rawInput: rawInput,
            sourceCandidateSignature: [rawInput]
        )
    }

    private func relativeFrame(_ frame: CGRect, to parentFrame: CGRect) -> CGRect {
        frame.offsetBy(dx: -parentFrame.minX, dy: -parentFrame.minY)
    }

    private func deviceCThenDetachedDPointSets(offsetX: CGFloat, offsetY: CGFloat) -> [[CGPoint]] {
        [
            [
                CGPoint(x: offsetX + 210.7413, y: offsetY + 54.4026),
                CGPoint(x: offsetX + 208.1048, y: offsetY + 54.9308),
                CGPoint(x: offsetX + 205.8639, y: offsetY + 57.1093),
                CGPoint(x: offsetX + 200.6568, y: offsetY + 63.1830),
                CGPoint(x: offsetX + 195.5157, y: offsetY + 71.2371),
                CGPoint(x: offsetX + 193.9339, y: offsetY + 77.4428),
                CGPoint(x: offsetX + 194.1316, y: offsetY + 80.3476),
                CGPoint(x: offsetX + 208.1707, y: offsetY + 81.7339),
                CGPoint(x: offsetX + 216.4097, y: offsetY + 79.2253),
                CGPoint(x: offsetX + 218.9802, y: offsetY + 78.3670)
            ],
            [
                CGPoint(x: offsetX + 281.7938, y: offsetY + 60.9384),
                CGPoint(x: offsetX + 281.2665, y: offsetY + 73.7458),
                CGPoint(x: offsetX + 281.2665, y: offsetY + 76.2545)
            ],
            [
                CGPoint(x: offsetX + 276.4550, y: offsetY + 64.1732),
                CGPoint(x: offsetX + 277.9050, y: offsetY + 56.7132),
                CGPoint(x: offsetX + 282.8484, y: offsetY + 54.6007),
                CGPoint(x: offsetX + 296.1624, y: offsetY + 55.9210),
                CGPoint(x: offsetX + 303.6764, y: offsetY + 61.1364),
                CGPoint(x: offsetX + 307.7629, y: offsetY + 73.4817),
                CGPoint(x: offsetX + 303.0832, y: offsetY + 79.0272),
                CGPoint(x: offsetX + 288.2531, y: offsetY + 85.3649),
                CGPoint(x: offsetX + 281.0028, y: offsetY + 84.7047)
            ]
        ]
    }

    private func repeatDeviceCThenDetachedDPointSets(offsetX: CGFloat, offsetY: CGFloat) -> [[CGPoint]] {
        [
            [
                CGPoint(x: offsetX + 188.1337, y: offsetY + 54.5346),
                CGPoint(x: offsetX + 188.1337, y: offsetY + 52.6201),
                CGPoint(x: offsetX + 186.42, y: offsetY + 52.6862),
                CGPoint(x: offsetX + 183.8494, y: offsetY + 54.9308),
                CGPoint(x: offsetX + 182.6631, y: offsetY + 56.0531),
                CGPoint(x: offsetX + 181.4107, y: offsetY + 57.3074),
                CGPoint(x: offsetX + 180.0925, y: offsetY + 58.7598),
                CGPoint(x: offsetX + 178.6425, y: offsetY + 60.2782),
                CGPoint(x: offsetX + 177.1924, y: offsetY + 61.9286),
                CGPoint(x: offsetX + 175.7423, y: offsetY + 63.6451),
                CGPoint(x: offsetX + 174.0946, y: offsetY + 65.6256),
                CGPoint(x: offsetX + 172.7763, y: offsetY + 67.4081),
                CGPoint(x: offsetX + 171.524, y: offsetY + 69.3226),
                CGPoint(x: offsetX + 170.4035, y: offsetY + 71.3691),
                CGPoint(x: offsetX + 169.4808, y: offsetY + 73.3497),
                CGPoint(x: offsetX + 168.7557, y: offsetY + 75.3302),
                CGPoint(x: offsetX + 168.1625, y: offsetY + 77.4428),
                CGPoint(x: offsetX + 168.0966, y: offsetY + 79.0272),
                CGPoint(x: offsetX + 168.1625, y: offsetY + 81.7339),
                CGPoint(x: offsetX + 169.6126, y: offsetY + 83.8465),
                CGPoint(x: offsetX + 171.6558, y: offsetY + 85.2329),
                CGPoint(x: offsetX + 174.1605, y: offsetY + 85.827),
                CGPoint(x: offsetX + 177.1265, y: offsetY + 86.0911),
                CGPoint(x: offsetX + 178.9061, y: offsetY + 86.1571),
                CGPoint(x: offsetX + 181.8721, y: offsetY + 86.1571),
                CGPoint(x: offsetX + 183.454, y: offsetY + 86.1571),
                CGPoint(x: offsetX + 184.9699, y: offsetY + 86.1571),
                CGPoint(x: offsetX + 186.4859, y: offsetY + 86.0251)
            ],
            [
                CGPoint(x: offsetX + 244.4879, y: offsetY + 59.2219),
                CGPoint(x: offsetX + 243.7629, y: offsetY + 63.7111),
                CGPoint(x: offsetX + 243.7629, y: offsetY + 70.4449),
                CGPoint(x: offsetX + 243.7629, y: offsetY + 78.0369),
                CGPoint(x: offsetX + 243.4993, y: offsetY + 86.7513)
            ],
            [
                CGPoint(x: offsetX + 233.283, y: offsetY + 57.0433),
                CGPoint(x: offsetX + 232.8216, y: offsetY + 54.9308),
                CGPoint(x: offsetX + 236.974, y: offsetY + 53.7424),
                CGPoint(x: offsetX + 245.7402, y: offsetY + 53.0823),
                CGPoint(x: offsetX + 257.5384, y: offsetY + 53.5444),
                CGPoint(x: offsetX + 266.766, y: offsetY + 57.5715),
                CGPoint(x: offsetX + 271.3798, y: offsetY + 63.249),
                CGPoint(x: offsetX + 271.2479, y: offsetY + 70.907),
                CGPoint(x: offsetX + 267.0296, y: offsetY + 77.4428),
                CGPoint(x: offsetX + 258.8566, y: offsetY + 83.6484),
                CGPoint(x: offsetX + 248.7722, y: offsetY + 87.2134),
                CGPoint(x: offsetX + 244.9493, y: offsetY + 87.3454)
            ]
        ]
    }

    private func latestRhythmLooseCThenFragmentedDPointSets(offsetX: CGFloat, offsetY: CGFloat) -> [[CGPoint]] {
        [
            [
                CGPoint(x: offsetX + 67.8516, y: offsetY + 23.5995),
                CGPoint(x: offsetX + 65.9402, y: offsetY + 24.3257),
                CGPoint(x: offsetX + 64.0287, y: offsetY + 26.3062),
                CGPoint(x: offsetX + 62.3150, y: offsetY + 28.2867),
                CGPoint(x: offsetX + 60.6013, y: offsetY + 30.5313),
                CGPoint(x: offsetX + 59.7445, y: offsetY + 31.8517),
                CGPoint(x: offsetX + 58.9536, y: offsetY + 33.3041),
                CGPoint(x: offsetX + 58.2285, y: offsetY + 34.6905),
                CGPoint(x: offsetX + 57.5035, y: offsetY + 36.2749),
                CGPoint(x: offsetX + 56.7785, y: offsetY + 38.9816),
                CGPoint(x: offsetX + 56.7126, y: offsetY + 41.3582),
                CGPoint(x: offsetX + 57.0421, y: offsetY + 43.4048),
                CGPoint(x: offsetX + 58.4263, y: offsetY + 44.7251),
                CGPoint(x: offsetX + 60.3377, y: offsetY + 45.5833),
                CGPoint(x: offsetX + 62.6446, y: offsetY + 46.1775),
                CGPoint(x: offsetX + 64.9515, y: offsetY + 46.3755),
                CGPoint(x: offsetX + 68.3789, y: offsetY + 46.3755),
                CGPoint(x: offsetX + 70.4880, y: offsetY + 45.9794)
            ],
            [
                CGPoint(x: offsetX + 113.9896, y: offsetY + 26.2402),
                CGPoint(x: offsetX + 114.4509, y: offsetY + 28.1547),
                CGPoint(x: offsetX + 114.4509, y: offsetY + 30.2012),
                CGPoint(x: offsetX + 114.4509, y: offsetY + 32.6439),
                CGPoint(x: offsetX + 114.2532, y: offsetY + 35.4166),
                CGPoint(x: offsetX + 114.1214, y: offsetY + 38.2554),
                CGPoint(x: offsetX + 114.0555, y: offsetY + 42.4145),
                CGPoint(x: offsetX + 114.0555, y: offsetY + 45.1872),
                CGPoint(x: offsetX + 114.0555, y: offsetY + 45.8474)
            ],
            [
                CGPoint(x: offsetX + 113.0668, y: offsetY + 25.9101),
                CGPoint(x: offsetX + 113.9896, y: offsetY + 24.5237),
                CGPoint(x: offsetX + 115.9010, y: offsetY + 23.7975),
                CGPoint(x: offsetX + 117.9442, y: offsetY + 23.1374),
                CGPoint(x: offsetX + 120.7125, y: offsetY + 22.3451),
                CGPoint(x: offsetX + 122.1626, y: offsetY + 21.8830),
                CGPoint(x: offsetX + 123.6126, y: offsetY + 21.4209),
                CGPoint(x: offsetX + 125.1286, y: offsetY + 20.9588),
                CGPoint(x: offsetX + 126.5786, y: offsetY + 20.4967),
                CGPoint(x: offsetX + 128.0287, y: offsetY + 19.9685)
            ],
            [
                CGPoint(x: offsetX + 115.2419, y: offsetY + 36.9350),
                CGPoint(x: offsetX + 116.9556, y: offsetY + 36.9350),
                CGPoint(x: offsetX + 119.3943, y: offsetY + 36.9350),
                CGPoint(x: offsetX + 121.4375, y: offsetY + 36.8690),
                CGPoint(x: offsetX + 123.6785, y: offsetY + 36.6050),
                CGPoint(x: offsetX + 126.2491, y: offsetY + 36.4069),
                CGPoint(x: offsetX + 128.8855, y: offsetY + 36.1428)
            ]
        ]
    }

    private func latestRhythmCloseCThenFragmentedFPointSets(offsetX: CGFloat, offsetY: CGFloat) -> [[CGPoint]] {
        [
            [
                CGPoint(x: offsetX + 65.4788, y: offsetY + 16.6676),
                CGPoint(x: offsetX + 64.5560, y: offsetY + 17.9220),
                CGPoint(x: offsetX + 62.7105, y: offsetY + 19.5724),
                CGPoint(x: offsetX + 60.9968, y: offsetY + 21.4869),
                CGPoint(x: offsetX + 59.9422, y: offsetY + 22.8073),
                CGPoint(x: offsetX + 58.8876, y: offsetY + 24.3917),
                CGPoint(x: offsetX + 57.7012, y: offsetY + 26.2402),
                CGPoint(x: offsetX + 56.5807, y: offsetY + 28.2867),
                CGPoint(x: offsetX + 55.4602, y: offsetY + 30.5313),
                CGPoint(x: offsetX + 54.3398, y: offsetY + 33.1060),
                CGPoint(x: offsetX + 53.5488, y: offsetY + 35.2846),
                CGPoint(x: offsetX + 52.9556, y: offsetY + 37.3972),
                CGPoint(x: offsetX + 52.6261, y: offsetY + 39.2456),
                CGPoint(x: offsetX + 52.6261, y: offsetY + 43.0747),
                CGPoint(x: offsetX + 53.9443, y: offsetY + 43.9329),
                CGPoint(x: offsetX + 56.0534, y: offsetY + 44.1310),
                CGPoint(x: offsetX + 58.9536, y: offsetY + 44.1310),
                CGPoint(x: offsetX + 60.4695, y: offsetY + 43.8669),
                CGPoint(x: offsetX + 62.0514, y: offsetY + 43.4048),
                CGPoint(x: offsetX + 63.6992, y: offsetY + 42.8766),
                CGPoint(x: offsetX + 65.2810, y: offsetY + 42.2825),
                CGPoint(x: offsetX + 66.9288, y: offsetY + 41.6223),
                CGPoint(x: offsetX + 68.6425, y: offsetY + 40.9621),
                CGPoint(x: offsetX + 70.0267, y: offsetY + 40.3679),
                CGPoint(x: offsetX + 72.3995, y: offsetY + 39.4437),
                CGPoint(x: offsetX + 74.1132, y: offsetY + 38.6515)
            ],
            [
                CGPoint(x: offsetX + 107.5302, y: offsetY + 23.7975),
                CGPoint(x: offsetX + 106.8711, y: offsetY + 20.7607),
                CGPoint(x: offsetX + 106.8052, y: offsetY + 22.5432),
                CGPoint(x: offsetX + 107.0689, y: offsetY + 24.5898),
                CGPoint(x: offsetX + 107.5302, y: offsetY + 27.0984),
                CGPoint(x: offsetX + 107.9916, y: offsetY + 29.8712),
                CGPoint(x: offsetX + 108.1894, y: offsetY + 31.5216),
                CGPoint(x: offsetX + 108.5848, y: offsetY + 34.1623),
                CGPoint(x: offsetX + 108.9803, y: offsetY + 36.6050),
                CGPoint(x: offsetX + 109.5076, y: offsetY + 39.5097),
                CGPoint(x: offsetX + 109.9031, y: offsetY + 41.2262)
            ],
            [
                CGPoint(x: offsetX + 109.2439, y: offsetY + 20.9588),
                CGPoint(x: offsetX + 108.7826, y: offsetY + 19.5064),
                CGPoint(x: offsetX + 111.6827, y: offsetY + 18.4501),
                CGPoint(x: offsetX + 113.7918, y: offsetY + 17.7899),
                CGPoint(x: offsetX + 117.2192, y: offsetY + 16.9317),
                CGPoint(x: offsetX + 119.6579, y: offsetY + 16.4696),
                CGPoint(x: offsetX + 121.6353, y: offsetY + 16.2715),
                CGPoint(x: offsetX + 123.2172, y: offsetY + 16.2715),
                CGPoint(x: offsetX + 124.4695, y: offsetY + 16.2055)
            ],
            [
                CGPoint(x: offsetX + 111.0235, y: offsetY + 30.4653),
                CGPoint(x: offsetX + 112.9350, y: offsetY + 30.4653),
                CGPoint(x: offsetX + 116.1646, y: offsetY + 29.2770),
                CGPoint(x: offsetX + 118.1420, y: offsetY + 28.6168),
                CGPoint(x: offsetX + 122.4921, y: offsetY + 27.2965)
            ]
        ]
    }

    private func repeatDeviceABCDPointSets(offsetX: CGFloat, offsetY: CGFloat) -> [[CGPoint]] {
        let aStrokes: [[CGPoint]] = [
            [
                CGPoint(x: offsetX + 34.4283, y: offsetY + 58.4297),
                CGPoint(x: offsetX + 31.5941, y: offsetY + 64.6353),
                CGPoint(x: offsetX + 28.5622, y: offsetY + 72.4915),
                CGPoint(x: offsetX + 25.1348, y: offsetY + 80.0175),
                CGPoint(x: offsetX + 21.9052, y: offsetY + 86.8173)
            ],
            [
                CGPoint(x: offsetX + 37.2625, y: offsetY + 53.4784),
                CGPoint(x: offsetX + 39.1739, y: offsetY + 60.2122),
                CGPoint(x: offsetX + 42.4036, y: offsetY + 68.2003),
                CGPoint(x: offsetX + 45.8969, y: offsetY + 77.1787),
                CGPoint(x: offsetX + 49.1925, y: offsetY + 86.2231),
                CGPoint(x: offsetX + 52.3562, y: offsetY + 98.7665)
            ],
            [
                CGPoint(x: offsetX + 29.0236, y: offsetY + 79.0932),
                CGPoint(x: offsetX + 35.2852, y: offsetY + 76.1224),
                CGPoint(x: offsetX + 42.9968, y: offsetY + 74.7360),
                CGPoint(x: offsetX + 48.6652, y: offsetY + 74.2079)
            ]
        ]
        let bStrokes: [[CGPoint]] = [
            [
                CGPoint(x: offsetX + 96.3850, y: offsetY + 69.5867),
                CGPoint(x: offsetX + 96.4509, y: offsetY + 75.0001),
                CGPoint(x: offsetX + 96.4509, y: offsetY + 82.0640),
                CGPoint(x: offsetX + 96.4509, y: offsetY + 88.9959),
                CGPoint(x: offsetX + 96.4509, y: offsetY + 93.7491)
            ],
            [
                CGPoint(x: offsetX + 90.3871, y: offsetY + 66.1538),
                CGPoint(x: offsetX + 94.6054, y: offsetY + 61.4005),
                CGPoint(x: offsetX + 108.1832, y: offsetY + 58.2317),
                CGPoint(x: offsetX + 118.3335, y: offsetY + 57.6375),
                CGPoint(x: offsetX + 112.1378, y: offsetY + 62.8529),
                CGPoint(x: offsetX + 99.0215, y: offsetY + 72.2274),
                CGPoint(x: offsetX + 108.5786, y: offsetY + 75.4622),
                CGPoint(x: offsetX + 119.7177, y: offsetY + 79.0272),
                CGPoint(x: offsetX + 122.2223, y: offsetY + 85.2989),
                CGPoint(x: offsetX + 114.4448, y: offsetY + 93.7491),
                CGPoint(x: offsetX + 104.0966, y: offsetY + 99.3606),
                CGPoint(x: offsetX + 94.9350, y: offsetY + 100.5490)
            ]
        ]

        return aStrokes + bStrokes + repeatDeviceCThenDetachedDPointSets(offsetX: offsetX, offsetY: offsetY)
    }

    private func transformedTemplatePointSets(
        _ text: String,
        offsetX: CGFloat,
        offsetY: CGFloat,
        scale: CGFloat
    ) throws -> [[CGPoint]] {
        let template = try XCTUnwrap(
            ChordGlyphTemplateLibrary.initialTemplates.first { $0.text == text },
            "Missing template \(text)"
        )

        return template.strokes.map { stroke in
            stroke.points.map { point in
                CGPoint(
                    x: offsetX + CGFloat(point.x) * scale,
                    y: offsetY + CGFloat(point.y) * scale
                )
            }
        }
    }

    private func stroke(
        points: [CGPoint],
        creationDate: Date,
        color: UIColor = .black,
        size: CGSize = CGSize(width: 2, height: 2),
        transform: CGAffineTransform = .identity,
        mask: UIBezierPath? = nil,
        randomSeed: UInt32 = 0
    ) -> PKStroke {
        let controlPoints = points.enumerated().map { index, point in
            PKStrokePoint(
                location: point,
                timeOffset: TimeInterval(index) * 0.05,
                size: size,
                opacity: 1,
                force: 1,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        return PKStroke(
            ink: PKInk(.pen, color: color),
            path: PKStrokePath(controlPoints: controlPoints, creationDate: creationDate),
            transform: transform,
            mask: mask,
            randomSeed: randomSeed
        )
    }

    @MainActor
    private func waitForMainRunLoop(
        timeout: TimeInterval = 2,
        condition: () -> Bool
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }
}
#endif
