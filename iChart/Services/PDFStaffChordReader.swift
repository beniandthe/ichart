import Foundation
import PDFKit
import CoreGraphics

/// Assigns selectable chord labels to measures identified from the drawn staff.
enum PDFStaffChordReader {
    static func read(from page: PDFPage, systems: [PDFStaffSystemGeometry]) throws -> [[String]] {
        let lanes = systems.map { system in
            let staff = system.staffFrame
            let sideAllowance = max(2, staff.height * 2)
            return ChordLane(boundaries: system.barlineXs, referenceHeight: staff.height,
                band: CGRect(x: staff.minX - sideAllowance, y: staff.maxY + staff.height * 0.05,
                    width: staff.width + sideAllowance * 2, height: max(30, staff.height * 1.8)),
                maximumChordY: staff.maxY + max(16, staff.height * 0.95), requiresClosedEdges: false)
        }
        return try read(from: page, lanes: lanes)
    }

    static func read(from page: PDFPage, grids: [PDFChordGridSystemGeometry]) throws -> [[String]] {
        let pageBounds = page.bounds(for: .cropBox)
        let lanes = grids.map { grid in
            ChordLane(boundaries: grid.barlineXs, referenceHeight: max(8, grid.contentFrame.height / 3),
                band: CGRect(x: pageBounds.minX, y: grid.contentFrame.minY,
                    width: pageBounds.width, height: grid.contentFrame.height),
                maximumChordY: grid.contentFrame.maxY, requiresClosedEdges: true)
        }
        var rows = try read(from: page, lanes: lanes)
        for row in grids.indices {
            for cell in grids[row].uncertainCellIndices where rows[row].indices.contains(cell) {
                // A visible path may be a quality glyph missing from the PDF's
                // text layer. Keep its measure available for source comparison;
                // never save the simpler selectable root as a confident chord.
                rows[row][cell] = rows[row][cell].isEmpty ? "?" : rows[row][cell] + " ?"
            }
        }
        return rows
    }

    private struct ChordLane {
        let boundaries: [CGFloat]
        let referenceHeight: CGFloat
        let band: CGRect
        let maximumChordY: CGFloat
        let requiresClosedEdges: Bool
    }

