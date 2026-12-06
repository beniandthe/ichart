import CoreGraphics
import XCTest
@testable import iChart

final class CompactStaffRestLayoutTests: XCTestCase {
    private let styles: [ChartLayoutStyle] = [.leadSheet, .rhythmSectionSheet]

    func testCompactRestFramesFollowSMuFLSizeAndPaintAtTheMiddleStaffLine() throws {
        let maps: [[RhythmValue]] = [
            [.wholeRest], [.halfRest, .halfRest],
            Array(repeating: .quarterRest, count: 4),
            Array(repeating: .eighthRest, count: 8),
            Array(repeating: .sixteenthRest, count: 16),
            [.dottedQuarterRest, .dottedQuarterRest, .quarterRest]
        ]
        for style in styles {
            for preset in EngravingPreset.allCases {
                for scale in [0.55, 0.98, 1.0, 1.2] {
                    for map in maps {
                        var chart = Chart.blank(title: "Compact rests", measureCount: 1, layoutStyle: style)
                        chart.engravingPreset = preset
                        chart.notationFont = .petaluma
                        chart.setCustomSystemSpacingScale(scale)
                        let id = try XCTUnwrap(chart.measures.first?.id)
                        XCTAssertTrue(chart.setMeasureRhythmMap(map, for: id))
                        let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                            pageSize: CGSize(width: 932, height: 1100))
                        let system = try XCTUnwrap(layout.systems.first)
                        let note = try XCTUnwrap(system.measures.first?.noteLayouts.first)
                        let top = try XCTUnwrap(system.staffLineYPositions.first)
                        let bottom = try XCTUnwrap(system.staffLineYPositions.last)
                        XCTAssertEqual(note.staffSpace, (bottom - top) / 4, accuracy: 0.001)
                        let painted = note.paintedBounds(for: chart)
                        XCTAssertGreaterThan(painted.minY, top - 2)
                        XCTAssertLessThan(painted.maxY, bottom + 2)
                        let symbol: NotationGlyphCatalog.Symbol?
                        switch note.symbolStyle {
                        case .quarterRest: symbol = .quarterRest
                        case .eighthRest: symbol = .eighthRest
                        case .sixteenthRest: symbol = .sixteenthRest
                        default: symbol = nil
                        }
                        if let symbol {
                            let box = try XCTUnwrap(SmuflFontMetadataStore.metrics(for: symbol,
                                in: chart.notationFont)?.boundingBox)
                            let scale = note.staffSpace * CGFloat(preset.glyphScale)
                            XCTAssertEqual(note.noteheadFrame.width, CGFloat(box.width) * scale, accuracy: 0.001)
                            XCTAssertEqual(note.noteheadFrame.height, CGFloat(box.height) * scale, accuracy: 0.001)
                            XCTAssertEqual(note.noteheadFrame.midY - 1, system.staffLineYPositions[2], accuracy: 0.001)
                        }
                    }
                }
            }
        }
    }

    func testHistoricalPresetRestFramesRemainExact() throws {
        for style in styles {
            for preset in EngravingPreset.allCases {
                var chart = Chart.blank(title: "Legacy rests", measureCount: 1, layoutStyle: style)
                chart.engravingPreset = preset
                let id = try XCTUnwrap(chart.measures.first?.id)
                XCTAssertTrue(chart.setMeasureRhythmMap([.quarterRest, .eighthRest, .sixteenthRest,
                    .sixteenthRest, .halfRest], for: id))
                let layout = LeadSheetPageLayoutEngine.pageLayout(for: chart,
                    pageSize: CGSize(width: 932, height: 1100), systemSpacingResolution: .legacyPreset)
                let system = try XCTUnwrap(layout.systems.first)
                let notes = try XCTUnwrap(system.measures.first?.noteLayouts)
                XCTAssertGreaterThanOrEqual(notes[0].staffSpace, 9.8)
                XCTAssertEqual(notes[0].noteheadFrame.height, 28)
                XCTAssertEqual(notes[0].noteheadFrame.minY, system.staffLineYPositions[1] - 1)
                for note in notes[1...3] {
                    XCTAssertEqual(note.noteheadFrame.height, 24)
                    XCTAssertEqual(note.noteheadFrame.minY, system.staffLineYPositions[1] - 2)
                }
            }
        }
    }
}
