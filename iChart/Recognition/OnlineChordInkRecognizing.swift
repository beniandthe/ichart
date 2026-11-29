import Foundation

/// An optional asynchronous reader. A nil answer hands the same source back to
/// the existing local reader; it never erases ink or changes an editor target.
protocol OnlineChordInkRecognizing: AnyObject {
    func recognize(strokes: [InkStroke], completion: @escaping (ChordInkRecognitionResult?) -> Void)
}

/// Provider classification, not a calibrated probability or local glyph score.
struct OnlineChordInkEvidence: Hashable {
    let provider: String
    let model: String
}

struct OnlineChordInkResponse: Decodable {
    static let maximumResponseBytes = 16 * 1_024
    static let provider = "openai"
    static let model = "gpt-6-luna"

    let requestID: UUID
    let status: String
    let chord: String?
    let alternatives: [String]
    let provider: String
    let model: String

    static func result(from data: Data, requestID: UUID) -> ChordInkRecognitionResult? {
        guard data.count <= maximumResponseBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["requestID", "status", "chord", "alternatives", "provider", "model"],
              let reply = try? JSONDecoder().decode(Self.self, from: data),
              reply.requestID == requestID,
              reply.provider == Self.provider,
              reply.model == Self.model,
              reply.status == "recognized",
              let chord = reply.chord,
              let match = strictMatch(chord),
              reply.alternatives.count <= 3 else { return nil }

        var seen = Set([match.displayText])
        var candidates = [match.displayText]
        for alternative in reply.alternatives {
            guard let alternativeMatch = strictMatch(alternative) else { return nil }
            if seen.insert(alternativeMatch.displayText).inserted {
                candidates.append(alternativeMatch.displayText)
            }
        }
        return ChordInkRecognitionResult(
            rawCandidates: candidates,
            glyphCandidates: [],
            match: match,
            confidence: 0,
            onlineEvidence: OnlineChordInkEvidence(provider: reply.provider, model: reply.model)
        )
    }

    private static func strictMatch(_ text: String) -> ChordRecognitionMatch? {
        guard !text.isEmpty, text.utf8.count <= 80,
              text == text.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.contains("\n"), !text.contains("\r"),
              ChordRecognitionDomain.containsOnlyChordInputCharacters(text) else { return nil }
        return ChordRecognitionCompendium.match(text)
    }
}