    private static func read(from page: PDFPage, lanes: [ChordLane]) throws -> [[String]] {
        let source = page.string ?? ""
        let glyphs = try selectableGlyphs(in: page, text: source)
        let readableGlyphs = try removingBoxedRehearsalLetters(
            from: removingOverprints(from: glyphs, text: source, page: page), in: page, lanes: lanes)
        let rows = try lanes.map { lane in
            let boundaries = lane.boundaries
            guard boundaries.count >= 2,
                  boundaries.allSatisfy(\.isFinite),
                  zip(boundaries, boundaries.dropFirst()).allSatisfy({ $0 < $1 }),
                  lane.referenceHeight > 0 else {
                throw PDFEditableChartDraftError.unsupportedStructure
            }
            let band = lane.band
            let nearby = readableGlyphs.filter { glyph in
                // PDF font selection boxes can cross a printed rule's endpoint
                // even when the label clearly belongs to this grid row.
                (lane.requiresClosedEdges
                    ? glyph.frame.midY >= band.minY && glyph.frame.midY <= band.maxY
                    : glyph.frame.minY >= band.minY && glyph.frame.maxY <= band.maxY)
                    && glyph.frame.midX >= band.minX && glyph.frame.midX <= band.maxX
                    && (!lane.requiresClosedEdges || glyph.frame.height >= 4)
            }
            let lines = groupedLines(nearby).map { groupedTokens($0, barlineXs: boundaries) }
            let maximumChordY = lane.maximumChordY
            let chordLines = try attachingRaisedSuffixes(in: lines, maximumChordY: maximumChordY).compactMap { line -> [Token]? in
                let tokens = line.filter { token in
                    if isPotentialChord(token.text) { return true }
                    // Unknown text inside an observed cell must remain editable.
                    // Filtering it out would silently turn a failed read into an
                    // apparently empty measure. Outboard headings/meter stay out.
                    guard lane.requiresClosedEdges else { return false }
                    let anchor = token.anchorFrame ?? token.frame
                    let x = anchor.minX + min(anchor.width / 2, max(10, lane.referenceHeight * 0.6))
                    return x >= boundaries[0] && x < boundaries[boundaries.count - 1]
                }
                guard !tokens.isEmpty else { return nil }
                // Labels and form headings occupy higher lanes. The chord
                // baseline is immediately above the top staff line.
                guard tokens.map(\.frame.minY).min()! <= maximumChordY else {
                    return nil
                }
                return tokens
            }
            var measures = [[Token]](repeating: [], count: boundaries.count - 1)
            for token in chordLines.flatMap({ $0 }) {
                // Chord fonts can center their root a little before the bar.
                // Bound the centering allowance so a long slash chord keeps
                // its measure even when its label runs past the next rule.
                let anchorFrame = token.anchorFrame ?? token.frame
                let anchorX = anchorFrame.minX + min(anchorFrame.width / 2, max(10, lane.referenceHeight * 0.6))
                guard let index = (0..<(boundaries.count - 1)).first(where: {
                    anchorX >= boundaries[$0] && anchorX < boundaries[$0 + 1]
                }) else {
                    // A chord outside the observed closed grid is evidence of a
                    // missing boundary, not permission to return a partial row.
                    if lane.requiresClosedEdges { throw PDFEditableChartDraftError.unsupportedStructure }
                    continue
                }
                measures[index].append(token)
            }
            return measures.map { tokens in
                var preceding: (text: String, symbol: ChordSymbol)?
                return tokens.sorted { $0.frame.minX < $1.frame.minX }.map { token in
                    let text = PDFEditableChartDraft.normalizedChordToken(token.text)
                    if text.hasPrefix("/"), let bass = ChordPitch.parse(String(text.dropFirst())) {
                        guard let previous = preceding else { return text }
                        var symbol = previous.symbol
                        symbol.slashBass = bass.displayText
                        let harmony: String
                        if previous.symbol.slashBass != nil, let slash = previous.text.lastIndex(of: "/") {
                            harmony = String(previous.text[..<slash])
                        } else {
                            harmony = previous.text
                        }
                        let resolved = harmony + "/" + bass.displayText
                        preceding = (resolved, symbol)
                        return resolved
                    }
                    guard let symbol = PDFEditableChartDraft.parsedChordToken(text) else {
                        preceding = nil
                        return text
                    }
                    preceding = (text, symbol)
                    return text
                }.joined(separator: " ")
            }
        }
        return rows
    }

    private struct Glyph {
        let text: String
        let frame: CGRect
        let sourceRange: NSRange
    }

    private struct Token {
        var text: String
        var frame: CGRect
        var anchorFrame: CGRect? = nil
        var glyphs: [Glyph] = []
    }

    private struct TokenLocation: Hashable {
        let line: Int
        let token: Int
    }

    static func textRemovingOverprintedGlyphs(_ source: String, from page: PDFPage) throws -> String {
        let glyphs = try selectableGlyphs(in: page, text: source)
        let retained = removingOverprints(from: glyphs, text: source, page: page)
        guard glyphs.count != retained.count else { return source }
        let retainedOffsets = Set(retained.flatMap { $0.sourceRange.location..<NSMaxRange($0.sourceRange) })
        let text = NSMutableString(string: source)
        for glyph in glyphs.reversed() where !retainedOffsets.contains(glyph.sourceRange.location) {
            text.deleteCharacters(in: glyph.sourceRange)
        }
        return text as String
    }

    private static func selectableGlyphs(in page: PDFPage, text string: String) throws -> [Glyph] {
        let text = string as NSString
        var glyphs: [Glyph] = []
        var offset = 0
        while offset < text.length {
            let range = text.rangeOfComposedCharacterSequence(at: offset)
            if glyphs.count.isMultiple(of: 128) { try Task.checkCancellation() }
            offset = NSMaxRange(range)
            let character = text.substring(with: range)
            guard !character.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            // PDFKit inserts line separators into its text. Character
            // selections retain the correct text-to-position relationship
            // for these PDFs while raw glyph indices can drift past them.
            guard let selection = page.selection(for: range) else { continue }
            let frame = selection.bounds(for: page).standardized
            guard !frame.isEmpty, !frame.isInfinite,
                  [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite) else { continue }
            glyphs.append(Glyph(text: character, frame: frame, sourceRange: range))
        }
        return glyphs
    }

