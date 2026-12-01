#if canImport(UIKit) && canImport(PencilKit)
import PencilKit

/// A receipt of whole source strokes removed by a successful render. It grants
/// no recognition or fuzzy erase authority. Its owner scopes its lifetime to
/// one chart, canvas coordinate space and live input contact.
@MainActor
struct ChordInkConsumedSourceReceipt {
    private struct Key: Hashable {
        let seed: UInt32
        let createdAt: Date
        let pointCount: Int
        init(_ stroke: PKStroke) {
            seed = stroke.randomSeed
            createdAt = stroke.path.creationDate
            pointCount = stroke.path.count
        }
    }

    private let consumed: [PKStroke]

    init?(before: PKDrawing, retained: PKDrawing) {
        let prior = before.strokes
        guard !prior.isEmpty else { return nil }
        let candidates = Dictionary(grouping: prior.indices, by: { Key(prior[$0]) })
        var retainedIndices = Set<Int>()
        for stroke in retained.strokes {
            let matches = (candidates[Key(stroke)] ?? []).filter { Self.exact(prior[$0], stroke) }
            guard matches.count == 1, let index = matches.first,
                  retainedIndices.insert(index).inserted else { return nil }
        }
        let removed = prior.indices.filter { !retainedIndices.contains($0) }.map { prior[$0] }
        guard !removed.isEmpty else { return nil }
        // A copied source shared with retained ink cannot be identified later.
        // Decline recovery instead of guessing which occurrence should vanish.
        guard removed.allSatisfy({ stroke in
            (candidates[Key(stroke)] ?? []).filter { Self.exact(prior[$0], stroke) }.count == 1
        }) else { return nil }
        consumed = removed
    }

    /// Late SDK updates may contain an exact consumed original alongside new
    /// or retained ink. Remove only that original, preserving every other path
    /// and its order. Pressure changes, partial masks and copies refuse an
    /// exact match; bounds, labels and sampled paths never authorize deletion.
    func removingReappearedSource(from current: PKDrawing) -> PKDrawing? {
        let live = current.strokes
        let candidates = Dictionary(grouping: live.indices, by: { Key(live[$0]) })
        var removedIndices = Set<Int>()
        for stroke in consumed {
            let matches = (candidates[Key(stroke)] ?? []).filter { Self.exact(live[$0], stroke) }
            guard matches.count <= 1 else { return nil }
            if let index = matches.first { removedIndices.insert(index) }
        }
        guard !removedIndices.isEmpty else { return nil }
        return PKDrawing(strokes: live.enumerated().compactMap {
            removedIndices.contains($0.offset) ? nil : $0.element
        })
    }

    private static func exact(_ lhs: PKStroke, _ rhs: PKStroke) -> Bool {
        guard lhs.randomSeed == rhs.randomSeed,
              lhs.path.creationDate == rhs.path.creationDate,
              lhs.path.count == rhs.path.count,
              lhs.transform == rhs.transform else { return false }
        return ChordInkAutomaticSourcePrefixPolicy.hasIdenticalOrderedSource(
            snapshot: PKDrawing(strokes: [lhs]), current: PKDrawing(strokes: [rhs]))
    }
}
#endif
