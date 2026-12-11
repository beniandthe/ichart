import Foundation

/// Presentation-only references; picker tags and range offsets stay source IDs
/// and positions. Legacy callers supply their historical number explicitly.
struct ChartMeasureReferenceLabels {
    private let measureIDs: [UUID]
    private let sourcePositions: [UUID: Int]
    private let displayOrdinals: [UUID: Int]?

    init(chart: Chart) {
        measureIDs = chart.measures.map(\.id)
        sourcePositions = Dictionary(measureIDs.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        displayOrdinals = chart.showsMeasureNumbers ? ChartMeasureNumberDisplay.numbers(in: chart) : nil
    }

    func title(for id: UUID, legacyNumber: Int, capitalized: Bool = true) -> String? {
        guard let offset = sourcePositions[id] else { return nil }
        let prefix: String
        let number: Int
        if let displayOrdinals {
            if let ordinal = displayOrdinals[id] { prefix = "Measure"; number = ordinal }
            else { prefix = "Writing target"; number = offset + 1 }
        } else { prefix = "Measure"; number = legacyNumber }
        return "\(capitalized ? prefix : prefix.lowercased()) \(number)"
    }

    /// Compact only when both endpoints are actual numbered measures.
    /// A writing target is always named, never passed off as a measure number.
    func rangeText(sourceOffsets range: ClosedRange<Int>) -> String? {
        guard measureIDs.indices.contains(range.lowerBound), measureIDs.indices.contains(range.upperBound) else { return nil }
        let firstID = measureIDs[range.lowerBound], lastID = measureIDs[range.upperBound]
        if let displayOrdinals {
            if let first = displayOrdinals[firstID], let last = displayOrdinals[lastID] {
                return first == last ? String(first) : "\(first)–\(last)"
            }
            guard let first = title(for: firstID, legacyNumber: range.lowerBound + 1),
                  let last = title(for: lastID, legacyNumber: range.upperBound + 1) else { return nil }
            return firstID == lastID ? first : "\(first) – \(last)"
        }
        return range.lowerBound == range.upperBound ? String(range.lowerBound + 1)
            : "\(range.lowerBound + 1)–\(range.upperBound + 1)"
    }
}