    private static func removingOverprints(from glyphs: [Glyph], text: String, page: PDFPage) -> [Glyph] {
        let overprintedRuns = repeatedChordRuns(in: text, page: page)
        let collapsed = glyphs.filter { glyph in
            !overprintedRuns.contains { NSLocationInRange(glyph.sourceRange.location, $0.replacedRange) }
        } + overprintedRuns.map(\.chord)
        let ordered = collapsed.sorted { $0.frame.minX < $1.frame.minX }
        var retained: [Glyph] = []
        for glyph in ordered {
            let box = glyph.frame
            let nearby = retained.indices.reversed().prefix { box.minX - retained[$0].frame.minX <= 1 }
            if let index = nearby.first(where: { index in
                let previous = retained[index]
                guard previous.text == glyph.text else { return false }
                let overlap = box.intersection(previous.frame)
                return overlap.width >= max(box.width, previous.frame.width) * 0.9
                    && overlap.height >= max(box.height, previous.frame.height) * 0.9
            }) {
                // An overprint shares the glyph's position. Repeated letters
                // or digits at separate positions remain part of the chord.
                if glyph.sourceRange.location < retained[index].sourceRange.location {
                    retained[index] = Glyph(text: glyph.text, frame: retained[index].frame,
                        sourceRange: glyph.sourceRange)
                }
            } else {
                retained.append(glyph)
            }
        }
        return retained
    }

    private struct OverprintedChord {
        let chord: Glyph
        let replacedRange: NSRange
    }

    private static let textRun = try! NSRegularExpression(pattern: #"[^\s|]+"#)

    private static func repeatedChordRuns(in text: String, page: PDFPage) -> [OverprintedChord] {
        let source = text as NSString
        let ranges = textRun.matches(in: text, range: NSRange(location: 0, length: source.length)).map(\.range)
        var result: [OverprintedChord] = []
        for (index, range) in ranges.enumerated() {
            if let last = result.last, NSLocationInRange(range.location, last.replacedRange) { continue }
            if range.length >= 2, range.length.isMultiple(of: 2) {
                let first = NSRange(location: range.location, length: range.length / 2)
                let copy = NSRange(location: NSMaxRange(first), length: first.length)
                if let overprint = repeatedChord(first, copy, in: source, page: page) {
                    result.append(overprint)
                    continue
                }
            }
            // PDFKit versions can put a synthesized space between the runs.
            guard let next = ranges.dropFirst(index + 1).first else { continue }
            let separator = NSRange(location: NSMaxRange(range), length: next.location - NSMaxRange(range))
            guard source.substring(with: separator).allSatisfy(\.isWhitespace),
                  let overprint = repeatedChord(range, next, in: source, page: page) else { continue }
            result.append(overprint)
        }
        return result
    }

    private static func repeatedChord(
        _ first: NSRange, _ copy: NSRange, in source: NSString, page: PDFPage
    ) -> OverprintedChord? {
        guard first.length == copy.length else { return nil }
        let chord = source.substring(with: first)
        guard chord == source.substring(with: copy),
              PDFEditableChartDraft.parsedChordToken(chord) != nil,
              let firstFrame = page.selection(for: first)?.bounds(for: page).standardized,
              let copyFrame = page.selection(for: copy)?.bounds(for: page).standardized,
              !firstFrame.isEmpty, !copyFrame.isEmpty else { return nil }

        // Compare both runs as units because PDFKit can warp individual
        // glyph bounds where the run's x coordinate resets.
        let overlap = firstFrame.intersection(copyFrame)
        guard overlap.width >= max(firstFrame.width, copyFrame.width) * 0.55,
              overlap.height >= max(firstFrame.height, copyFrame.height) * 0.9 else { return nil }
        let replacedRange = NSRange(location: first.location, length: NSMaxRange(copy) - first.location)
        return OverprintedChord(chord: Glyph(text: chord, frame: firstFrame.union(copyFrame), sourceRange: first),
            replacedRange: replacedRange)
    }

    private static func groupedLines(_ glyphs: [Glyph]) -> [[Glyph]] {
        var lines: [[Glyph]] = []
        for glyph in glyphs.sorted(by: { $0.frame.midY > $1.frame.midY }) {
            if let index = lines.firstIndex(where: { line in
                guard let reference = line.first else { return false }
                let overlap = min(reference.frame.maxY, glyph.frame.maxY)
                    - max(reference.frame.minY, glyph.frame.minY)
                return overlap >= min(reference.frame.height, glyph.frame.height) * 0.25
            }) {
                lines[index].append(glyph)
            } else {
                lines.append([glyph])
            }
        }
        return lines
    }

    private static func groupedTokens(_ glyphs: [Glyph], barlineXs: [CGFloat]) -> [Token] {
        var tokens: [Token] = []
        for glyph in glyphs.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            if let last = tokens.last,
               glyph.frame.minX - last.frame.maxX <= max(2, min(last.frame.height, glyph.frame.height) * 0.65),
               !startsChordAcrossDivider(glyph, after: last, barlineXs: barlineXs) {
                tokens[tokens.count - 1].text += glyph.text
                tokens[tokens.count - 1].frame = last.frame.union(glyph.frame)
                tokens[tokens.count - 1].glyphs.append(glyph)
            } else {
                tokens.append(Token(text: glyph.text, frame: glyph.frame, glyphs: [glyph]))
            }
        }
        return tokens.flatMap(splitCompleteChords)
    }

