#if canImport(UIKit) && canImport(PencilKit)
import CoreGraphics
import PencilKit
import UIKit
import XCTest
@testable import iChart

/// Component-level mixed-ink preparation and real-reader checks. The requested
/// half-lane behavior is distinct from the diagnostic matrix of the baseline
/// 0.62 ordinary / 0.88 wider-stroke coverage contract. These are controlled
/// source replays, not a claim about fresh physical handwriting accuracy.
final class ChordInkBarlineHeightContractTests: XCTestCase {
    func testHalfLaneDividersSeparateRealChordsInBothDirectionsPositionsKindsAndStyles() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for position in Position.allCases {
                for upward in [false, true] {
                    for kind in [DraftBarlineKind.single, .double] {
                        let sample = try mixedSample(height: 0.50, position: position,
                            upward: upward, kind: kind, fixture: fixture)
                        let prepared = prepare(sample.drawing, fixture: fixture)
                        let context = "\(style) half-lane \(position) upward=\(upward) \(kind)"
                        XCTAssertEqual(prepared.barlines.count, 1, context)
                        XCTAssertEqual(prepared.barlines.first?.kind, kind, context)
                        XCTAssertEqual(Set(prepared.barlines.flatMap(\.ownedSourceStrokeIndices)), sample.barIndices, context)
                        try assertChordTargets(prepared, sample: sample, context: context)
                        try assertExactPartition(prepared, drawing: sample.drawing, context: context)
                    }
                }
            }
        }
    }

    func testPartialHeightMatrixReportsAcceptanceWithoutPromisingEveryLength() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for height: CGFloat in [0.35, 0.50, 0.65, 0.90] {
                for position in Position.allCases {
                    for upward in [false, true] {
                        for kind in [DraftBarlineKind.single, .double] {
                            let sample = try mixedSample(height: height, position: position,
                                upward: upward, kind: kind, fixture: fixture)
                            let prepared = prepare(sample.drawing, fixture: fixture)
                            let targetCount: Int
                            if case .ready(let targets, _) = prepared.outcome { targetCount = targets.count }
                            else { targetCount = 0 }
                            print("BARLINE_HEIGHT_MATRIX", style.rawValue, "requestedHeight", height,
                                "laneHeight", fixture.lane.height, "position", position,
                                "upward", upward, "kind", kind, "bars", prepared.barlines.count,
                                "coverage", prepared.barlines.map(\.metrics.laneCoverage),
                                "owners", prepared.barlines.map { $0.ownedSourceStrokeIndices.sorted() },
                                "chordTargets", targetCount)
                            // Preserve the previously supported ordinary-height
                            // band. The shorter rows are observations; the
                            // separate half-lane test specifies the new goal.
                            if height >= 0.65 {
                                XCTAssertEqual(prepared.barlines.count, 1)
                                XCTAssertEqual(prepared.barlines.first?.kind, kind)
                                XCTAssertEqual(Set(prepared.barlines.flatMap(\.ownedSourceStrokeIndices)), sample.barIndices)
                                try assertChordTargets(prepared, sample: sample,
                                    context: "\(style) existing ordinary coverage \(height) \(position) \(upward) \(kind)")
                            }
                            try assertExactPartition(prepared, drawing: sample.drawing,
                                context: "\(style) \(height) \(position) \(upward) \(kind)")
                        }
                    }
                }
            }
        }
    }

    func testFullLaneWideDividersRetainTheirExistingAllowanceInEitherDirection() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for upward in [false, true] {
                for slope: CGFloat in [-0.32, 0.32] {
                    let sample = try mixedSample(height: 0.90, position: .centered,
                        upward: upward, kind: .single, slope: slope, fixture: fixture)
                    let prepared = prepare(sample.drawing, fixture: fixture)
                    let context = "\(style) full-lane wide upward=\(upward) slope=\(slope)"
                    XCTAssertEqual(prepared.barlines.count, 1, context)
                    XCTAssertEqual(Set(prepared.barlines.flatMap(\.ownedSourceStrokeIndices)), sample.barIndices, context)
                    try assertChordTargets(prepared, sample: sample, context: context)
                    try assertExactPartition(prepared, drawing: sample.drawing, context: context)
                }
            }
        }
    }

    func testChordBodiesPercentAndSlashBassKeepTheirSourcesAtNormalWritingHeight() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for name in ["BCaptured01", "DCaptured01", "FCaptured01", "FSharpCaptured01", "BFlatCaptured01",
                         "ChordRepeatCaptured01", "GSlashBCaptured01"] {
                let document = try InkFixtureLoader.load(name, file: #filePath)
                let source = try captured(name, fraction: 0.38, fixture: fixture, start: 0)
                let drawing = try canonical(PKDrawing(strokes: source))
                let prepared = prepare(drawing, fixture: fixture)
                let sample = Sample(drawing: drawing, barIndices: [],
                    chords: [(Set(drawing.strokes.indices), document.expectedDisplayText)])
                let context = "\(style) normal-height genuine \(name)"
                XCTAssertTrue(prepared.barlines.isEmpty, context)
                try assertChordTargets(prepared, sample: sample, context: context, requiresExpectedRead: false)
                try assertExactPartition(prepared, drawing: drawing, context: context)
            }
        }
    }

    func testMaskedPartialChordStemsRemainChordSourceRatherThanShortBoundaries() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for name in ["BCaptured01", "FSharpCaptured01"] {
                let document = try InkFixtureLoader.load(name, file: #filePath)
                let source = try captured(name, fraction: 0.38, fixture: fixture, start: 0)
                let original = try XCTUnwrap(source.first)
                let visibleBand = CGRect(x: fixture.lane.minX - fixture.frame.minX - 10,
                    y: fixture.lane.midY - fixture.lane.height * 0.25 - fixture.frame.minY,
                    width: fixture.lane.width + 20, height: fixture.lane.height * 0.50)
                let clipped = PKStroke(ink: original.ink, path: original.path,
                    transform: original.transform, mask: UIBezierPath(rect: visibleBand))
                let drawing = try canonical(PKDrawing(strokes: [clipped] + Array(source.dropFirst())))
                let prepared = prepare(drawing, fixture: fixture)
                let sample = Sample(drawing: drawing, barIndices: [],
                    chords: [(Set(drawing.strokes.indices), document.expectedDisplayText)])
                let context = "\(style) bitmap-clipped \(name)"
                XCTAssertTrue(prepared.barlines.isEmpty,
                    "\(context): shortening a root stem with the eraser cannot turn it into a divider")
                try assertChordTargets(prepared, sample: sample, context: context, requiresExpectedRead: false)
                try assertExactPartition(prepared, drawing: drawing, context: context)
            }
        }
    }

    func testCompactFlaggedSevenRemainsChordSourceRatherThanBecomingShortDivider() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            let c = try captured("CCaptured01", fraction: 0.38, fixture: fixture, start: 0, height: 26)
            let bounds = PKDrawing(strokes: c).bounds.offsetBy(dx: fixture.frame.minX, dy: fixture.frame.minY)
            let left = bounds.maxX + 5
            let top = bounds.midY - 12
            // This ordinary narrow handwritten seven has a short top flag
            // followed by its descending diagonal. Its endpoints share x,
            // so endpoint angle alone misleadingly calls it vertical.
            let seven = stroke([CGPoint(x: left, y: top), CGPoint(x: left + 8, y: top),
                CGPoint(x: left, y: top + 24)], fixture: fixture, start: 0.06)
            let drawing = try canonical(PKDrawing(strokes: c + [seven]))
            let prepared = prepare(drawing, fixture: fixture)
            let context = "\(style) compact C plus flagged seven"
            print("BARLINE_HEIGHT_SEVEN_CONTROL", style.rawValue, "laneHeight", fixture.lane.height,
                "bars", prepared.barlines.map { "\($0.metrics):\($0.ownedSourceStrokeIndices.sorted())" })
            XCTAssertTrue(prepared.barlines.isEmpty,
                "\(context): a suffix flag must not be consumed as a new short measure boundary")
            let sample = Sample(drawing: drawing, barIndices: [],
                chords: [(Set(drawing.strokes.indices), "C7")])
            try assertChordTargets(prepared, sample: sample, context: context, requiresExpectedRead: false)
            try assertExactPartition(prepared, drawing: drawing, context: context)
        }
    }

    func testGentlyWavyHalfLaneSeparatorsKeepTheirOwnSourcesInEitherDirection() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for upward in [false, true] {
                let c = try captured("CCaptured01", fraction: 0.12, fixture: fixture, start: 0)
                let g = try captured("GCaptured01", fraction: 0.67, fixture: fixture, start: 0.12)
                let height = fixture.lane.height * 0.50
                let center = fixture.lane.minX + fixture.lane.width * 0.45
                let top = fixture.lane.midY - height / 2
                let points = [CGPoint(x: center, y: top),
                    CGPoint(x: center + 1.2, y: top + height * 0.25),
                    CGPoint(x: center - 1.2, y: top + height * 0.50),
                    CGPoint(x: center + 1.2, y: top + height * 0.75),
                    CGPoint(x: center, y: top + height)]
                let bar = stroke(upward ? Array(points.reversed()) : points, fixture: fixture, start: 0.06)
                let drawing = try canonical(PKDrawing(strokes: c + [bar] + g))
                let prepared = prepare(drawing, fixture: fixture)
                let sample = Sample(drawing: drawing, barIndices: [c.count],
                    chords: [(Set(0..<c.count), "C"), (Set((c.count + 1)..<drawing.strokes.count), "G")])
                let context = "\(style) gently wavy half-lane upward=\(upward)"
                XCTAssertEqual(prepared.barlines.count, 1, context)
                XCTAssertEqual(Set(prepared.barlines.flatMap(\.ownedSourceStrokeIndices)), sample.barIndices, context)
                try assertChordTargets(prepared, sample: sample, context: context)
                try assertExactPartition(prepared, drawing: drawing, context: context)
            }
        }
    }

    func testHalfLaneOpeningAndClosingBarsCreateOneBlankMeasureWithoutChordInk() throws {
        for style in styles {
            let fixture = try makeFixture(style)
            for upward in [false, true] {
                for kind in [DraftBarlineKind.single, .double] {
                    var strokes: [PKStroke] = []
                    for (index, fraction) in [CGFloat(0.20), 0.75].enumerated() {
                        strokes.append(divider(height: 0.50, position: .centered, upward: upward,
                            slope: 0, fixture: fixture, fraction: fraction, offset: 0,
                            start: Double(index) * 0.12))
                        if kind == .double {
                            strokes.append(divider(height: 0.50, position: .centered, upward: upward,
                                slope: 0, fixture: fixture, fraction: fraction, offset: 7,
                                start: Double(index) * 0.12 + 0.06))
                        }
                    }
                    let drawing = try canonical(PKDrawing(strokes: strokes))
                    let prepared = prepare(drawing, fixture: fixture)
                    let context = "\(style) blank half-lane \(kind) upward=\(upward)"
                    XCTAssertEqual(prepared.barlines.map(\.kind), [kind, kind], context)
                    XCTAssertEqual(prepared.recognitionStrokeCount, 0, context)
                    XCTAssertEqual(Set(prepared.barlines.flatMap(\.ownedSourceStrokeIndices)), Set(strokes.indices), context)
                    try assertExactPartition(prepared, drawing: drawing, context: context)
                    var chart = fixture.chart
                    _ = chart.setPageHandwrittenChordDrawing(drawing.dataRepresentation(),
                        coordinateSpace: .init(size: fixture.frame.size))
                    let state = ChordPreviewState(draftBarlines: prepared.barlines,
                        layoutPageSize: fixture.layout.pageBounds.size)
                    let result = chart.commitChordInkDraftBatch(state)
                    XCTAssertFalse(result.didRejectIncompleteSourceCoverage, context)
                    XCTAssertTrue(result.unresolvedDraftIDs.isEmpty, context)
                    XCTAssertEqual(result.renderedBarlineCount, 2, context)
                    XCTAssertEqual(result.renderedChordCount, 0, context)
                    XCTAssertNil(chart.pageHandwrittenChordData, context)
                    // Done finishes the writing row and removes its still-
                    // open tail placeholder; committing the two boundaries
                    // alone deliberately leaves that writing continuation.
                    XCTAssertTrue(chart.finishPaperWritingRows(), context)
                    let row = chart.measures.filter { $0.paperLayout?.rowIndex == 0 }
                    XCTAssertEqual(row.count, 1, context)
                    XCTAssertEqual(row.first?.paperLayout?.leadingBarline, kind == .double ? .double : .single, context)
                    XCTAssertEqual(row.first?.barlineAfter, kind == .double ? .double : .single, context)
                    let expectedOffset = kind == .double ? 3.5 / fixture.lane.width : 0
                    XCTAssertEqual(try XCTUnwrap(row.first?.paperLayout).startFraction,
                        Double(0.20 + expectedOffset), accuracy: 0.001, context)
                    XCTAssertEqual(try XCTUnwrap(row.first?.paperLayout).endFraction,
                        Double(0.75 + expectedOffset), accuracy: 0.001, context)
                    let reopened = try ChartPersistenceCoders.decoder.decode(Chart.self,
                        from: ChartPersistenceCoders.encoder.encode(chart))
                    XCTAssertEqual(reopened, chart, context)
                }
            }
        }
    }

    func testCompactPublicLaneHalfHeightAndStandardLaneAbsoluteFloorStaySeparate() throws {
        for scale in [0.55, 1.0] {
            let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: scale)
            let expectedLaneHeight: CGFloat = scale == 0.55 ? 40 : 48
            XCTAssertEqual(fixture.lane.height, expectedLaneHeight, accuracy: 0.001,
                "Use the public padded detector lane, not its inner 32/40pt band")
            for height: CGFloat in [19.99, 20, 21.99, 22] {
                for upward in [false, true] {
                    let stroke = rawDivider(height: height, fixture: fixture, upward: upward)
                    let result = ChordDraftBarlineRecognizer.recognize(strokes: [stroke],
                        chordFrame: fixture.frame, pageLayout: fixture.layout)
                    let expected = height >= (scale == 0.55 ? 20 : 22)
                    let context = "spacing=\(scale) publicLane=\(fixture.lane.height) height=\(height) upward=\(upward)"
                    XCTAssertEqual(result.barlines.count, expected ? 1 : 0, context)
                    XCTAssertEqual(result.strokeIndices, expected ? Set([0]) : Set<Int>(), context)
                    XCTAssertNil(ChordDraftBarlineRecognizer.candidate(for: stroke,
                        chordFrame: fixture.frame, pageLayout: fixture.layout),
                        "\(context): strict ending hypotheses keep the prior height and coverage gates")
                    if expected {
                        XCTAssertTrue(try XCTUnwrap(result.barlines.first).requiresCompleteUnmaskedSource, context)
                    }
                }
            }
        }
    }

    func testCompactNewHeightBandKeepsTouchingAndDetachedChordStemsWithTheirBodies() throws {
        let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: 0.55)
        for height: CGFloat in [20, 21.99] {
            for upward in [false, true] {
                let stem = rawDivider(height: height, fixture: fixture, upward: upward)
                let x = (stem.bounds.minX + stem.bounds.maxX) / 2
                let top = stem.bounds.minY
                let bottom = stem.bounds.maxY
                for gap in [0.0, Double(height) * 0.08] {
                    let body = InkStroke(points: [
                        InkPoint(x: x + gap, y: top),
                        InkPoint(x: x + Double(height) * 0.65, y: top + Double(height) * 0.23),
                        InkPoint(x: x + gap, y: top + Double(height) * 0.50),
                        InkPoint(x: x + Double(height) * 0.65, y: top + Double(height) * 0.77),
                        InkPoint(x: x + gap, y: bottom)
                    ])
                    for strokes in [[stem, body], [body, stem]] {
                        let before = strokes
                        let result = ChordDraftBarlineRecognizer.recognize(strokes: strokes,
                            chordFrame: fixture.frame, pageLayout: fixture.layout)
                        XCTAssertTrue(result.barlines.isEmpty, "height=\(height) gap=\(gap) upward=\(upward)")
                        XCTAssertTrue(result.strokeIndices.isEmpty)
                        XCTAssertEqual(strokes, before, "Structural checks cannot change chord source")
                    }
                }
            }
        }
    }

    func testCompactNewHeightBandRetainsFlagLinearityAndSlantRejections() throws {
        let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: 0.55)
        for height: CGFloat in [20, 21.99] {
            let x = fixture.lane.midX - fixture.frame.minX
            let top = fixture.lane.midY - height / 2 - fixture.frame.minY
            let cases = [
                // Endpoint angle alone calls the flagged seven vertical.
                [CGPoint(x: x, y: top), CGPoint(x: x + height / 3, y: top), CGPoint(x: x, y: top + height)],
                // A bent stem keeps ordinary shape but fails short-divider linearity.
                [CGPoint(x: x, y: top), CGPoint(x: x + height * 0.40, y: top + height / 2), CGPoint(x: x, y: top + height)],
                // Existing wide/slanted allowances still require their old lane coverage.
                [CGPoint(x: x, y: top), CGPoint(x: x + height * 0.35, y: top + height)]
            ]
            for points in cases {
                for upward in [false, true] {
                    let ordered = upward ? Array(points.reversed()) : points
                    let stroke = InkStroke(points: ordered.map { InkPoint(x: Double($0.x), y: Double($0.y)) })
                    let result = ChordDraftBarlineRecognizer.recognize(strokes: [stroke],
                        chordFrame: fixture.frame, pageLayout: fixture.layout)
                    XCTAssertTrue(result.barlines.isEmpty, "height=\(height) upward=\(upward) points=\(points)")
                    XCTAssertTrue(result.strokeIndices.isEmpty)
                }
            }
        }
    }

    func testCompactDoubleDividerSpacingKeepsItsBoundAndStandardAllowance() throws {
        for scale in [0.55, 1.0] {
            let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: scale)
            let heights: [CGFloat] = scale == 0.55 ? [20, 21.99] : [24]
            for height in heights {
                for upward in [false, true] {
                    let first = rawDivider(height: height, fixture: fixture, upward: upward)
                    for gap in [7.0, 7.6] {
                        let second = InkStroke(points: first.points.map {
                            InkPoint(x: $0.x + gap, y: $0.y, timeOffset: $0.timeOffset)
                        })
                        let result = ChordDraftBarlineRecognizer.recognize(strokes: [first, second],
                            chordFrame: fixture.frame, pageLayout: fixture.layout)
                        let expectsDouble = scale == 1.0 || gap == 7.0
                        XCTAssertEqual(result.barlines.map(\.kind),
                            expectsDouble ? [.double] : [.single, .single],
                            "spacing=\(scale) height=\(height) gap=\(gap) upward=\(upward)")
                        XCTAssertEqual(result.strokeIndices, [0, 1])
                        XCTAssertEqual(Set(result.barlines.flatMap(\.ownedSourceStrokeIndices)), [0, 1])
                    }
                }
            }
        }
    }

    func testCompactHalfLaneEligibilityUsesOnlyCanonicalEndpointRoundingBudget() throws {
        let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: 0.55)
        let standard = try makeFixture(.rhythmSectionSheet, spacingScale: 1.0)
        XCTAssertEqual(fixture.lane.height, 40, accuracy: 0.001)
        XCTAssertEqual(standard.lane.height, 48, accuracy: 0.001)
        let x = Double(fixture.lane.midX - fixture.frame.minX)
        let idealTop = Double(fixture.lane.minY + fixture.lane.height * 0.02 - fixture.frame.minY)
        let canonicalTop = Float(idealTop)
        let canonicalBottom = Float(idealTop + 20)
        let canonicalHeight = Double(canonicalBottom) - Double(canonicalTop)
        let roundingBudget = (Double(canonicalTop.ulp) + Double(canonicalBottom.ulp)) / 2
        XCTAssertEqual(canonicalHeight, 19.999999284744263, accuracy: 0.000000000001,
            "Retain the actual upper-position canonical endpoint regression")
        XCTAssertLessThan(canonicalHeight, 20)
        XCTAssertLessThanOrEqual(20 - canonicalHeight, roundingBudget)
        XCTAssertNotEqual(Double(canonicalTop), idealTop,
            "The off-grid control must remain ordinary Double geometry")
        let standardCanonicalBottom = Float(idealTop + 22)
        let standardCanonicalHeight = Double(standardCanonicalBottom) - Double(canonicalTop)
        XCTAssertEqual(standardCanonicalHeight, 21.999999284744263, accuracy: 0.000000000001)
        XCTAssertLessThan(standardCanonicalHeight, 22)
        XCTAssertGreaterThanOrEqual(standardCanonicalHeight / Double(standard.lane.height), 0.45,
            "The standard-lane control must pass short-divider coverage and isolate the exact 22pt height floor")
        let standardX = Double(standard.lane.midX - standard.frame.minX)
        for upward in [false, true] {
            let points = [InkPoint(x: standardX, y: Double(canonicalTop)),
                          InkPoint(x: standardX, y: Double(standardCanonicalBottom))]
            let stroke = InkStroke(points: upward ? Array(points.reversed()) : points)
            XCTAssertTrue(ChordDraftBarlineRecognizer.recognize(strokes: [stroke],
                chordFrame: standard.frame, pageLayout: standard.layout).barlines.isEmpty,
                "The Float32 height budget cannot relax a standard lane's exact 22pt floor")
        }
        let cases: [(top: Double, bottom: Double, accepts: Bool)] = [
            (Double(canonicalTop), Double(canonicalBottom), true),
            // One more Float32 step is outside the measured two-endpoint bound.
            (Double(canonicalTop), Double(canonicalBottom.nextDown), false),
            // Matching the deficit with noncanonical Double endpoints earns no budget.
            (idealTop, idealTop + canonicalHeight, false),
            (Double(canonicalTop), Double(Float(idealTop + 19.99)), false)
        ]
        for sample in cases {
            for upward in [false, true] {
                let points = [InkPoint(x: x, y: sample.top), InkPoint(x: x, y: sample.bottom)]
                let stroke = InkStroke(points: upward ? Array(points.reversed()) : points)
                let result = ChordDraftBarlineRecognizer.recognize(strokes: [stroke],
                    chordFrame: fixture.frame, pageLayout: fixture.layout)
                XCTAssertEqual(result.barlines.count, sample.accepts ? 1 : 0,
                    "height=\(stroke.bounds.height) accepts=\(sample.accepts) upward=\(upward)")
                XCTAssertEqual(result.strokeIndices, sample.accepts ? Set([0]) : Set<Int>())
                XCTAssertNil(ChordDraftBarlineRecognizer.candidate(for: stroke,
                    chordFrame: fixture.frame, pageLayout: fixture.layout),
                    "Strict ending hypotheses retain the exact prior height gate")
                if sample.accepts {
                    XCTAssertTrue(try XCTUnwrap(result.barlines.first).requiresCompleteUnmaskedSource)
                    XCTAssertEqual(try XCTUnwrap(result.barlines.first).metrics.height, stroke.bounds.height,
                        "Comparison tolerance must not modify source or gesture geometry")
                    let standardX = Double(standard.lane.midX - standard.frame.minX)
                    let standardStroke = InkStroke(points: stroke.points.map {
                        InkPoint(x: standardX, y: $0.y, timeOffset: $0.timeOffset)
                    })
                    XCTAssertTrue(ChordDraftBarlineRecognizer.recognize(strokes: [standardStroke],
                        chordFrame: standard.frame, pageLayout: standard.layout).barlines.isEmpty,
                        "A standard public lane retains its exact 22pt floor on the same Float32 endpoints")
                }
            }
        }
    }

    func testCompactMixedHeightDoubleDividersRetainBoundedSpacingAndAllSources() throws {
        let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: 0.55)
        for tallerHeight: CGFloat in [22, 24, 26] {
            for shortOnLeft in [false, true] {
                for shortUpward in [false, true] {
                    for tallerUpward in [false, true] {
                        for gap in [7.0, 7.6] {
                            let short = rawDivider(height: 20, fixture: fixture, upward: shortUpward)
                            let taller = rawDivider(height: tallerHeight, fixture: fixture, upward: tallerUpward)
                            let shiftedShort = translatedDivider(short, x: shortOnLeft ? 0 : gap)
                            let shiftedTaller = translatedDivider(taller, x: shortOnLeft ? gap : 0)
                            for strokes in [[shiftedShort, shiftedTaller], [shiftedTaller, shiftedShort]] {
                                let before = strokes
                                let result = ChordDraftBarlineRecognizer.recognize(strokes: strokes,
                                    chordFrame: fixture.frame, pageLayout: fixture.layout)
                                let expectedKinds: [DraftBarlineKind] = gap == 7 ? [.double] : [.single, .single]
                                XCTAssertEqual(result.barlines.map(\.kind), expectedKinds,
                                    "taller=\(tallerHeight) shortOnLeft=\(shortOnLeft) gap=\(gap) shortUp=\(shortUpward) tallerUp=\(tallerUpward)")
                                guard result.barlines.map(\.kind) == expectedKinds else { continue }
                                XCTAssertEqual(result.strokeIndices, [0, 1])
                                XCTAssertEqual(Set(result.barlines.flatMap(\.ownedSourceStrokeIndices)), [0, 1])
                                XCTAssertEqual(strokes, before)
                                if gap == 7 {
                                    let barline = try XCTUnwrap(result.barlines.first)
                                    XCTAssertTrue(barline.requiresCompleteUnmaskedSource)
                                    XCTAssertEqual(Set(barline.sourceStrokeGeometry), Set(strokes),
                                        "A mixed-height double must retain the exact complete source pair")
                                }
                            }
                        }
                    }
                }
            }
        }
        // Ordinary pairs keep their exact old min-height distance policy.
        let ordinaryCases: [(first: CGFloat, second: CGFloat, gap: Double, doubles: Bool)] = [
            (22, 24, 7, true), (22, 24, 7.6, false), (24, 24, 7.6, true)
        ]
        for sample in ordinaryCases {
            let first = rawDivider(height: sample.first, fixture: fixture, upward: false)
            let second = translatedDivider(rawDivider(height: sample.second, fixture: fixture, upward: true), x: sample.gap)
            for strokes in [[first, second], [second, first]] {
                let result = ChordDraftBarlineRecognizer.recognize(strokes: strokes,
                    chordFrame: fixture.frame, pageLayout: fixture.layout)
                XCTAssertEqual(result.barlines.map(\.kind), sample.doubles ? [.double] : [.single, .single])
                XCTAssertEqual(result.strokeIndices, [0, 1])
            }
        }
    }

    func testMaskedTallerLegRejectsWholeCompactMixedHeightDoubleInEitherSourceOrder() throws {
        let fixture = try makeFixture(.rhythmSectionSheet, spacingScale: 0.55)
        for tallerHeight: CGFloat in [22, 26] {
            for shortOnLeft in [false, true] {
                for upward in [false, true] {
                    let short = divider(height: 20 / fixture.lane.height, position: .centered,
                        upward: upward, slope: 0, fixture: fixture, offset: shortOnLeft ? 0 : 7, start: 0)
                    let taller = divider(height: tallerHeight / fixture.lane.height, position: .centered,
                        upward: !upward, slope: 0, fixture: fixture, offset: shortOnLeft ? 7 : 0, start: 0.06)
                    let maskedTaller = PKStroke(ink: taller.ink, path: taller.path,
                        transform: taller.transform, mask: UIBezierPath(rect: taller.renderBounds.insetBy(dx: -4, dy: -4)))
                    for tallerFirst in [false, true] {
                        let ordered = tallerFirst ? [maskedTaller, short] : [short, maskedTaller]
                        let source = try canonical(PKDrawing(strokes: ordered))
                        let maskedIndex = tallerFirst ? 0 : 1
                        let shortIndex = tallerFirst ? 1 : 0
                        XCTAssertNotNil(source.strokes[maskedIndex].mask,
                            "The ordinary-height control must retain real canonical mask provenance")
                        XCTAssertEqual(PencilKitInkAdapter.visibleStrokeFragments(from: source.strokes[maskedIndex]).count, 1)
                        let context = ChordInkDraftVisibleStrokePolicy.structuralVisibleDrawingContext(from: source,
                            chordFrame: fixture.frame, pageLayout: fixture.layout)
                        XCTAssertEqual(context.originalStrokeIndices, [0, 1])
                        XCTAssertEqual(context.unmaskedSourceStrokeIndices, [shortIndex])
                        let visible = PencilKitInkAdapter.inkStrokes(from: context.drawing)
                        guard visible.count == 2 else {
                            XCTFail("The full-envelope mask must keep exactly one visible fragment per original stroke")
                            continue
                        }
                        let raw = ChordDraftBarlineRecognizer.recognize(strokes: visible,
                            chordFrame: fixture.frame, pageLayout: fixture.layout)
                        XCTAssertEqual(raw.barlines.map(\.kind), [.double],
                            "Prove grouping reaches the complete-source guard before requiring rejection")
                        guard raw.barlines.count == 1, raw.barlines.first?.kind == .double else { continue }
                        XCTAssertEqual(raw.strokeIndices, [0, 1])
                        XCTAssertTrue(try XCTUnwrap(raw.barlines.first).requiresCompleteUnmaskedSource)
                        if tallerHeight == 26 {
                            XCTAssertGreaterThanOrEqual(visible[maskedIndex].bounds.height, 22,
                                "The ordinary partner must actually exceed the normal height floor")
                            let tallerAlone = ChordDraftBarlineRecognizer.recognize(strokes: [visible[maskedIndex]],
                                chordFrame: fixture.frame, pageLayout: fixture.layout)
                            XCTAssertEqual(tallerAlone.barlines.count, 1)
                            XCTAssertFalse(try XCTUnwrap(tallerAlone.barlines.first).requiresCompleteUnmaskedSource,
                                "The ordinary leg starts unflagged; the merged pair must inherit protection from the compact leg")
                        }
                        let safe = context.barlineRecognitionWithUnambiguousSourceStrokes(raw)
                        XCTAssertTrue(safe.barlines.isEmpty,
                            "A masked leg rejects the complete owned pair, without downgrading to an unmasked single")
                        XCTAssertTrue(safe.strokeIndices.isEmpty)
                        let prepared = prepare(source, fixture: fixture)
                        XCTAssertTrue(prepared.barlines.isEmpty,
                            "Preparation must retain both masked-pair sources instead of consuming an unmasked single")
                        XCTAssertEqual(prepared.recognitionStrokeCount, visible.count)
                        try assertExactPartition(prepared, drawing: source,
                            context: "masked mixed-height double taller=\(tallerHeight) shortLeft=\(shortOnLeft) tallerFirst=\(tallerFirst) upward=\(upward)")
                        var chart = fixture.chart
                        _ = chart.setPageHandwrittenChordDrawing(source.dataRepresentation(),
                            coordinateSpace: .init(size: fixture.frame.size))
                        let beforeChart = chart
                        let beforeSource = chart.pageHandwrittenChordData
                        let beforeArchive = try ChartPersistenceCoders.encoder.encode(chart)
                        let forged = ChordPreviewState(
                            draftBarlines: context.remappedBarlineRecognition(raw).barlines,
                            layoutPageSize: fixture.layout.pageBounds.size)
                        if tallerHeight == 26, !shortOnLeft, !upward {
                            // Keep the same chart identity, coordinate contract and
                            // exact raw state. Only use the original unmasked leg.
                            let unmaskedOrdered = tallerFirst ? [taller, short] : [short, taller]
                            let unmaskedSource = try canonical(PKDrawing(strokes: unmaskedOrdered))
                            XCTAssertTrue(unmaskedSource.strokes.allSatisfy { $0.mask == nil })
                            var unmaskedChart = chart
                            _ = unmaskedChart.setPageHandwrittenChordDrawing(unmaskedSource.dataRepresentation(),
                                coordinateSpace: .init(size: fixture.frame.size))
                            XCTAssertTrue(unmaskedChart.id == chart.id)
                            let positive = unmaskedChart.commitChordInkDraftBatch(forged)
                            XCTAssertFalse(positive.didRejectIncompleteSourceCoverage,
                                "The exact raw state must succeed against its original unmasked source before testing masked rejection")
                            XCTAssertEqual(positive.renderedBarlineCount, 1)
                            XCTAssertEqual(positive.renderedChordCount, 0)
                            XCTAssertTrue(positive.unresolvedDraftIDs.isEmpty)
                            XCTAssertNil(unmaskedChart.pageHandwrittenChordData)
                            let positiveSucceeded = !positive.didRejectIncompleteSourceCoverage
                                && positive.renderedBarlineCount == 1 && positive.renderedChordCount == 0
                                && positive.unresolvedDraftIDs.isEmpty && unmaskedChart.pageHandwrittenChordData == nil
                            guard positiveSucceeded else { continue }
                        }
                        let result = chart.commitChordInkDraftBatch(forged)
                        XCTAssertTrue(result.didRejectIncompleteSourceCoverage,
                            "Fresh source validation must reject a stale raw-geometry double containing any masked source")
                        XCTAssertEqual(result.renderedBarlineCount, 0)
                        XCTAssertEqual(result.renderedChordCount, 0)
                        XCTAssertTrue(chart == beforeChart, "Rejected masked-source commits must leave the exact chart unchanged")
                        XCTAssertTrue(chart.pageHandwrittenChordData == beforeSource,
                            "Rejected masked-source commits must leave the exact raw ink archive unchanged")
                        XCTAssertTrue(try ChartPersistenceCoders.encoder.encode(chart) == beforeArchive,
                            "Rejected masked-source commits must leave the exact encoded chart archive unchanged")
                    }
                }
            }
        }
    }

    private func translatedDivider(_ stroke: InkStroke, x: Double) -> InkStroke {
        InkStroke(points: stroke.points.map { InkPoint(x: $0.x + x, y: $0.y, timeOffset: $0.timeOffset) })
    }

    private func rawDivider(height: CGFloat, fixture: Fixture, upward: Bool) -> InkStroke {
        let x = fixture.lane.midX - fixture.frame.minX
        let top = fixture.lane.midY - height / 2 - fixture.frame.minY
        let points = [InkPoint(x: Double(x), y: Double(top)),
                      InkPoint(x: Double(x), y: Double(top + height))]
        return InkStroke(points: upward ? Array(points.reversed()) : points)
    }

    private let styles: [ChartLayoutStyle] = [.simpleChordSheet, .rhythmSectionSheet]
    private enum Position: CaseIterable { case centered, upper, lower }
    private struct Fixture {
        let chart: Chart
        let style: ChartLayoutStyle
        let layout: LeadSheetPageLayout
        let frame: CGRect
        let lane: CGRect
    }
    private struct Sample {
        let drawing: PKDrawing
        let barIndices: Set<Int>
        let chords: [(indices: Set<Int>, text: String)]
    }

    private func makeFixture(_ style: ChartLayoutStyle, spacingScale: Double? = nil) throws -> Fixture {
        var chart = Chart.draft(title: "Barline height contract", layoutStyle: style)
        chart.completeInitialSetup(title: chart.title, key: .cMajor,
            meter: .init(numerator: 4, denominator: 4), staffStyle: .fiveLine, startingMeasureCount: 1)
        XCTAssertTrue(chart.initializePaperWritingRows(count: 3))
        chart.customSystemSpacingScale = spacingScale
        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
            pageSize: .init(width: 1_000, height: 1_400), includesChordInkContinuationLanes: true)
        let system = try XCTUnwrap(layout.systems.first)
        let lane = try XCTUnwrap(LeadSheetActiveInkScope.chordWritingSystemLaneFrame(
            for: system, paperFrame: layout.paperFrame(for: system)))
        return Fixture(chart: chart, style: style, layout: layout,
            frame: LeadSheetActiveInkScope.chordWritingFrame(for: layout), lane: lane)
    }

    private func mixedSample(height: CGFloat, position: Position, upward: Bool,
        kind: DraftBarlineKind, slope: CGFloat = 0, fixture: Fixture) throws -> Sample {
        let c = try captured("CCaptured01", fraction: 0.12, fixture: fixture, start: 0)
        let first = divider(height: height, position: position, upward: upward,
            slope: slope, fixture: fixture, offset: 0, start: 0.06)
        let bars = kind == .double ? [first, divider(height: height, position: position,
            upward: upward, slope: slope, fixture: fixture, offset: 7, start: 0.12)] : [first]
        let g = try captured("GCaptured01", fraction: 0.67, fixture: fixture, start: 0.24)
        let drawing = try canonical(PKDrawing(strokes: c + bars + g))
        return Sample(drawing: drawing, barIndices: Set(c.count..<(c.count + bars.count)),
            chords: [(Set(0..<c.count), "C"),
                     (Set((c.count + bars.count)..<drawing.strokes.count), "G")])
    }

    private func divider(height ratio: CGFloat, position: Position, upward: Bool,
        slope: CGFloat, fixture: Fixture, fraction: CGFloat = 0.45, offset: CGFloat, start: Double) -> PKStroke {
        let height = fixture.lane.height * ratio
        let top: CGFloat
        switch position {
        case .centered: top = fixture.lane.midY - height / 2
        case .upper: top = fixture.lane.minY + fixture.lane.height * 0.02
        case .lower: top = fixture.lane.maxY - fixture.lane.height * 0.02 - height
        }
        let centerX = fixture.lane.minX + fixture.lane.width * fraction + offset
        let points = [CGPoint(x: centerX - slope * height / 2, y: top),
                      CGPoint(x: centerX + slope * height / 2, y: top + height)]
        return stroke(upward ? Array(points.reversed()) : points, fixture: fixture, start: start)
    }

    private func captured(_ name: String, fraction: CGFloat, fixture: Fixture, start: Double,
        height: CGFloat? = nil) throws -> [PKStroke] {
        let source = try InkFixtureLoader.load(name, file: #filePath).strokes
        let bounds = InkBounds.enclosing(source.map(\.bounds))
        let scale = (height ?? fixture.lane.height * 0.54) / CGFloat(bounds.height)
        let left = fixture.lane.minX + fixture.lane.width * fraction
        return source.enumerated().map { index, part in
            stroke(part.points.map {
                CGPoint(x: left + CGFloat($0.x - bounds.minX) * scale,
                    y: fixture.lane.midY + CGFloat($0.y - (bounds.minY + bounds.maxY) / 2) * scale)
            }, fixture: fixture, start: start + Double(index) * 0.06)
        }
    }

    private func stroke(_ locations: [CGPoint], fixture: Fixture, start: Double) -> PKStroke {
        let points = locations.enumerated().map { index, point in
            PKStrokePoint(location: .init(x: point.x - fixture.frame.minX, y: point.y - fixture.frame.minY),
                timeOffset: Double(index) * 0.04 / Double(max(1, locations.count - 1)),
                size: .init(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: LeadSheetPersistentInkColorPolicy.inkColor),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: 10_000 + start)))
    }

    private func canonical(_ drawing: PKDrawing) throws -> PKDrawing {
        try PKDrawing(data: drawing.dataRepresentation())
    }

    private func prepare(_ drawing: PKDrawing, fixture: Fixture) -> ChordInkRecognitionPreparationResult {
        ChordInkRecognitionPreparation.prepare(.init(requestID: UUID(), scheduledAt: Date(), requestedDelay: 0,
            drawingData: drawing.dataRepresentation(), chordFrame: fixture.frame, pageLayout: fixture.layout,
            flow: .draftPreview, options: .live, layoutStyle: fixture.style))
    }

    private func assertChordTargets(_ prepared: ChordInkRecognitionPreparationResult, sample: Sample,
        context: String, requiresExpectedRead: Bool = true,
        file: StaticString = #filePath, line: UInt = #line) throws {
        guard case .ready(let requests, _) = prepared.outcome else {
            return XCTFail("\(context): expected chord targets, got \(prepared.outcome)", file: file, line: line)
        }
        XCTAssertEqual(requests.count, sample.chords.count, context, file: file, line: line)
        guard requests.count == sample.chords.count else { return }
        for (request, expected) in zip(requests, sample.chords) {
            let source = PKDrawing(strokes: expected.indices.sorted().map { sample.drawing.strokes[$0] })
            let delivered = try PKDrawing(data: request.drawingData)
            XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(expected: source, current: delivered),
                "\(context): target must retain exactly its source strokes", file: file, line: line)
            let result = ChordInkMaximumTrustRecognizer().recognize(strokes: request.strokes, options: .live)
            if requiresExpectedRead {
                XCTAssertEqual(result.match?.displayText, expected.text,
                    "\(context): actual reader must match the written chord", file: file, line: line)
            } else {
                let isolated = ChordInkMaximumTrustRecognizer().recognize(
                    strokes: PencilKitInkAdapter.inkStrokes(from: source), options: .live)
                XCTAssertEqual(result.match, isolated.match,
                    "\(context): structural routing must preserve the isolated reader result", file: file, line: line)
                if isolated.match?.displayText != expected.text {
                    print("BARLINE_HEIGHT_NEGATIVE_READER_LIMITATION", context,
                        "expected", expected.text, "isolated", isolated.match?.displayText ?? "nil",
                        "prepared", result.match?.displayText ?? "nil")
                }
            }
        }
        let expectedVisibleCount = sample.chords.reduce(0) { count, expected in
            count + expected.indices.reduce(0) {
                $0 + PencilKitInkAdapter.visibleStrokeFragments(from: sample.drawing.strokes[$1]).count
            }
        }
        XCTAssertEqual(prepared.recognitionStrokeCount, expectedVisibleCount,
            context, file: file, line: line)
    }

    private func assertExactPartition(_ prepared: ChordInkRecognitionPreparationResult, drawing: PKDrawing,
        context: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var represented: [PKStroke] = []
        if case .ready(let requests, _) = prepared.outcome {
            for request in requests { represented.append(contentsOf: try PKDrawing(data: request.drawingData).strokes) }
        }
        let indices = prepared.barlines.flatMap { $0.ownedSourceStrokeIndices.sorted() }
        XCTAssertEqual(indices.count, Set(indices).count,
            "\(context): structural source ownership must be unique", file: file, line: line)
        XCTAssertTrue(indices.allSatisfy(drawing.strokes.indices.contains), context, file: file, line: line)
        if indices.allSatisfy(drawing.strokes.indices.contains) {
            represented.append(contentsOf: indices.map { drawing.strokes[$0] })
        }
        XCTAssertTrue(ChordInkDraftSourceCoveragePolicy.hasIdenticalVisibleInk(
            expected: drawing, current: PKDrawing(strokes: represented)),
            "\(context): every visible stroke must remain represented exactly once", file: file, line: line)
    }
}
#endif
