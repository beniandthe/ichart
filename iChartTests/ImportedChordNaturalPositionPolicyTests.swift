import CoreGraphics
import XCTest
@testable import iChart

/// Independent mathematical cases for full-size painted placement. Widths
/// already include the fixed paint outsets; this API must never resize them.
final class ImportedChordNaturalPositionPolicyTests: XCTestCase {
    func testAsymmetricCollisionChoosesNearestPairAndLocalBlock() throws {
        // The active constraint is b-a=11. Minimizing (a-10)^2+(b-15)^2
        // gives a=7,b=18; moving only the second chord would cost twice as much.
        try assertPositions(preferred: [10, 15], widths: [8, 2], minimum: 0, maximum: 30,
            expected: [7, 18])
        // The first item stays independent. Only the last two pool:
        // transformed preferred positions [0,11,1] become [0,6,6].
        try assertPositions(preferred: [0, 18, 19], widths: [4, 8, 2], minimum: 0, maximum: 35,
            expected: [0, 13, 24])
    }

    func testAlreadyFeasibleNaturalWidthsAndPositionsRemainExact() throws {
        try assertPositions(preferred: [5, 22, 45], widths: [8, 13, 4], minimum: 0, maximum: 70,
            expected: [5, 22, 45])
        // A large body may move as a whole to the endcap. Its width is retained.
        try assertPositions(preferred: [70], widths: [60], minimum: 0, maximum: 100,
            expected: [40])
    }

    func testExactFitUsesBothEndcapsAndKeepsEveryNaturalGap() throws {
        // 8+13+4+2*3=31, exactly the available interval. There is only one
        // feasible placement, regardless of these deliberately conflicting aims.
        try assertPositions(preferred: [22, -30, 100], widths: [8, 13, 4], minimum: 10, maximum: 41,
            expected: [10, 21, 37])
    }

    func testEndcapConstraintsLeaveTheFeasibleInteriorPositionAlone() throws {
        try assertPositions(preferred: [-5, 10, 50], widths: [4, 6, 5], minimum: 0, maximum: 30,
            expected: [0, 10, 25])
        try assertPositions(preferred: [2, 2], widths: [0, 0], minimum: 0, maximum: 5,
            gap: 2, expected: [1, 3])
        try assertPositions(preferred: [20], widths: [0], minimum: 10, maximum: 10,
            gap: 0, expected: [10])
    }

    func testInvalidCountsNumbersAndNegativeDimensionsAreRefused() throws {
        XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [0], paintedWidths: [],
            minimumX: 0, maximumX: 100))
        let cases: [(preferred: [CGFloat], widths: [CGFloat], minimum: CGFloat, maximum: CGFloat, gap: CGFloat)] = [
            ([.nan], [10], 0, 100, 3), ([.infinity], [10], 0, 100, 3),
            ([0], [-1], 0, 100, 3), ([0], [.nan], 0, 100, 3),
            ([0], [.infinity], 0, 100, 3), ([0], [10], .nan, 100, 3),
            ([0], [10], 0, .infinity, 3), ([0], [10], 20, 10, 3),
            ([0], [10], 0, 100, -1), ([0], [10], 0, 100, .nan),
            ([0], [10], 0, 100, .infinity),
            ([0, 0], [.greatestFiniteMagnitude, .greatestFiniteMagnitude], 0, .greatestFiniteMagnitude, 3)
        ]
        for input in cases {
            XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: input.preferred,
                paintedWidths: input.widths, minimumX: input.minimum, maximumX: input.maximum, gap: input.gap))
        }
        let empty = try XCTUnwrap(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [],
            paintedWidths: [], minimumX: 0, maximumX: 100))
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [], paintedWidths: [],
            minimumX: 100, maximumX: 0))
    }

    func testInfeasibleNaturalWidthsReturnNilInsteadOfGeneralShrinking() {
        XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [0, 20],
            paintedWidths: [20, 20], minimumX: 0, maximumX: 42))
        XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [0],
            paintedWidths: [101], minimumX: 0, maximumX: 100))
        XCTAssertNil(ImportedChordAutomaticFitPolicy.naturalPositions(preferredMinXs: [0],
            paintedWidths: [1], minimumX: 0, maximumX: 0))
    }

    func testInputOrderIsPreservedRatherThanSortingPreferencesAndTranslationIsCovariant() throws {
        // Offsets [0,5,12] transform these aims to [20,-5,6]. Pooling all
        // three has mean7. Sorting the original aims would produce a different
        // association between the unequal widths and their chord identities.
        try assertPositions(preferred: [20, 0, 18], widths: [3, 5, 7], minimum: 0, maximum: 30,
            gap: 2, expected: [7, 12, 19])
        try assertPositions(preferred: [120, 100, 118], widths: [3, 5, 7], minimum: 100, maximum: 130,
            gap: 2, expected: [107, 112, 119])
    }

    private func assertPositions(preferred: [CGFloat], widths: [CGFloat], minimum: CGFloat, maximum: CGFloat,
        gap: CGFloat = ImportedChordAutomaticFitPolicy.minimumGap, expected: [CGFloat],
        file: StaticString = #filePath, line: UInt = #line) throws {
        let positions = try XCTUnwrap(ImportedChordAutomaticFitPolicy.naturalPositions(
            preferredMinXs: preferred, paintedWidths: widths, minimumX: minimum, maximumX: maximum, gap: gap),
            file: file, line: line)
        XCTAssertEqual(positions.count, expected.count, file: file, line: line)
        guard positions.count == expected.count else { return }
        for index in positions.indices {
            XCTAssertTrue(positions[index].isFinite, file: file, line: line)
            XCTAssertEqual(positions[index], expected[index], accuracy: 0.000_001, file: file, line: line)
            XCTAssertGreaterThanOrEqual(positions[index], minimum - 0.000_001, file: file, line: line)
            XCTAssertLessThanOrEqual(positions[index] + widths[index], maximum + 0.000_001, file: file, line: line)
            if index > 0 {
                XCTAssertGreaterThanOrEqual(positions[index], positions[index - 1] + widths[index - 1] + gap - 0.000_001,
                    file: file, line: line)
            }
        }
    }
}