    /// Font selection boxes can be much taller than the visible letters. A
    /// height-based join may therefore contain several independent changes.
    /// Preserve any complete chord first; split only a fully understood run.
    private static func splitCompleteChords(_ token: Token) -> [Token] {
        let glyphs = token.glyphs
        guard glyphs.count > 1, glyphs.count <= 64,
              let first = glyphs.first else { return [token] }
        let bassCuts = Set((1..<glyphs.count).filter { index in
            let before = glyphs[index - 1], after = glyphs[index]
            let height = min(first.frame.height, after.frame.height)
            return after.text.hasPrefix("/")
                && after.frame.minX - before.frame.maxX >= max(5, height * 0.25)
                && after.frame.height >= first.frame.height * 0.85
                && abs(after.frame.minY - first.frame.minY) <= height * 0.25
        })
        // A visibly separated bass-only label is a new change, even though
        // joining it to the previous harmony would also parse as a slash chord.
        guard !isCompleteChordPiece(token.text) || !bassCuts.isEmpty else { return [token] }
        let cuts = (1..<glyphs.count).filter { index in
            if bassCuts.contains(index) { return true }
            let before = glyphs[index - 1], after = glyphs[index]
            guard let root = after.text.first, "ABCDEFG".contains(root) else { return false }
            let height = min(first.frame.height, after.frame.height)
            return after.frame.minX - before.frame.maxX >= max(2, height * 0.08)
                && after.frame.height >= first.frame.height * 0.85
                && abs(after.frame.minY - first.frame.minY) <= height * 0.25
        }
        guard !cuts.isEmpty else { return [token] }
        let ends = cuts + [glyphs.count]
        var paths: [Int: [Range<Int>]] = [glyphs.count: []]
        for start in ([0] + cuts).reversed() {
            var best: [Range<Int>]?
            for end in ends.reversed() where end > start {
                guard let tail = paths[end] else { continue }
                guard !bassCuts.contains(where: { $0 > start && $0 < end }) else { continue }
                let text = glyphs[start..<end].map(\.text).joined()
                guard isCompleteChordPiece(text) else { continue }
                let candidate = [start..<end] + tail
                if best == nil || candidate.count < best!.count { best = candidate }
            }
            if let best { paths[start] = best }
        }
        guard let parts = paths[0], parts.count > 1 else { return [token] }
        return parts.map { range in
            let part = Array(glyphs[range])
            let frame = part.dropFirst().reduce(part[0].frame) { $0.union($1.frame) }
            return Token(text: part.map(\.text).joined(), frame: frame, glyphs: part)
        }
    }

    private static func isCompleteChordPiece(_ text: String) -> Bool {
        if PDFEditableChartDraft.parsedChordToken(text) != nil { return true }
        let normalized = PDFEditableChartDraft.normalizedChordToken(text)
        return normalized.hasPrefix("/") && ChordPitch.parse(String(normalized.dropFirst())) != nil
    }

    /// A compact stroked box in a row's leading gutter identifies a rehearsal
    /// letter. Bare roots, mid-measure boxes and multi-character chord labels
    /// retain their original source text.
    private static func removingBoxedRehearsalLetters(from glyphs: [Glyph], in page: PDFPage,
                                                     lanes: [ChordLane]) throws -> [Glyph] {
        guard let reference = page.pageRef else { return glyphs }
        var removed = Set<NSRange>()
        for box in try RehearsalBoxScanner.read(reference) {
            try Task.checkCancellation()
            guard lanes.contains(where: { lane in
                guard let leading = lane.boundaries.first, leading.isFinite,
                      lane.referenceHeight.isFinite, lane.referenceHeight > 0 else { return false }
                let height = lane.referenceHeight
                return box.midY >= lane.band.minY && box.midY <= lane.band.maxY
                    && box.minX >= leading - max(3, height)
                    && box.maxX <= leading + height * 1.5
            }) else { continue }
            let enclosed = glyphs.filter { box.insetBy(dx: -0.5, dy: -0.5).contains(
                CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            guard let first = enclosed.first, !enclosed.isEmpty,
                  first.text.count == 1, let letter = first.text.first,
                  letter.isASCII, letter.isUppercase,
                  enclosed.allSatisfy({ $0.text == first.text }),
                  box.width >= 3, box.height >= first.frame.height * 0.5,
                  box.width <= first.frame.height * 1.8,
                  box.height <= first.frame.height * 2 else { continue }
            removed.formUnion(enclosed.map(\.sourceRange))
        }
        return glyphs.filter { !removed.contains($0.sourceRange) }
    }

    private static func startsChordAcrossDivider(_ glyph: Glyph, after token: Token,
        barlineXs: [CGFloat]) -> Bool {
        guard let first = glyph.text.first, "ABCDEFG".contains(first),
              PDFEditableChartDraft.parsedChordToken(token.text) != nil else { return false }
        // Split only when the rule is wholly in the gap between two labels.
        // A rule through a long chord, including its slash bass, is not a split.
        return barlineXs.contains { $0 > token.frame.maxX && $0 < glyph.frame.minX }
    }

    private static func attachingRaisedSuffixes(in lines: [[Token]], maximumChordY: CGFloat) throws -> [[Token]] {
        var result = lines
        var consumed: Set<TokenLocation> = []
        let locations = lines.indices.flatMap { line in
            lines[line].indices.map { TokenLocation(line: line, token: $0) }
        }.sorted { lines[$0.line][$0.token].frame.minX < lines[$1.line][$1.token].frame.minX }
        for location in locations {
            try Task.checkCancellation()
            let suffix = lines[location.line][location.token]
            guard PDFEditableChartDraft.parsedChordToken(suffix.text) == nil else { continue }
            let owners = locations.filter { candidate in
                guard candidate.line != location.line else { return false }
                let original = lines[candidate.line][candidate.token]
                let root = result[candidate.line][candidate.token]
                guard original.frame.minY <= maximumChordY,
                      PDFEditableChartDraft.parsedChordToken(original.text) != nil else { return false }
                let height = original.frame.height
                let horizontalGap = suffix.frame.minX - root.frame.maxX
                // A small, raised run immediately after one root can be a
                // quality/extension. Require the established chord lane and
                // a valid combined chord; ordinary neighboring roots stay separate.
                return suffix.frame.height <= height * 0.85
                    && suffix.frame.minY >= original.frame.maxY - height * 0.25
                    && suffix.frame.minY - original.frame.maxY <= max(3, height * 0.5)
                    && horizontalGap >= -max(1, height * 0.15)
                    && horizontalGap <= max(3, height * 0.35)
                    && PDFEditableChartDraft.parsedChordToken(root.text + suffix.text) != nil
            }
            guard owners.count == 1, let owner = owners.first else { continue }
            let original = lines[owner.line][owner.token]
            result[owner.line][owner.token].anchorFrame = original.frame
            result[owner.line][owner.token].text += suffix.text
            result[owner.line][owner.token].frame = result[owner.line][owner.token].frame.union(suffix.frame)
            consumed.insert(location)
        }
        return result.enumerated().map { lineIndex, line in
            line.enumerated().compactMap { tokenIndex, token in
                consumed.contains(TokenLocation(line: lineIndex, token: tokenIndex)) ? nil : token
            }
        }
    }

    /// Reads closed rectangular stroke paths in PDF coordinates. Filled glyph
    /// contours, open brackets and large measure frames cannot erase a chord.
    private final class RehearsalBoxScanner {
        private struct Subpath {
            var points: [CGPoint] = []
            var closed = false
            var curved = false
        }
        private var transform = CGAffineTransform.identity
        private var savedTransforms: [CGAffineTransform] = []
        private var current = Subpath()
        private var subpaths: [Subpath] = []
        private var boxes: [CGRect] = []
        private var exceededBoxLimit = false

        static func read(_ page: CGPDFPage) throws -> [CGRect] {
            try Task.checkCancellation()
            let reader = RehearsalBoxScanner()
            guard let operators = CGPDFOperatorTableCreate() else { return [] }
            defer { CGPDFOperatorTableRelease(operators) }
            CGPDFOperatorTableSetCallback(operators, "q") { _, info in
                guard let info else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                reader.savedTransforms.append(reader.transform)
            }
            CGPDFOperatorTableSetCallback(operators, "Q") { _, info in
                guard let info else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                if let transform = reader.savedTransforms.popLast() { reader.transform = transform }
            }
            CGPDFOperatorTableSetCallback(operators, "cm") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                var values: [CGPDFReal] = []
                for _ in 0..<6 {
                    var value: CGPDFReal = 0
                    guard CGPDFScannerPopNumber(scanner, &value), value.isFinite else { return }
                    values.insert(value, at: 0)
                }
                let next = CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3],
                    tx: values[4], ty: values[5])
                reader.transform = next.concatenating(reader.transform)
            }
            CGPDFOperatorTableSetCallback(operators, "m") { scanner, info in
                guard let info, let point = RehearsalBoxScanner.point(from: scanner) else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                reader.finishSubpath()
                reader.current.points = [point.applying(reader.transform)]
            }
            CGPDFOperatorTableSetCallback(operators, "l") { scanner, info in
                guard let info, let point = RehearsalBoxScanner.point(from: scanner) else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                if reader.current.points.count < 5 {
                    reader.current.points.append(point.applying(reader.transform))
                } else {
                    reader.current.curved = true
                }
            }
            CGPDFOperatorTableSetCallback(operators, "re") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                var values: [CGPDFReal] = []
                for _ in 0..<4 {
                    var value: CGPDFReal = 0
                    guard CGPDFScannerPopNumber(scanner, &value), value.isFinite else { return }
                    values.insert(value, at: 0)
                }
                reader.finishSubpath()
                let x = values[0], y = values[1], width = values[2], height = values[3]
                reader.current = Subpath(points: [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y),
                    CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
                    .map { $0.applying(reader.transform) }, closed: true)
            }
            CGPDFOperatorTableSetCallback(operators, "h") { _, info in
                guard let info else { return }
                Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue().current.closed = true
            }
            for operation in ["c", "v", "y"] {
                CGPDFOperatorTableSetCallback(operators, operation) { _, info in
                    guard let info else { return }
                    Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue().current.curved = true
                }
            }
            for operation in ["S", "B", "B*"] {
                CGPDFOperatorTableSetCallback(operators, operation) { _, info in
                    guard let info else { return }
                    Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue().stroke()
                }
            }
            for operation in ["s", "b", "b*"] {
                CGPDFOperatorTableSetCallback(operators, operation) { _, info in
                    guard let info else { return }
                    let reader = Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue()
                    reader.current.closed = true
                    reader.stroke()
                }
            }
            for operation in ["f", "F", "f*", "n"] {
                CGPDFOperatorTableSetCallback(operators, operation) { _, info in
                    guard let info else { return }
                    Unmanaged<RehearsalBoxScanner>.fromOpaque(info).takeUnretainedValue().clearPath()
                }
            }
            let stream = CGPDFContentStreamCreateWithPage(page)
            defer { CGPDFContentStreamRelease(stream) }
            let scanner = CGPDFScannerCreate(stream, operators, Unmanaged.passUnretained(reader).toOpaque())
            defer { CGPDFScannerRelease(scanner) }
            let scanned = CGPDFScannerScan(scanner)
            try Task.checkCancellation()
            return scanned && !reader.exceededBoxLimit ? reader.boxes : []
        }

        private static func point(from scanner: CGPDFScannerRef) -> CGPoint? {
            var y: CGPDFReal = 0, x: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &y), CGPDFScannerPopNumber(scanner, &x),
                  x.isFinite, y.isFinite else { return nil }
            return CGPoint(x: x, y: y)
        }

        private func finishSubpath() {
            if current.points.count == 5, current.points.first == current.points.last { current.closed = true }
            if current.closed && !current.curved && (4...5).contains(current.points.count) {
                if subpaths.count < 512 { subpaths.append(current) } else { exceededBoxLimit = true }
            }
            current = Subpath()
        }

        private func clearPath() {
            current = Subpath()
            subpaths.removeAll(keepingCapacity: true)
        }

        private func stroke() {
            finishSubpath()
            for path in subpaths where path.closed && !path.curved {
                var points = path.points
                if points.count == 5, points.first == points.last { points.removeLast() }
                guard points.count == 4 else { continue }
                let xs = points.map(\.x), ys = points.map(\.y)
                guard let minX = xs.min(), let maxX = xs.max(),
                      let minY = ys.min(), let maxY = ys.max(), maxX > minX, maxY > minY else { continue }
                let axisAligned = points.indices.allSatisfy { index in
                    let a = points[index], b = points[(index + 1) % 4]
                    return (abs(a.x - b.x) <= 0.2 && abs(a.y - b.y) > 0.2)
                        || (abs(a.y - b.y) <= 0.2 && abs(a.x - b.x) > 0.2)
                }
                let corners = [CGPoint(x: minX, y: minY), CGPoint(x: minX, y: maxY),
                    CGPoint(x: maxX, y: maxY), CGPoint(x: maxX, y: minY)]
                let visitsAllCorners = corners.allSatisfy { corner in
                    points.contains { abs($0.x - corner.x) <= 0.2 && abs($0.y - corner.y) <= 0.2 }
                }
                if axisAligned && visitsAllCorners {
                    if boxes.count < 512 {
                        boxes.append(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
                    } else { exceededBoxLimit = true }
                }
            }
            clearPath()
        }
    }

    private static func isPotentialChord(_ raw: String) -> Bool {
        let text = PDFEditableChartDraft.normalizedChordToken(raw)
        if PDFEditableChartDraft.parsedChordToken(text) != nil { return true }
        if text.hasPrefix("/") { return true }
        if ["N.C.", "NC", "%", "./."].contains(text.uppercased()) { return true }
        guard let first = text.first, first.isASCII, first.isUppercase else { return false }
        guard "ABCDEFG".contains(first) || text.dropFirst().first?.isNumber == true else { return false }
        // Whole words in a cue or heading are not chord labels. A chord-like
        // token with an unknown accidental/extension remains visible for review.
        return text.contains(where: { $0.isNumber || "#b♯♭ø°∆△?+-/()".contains($0) })
            && !["D.S.", "D.C.", "D.S.AL", "D.C.AL"].contains(text.uppercased())
    }
}
