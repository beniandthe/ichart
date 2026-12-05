import Foundation
import PDFKit
import CoreGraphics

enum PDFEditableChartReadError: LocalizedError, Equatable {
    case unavailable
    case noSelectableText
    case noSelectableTextOnPage(Int)
    case unsupportedStaffPage(Int)
    case noStaffChords

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "This PDF cannot be opened for conversion."
        case .noSelectableText:
            "This PDF has no selectable text. Use a printed chord chart saved as a text PDF."
        case .noSelectableTextOnPage(let page):
            "PDF page \(page) has no selectable text. Try a text PDF with selectable chords on every page. Your original PDF is unchanged."
        case .unsupportedStaffPage(let page):
            "iChart couldn't find complete measure rows on PDF page \(page). Try a text PDF with clear measure dividers and one column of music. Your original PDF is unchanged."
        case .noStaffChords:
            "iChart found the measures but couldn't find chord labels."
        }
    }
}

enum PDFEditableChartReader {
    static func read(from url: URL, title: String) async throws -> PDFEditableChartDraft {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
                throw PDFEditableChartReadError.unavailable
            }
            return try read(document, title: title)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func read(_ document: PDFDocument, title: String) throws -> PDFEditableChartDraft {
        // Exporters may put their identifying footer on the final page only.
        // Identification applies to the document; each page must still supply
        // its own positioned measure descriptions before that route is used.
        let isIRealDocument = try (0..<document.pageCount).contains { index in
            try Task.checkCancellation()
            return autoreleasepool {
                document.page(at: index)?.string?.contains("Made with iReal Pro") == true
            }
        }
        var rows: [[String]] = []
        var pageNumbers: [Int] = []
        var drawnBarlineRows: Set<Int> = []
        var importedCues: [PDFImportedCue] = []
        var importedRepeatRanges: [PDFImportedRepeatRange] = []
        var importedMeasureEvidence: [PDFImportedMeasureEvidence] = []
        var importedMeasureBarlines: [PDFImportedMeasureBarlines] = []
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            let pageNumber = index + 1
            let pageDraft = try autoreleasepool {
                guard let page = document.page(at: index) else {
                    throw PDFEditableChartReadError.unsupportedStaffPage(pageNumber)
                }
                guard let text = page.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw document.pageCount == 1
                        ? PDFEditableChartReadError.noSelectableText
                        : PDFEditableChartReadError.noSelectableTextOnPage(pageNumber)
                }
                return try readPage(page, text: text, pageNumber: pageNumber, title: title,
                                    isIRealDocument: isIRealDocument)
            }
            let rowOffset = rows.count
            func offset(_ location: PDFImportedMeasureLocation) -> PDFImportedMeasureLocation {
                PDFImportedMeasureLocation(rowIndex: location.rowIndex + rowOffset,
                    measureIndex: location.measureIndex)
            }
            importedCues.append(contentsOf: pageDraft.importedCues.map {
                PDFImportedCue(location: offset($0.location), text: $0.text, atFraction: $0.atFraction)
            })
            importedRepeatRanges.append(contentsOf: pageDraft.importedRepeatRanges.map {
                PDFImportedRepeatRange(start: offset($0.start), end: offset($0.end))
            })
            importedMeasureEvidence.append(contentsOf: pageDraft.importedMeasureEvidence.map {
                PDFImportedMeasureEvidence(location: offset($0.location),
                    sourceBarIdentifier: $0.sourceBarIdentifier, originalDescription: $0.originalDescription)
            })
            importedMeasureBarlines.append(contentsOf: pageDraft.importedMeasureBarlines.map {
                PDFImportedMeasureBarlines(location: offset($0.location), leading: $0.leading, trailing: $0.trailing)
            })
            if pageDraft.usesDrawnBarlines {
                drawnBarlineRows.formUnion(rows.count..<(rows.count + pageDraft.rows.count))
            }
            rows.append(contentsOf: pageDraft.rows)
            pageNumbers.append(contentsOf: repeatElement(pageNumber, count: pageDraft.rows.count))
        }
        guard rows.contains(where: { $0.contains { !$0.isEmpty } }) else {
            throw PDFEditableChartReadError.noStaffChords
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return PDFEditableChartDraft(title: trimmedTitle.isEmpty ? "Imported Chart" : trimmedTitle,
            rows: rows, staffPageNumbers: drawnBarlineRows.count == rows.count ? pageNumbers : nil,
            pdfPageNumbers: pageNumbers, drawnBarlineRows: drawnBarlineRows,
            importedCues: importedCues, importedRepeatRanges: importedRepeatRanges,
            importedMeasureEvidence: importedMeasureEvidence, importedMeasureBarlines: importedMeasureBarlines)
    }

    private struct PageDraft {
        let rows: [[String]]
        let usesDrawnBarlines: Bool
        var importedCues: [PDFImportedCue] = []
        var importedRepeatRanges: [PDFImportedRepeatRange] = []
        var importedMeasureEvidence: [PDFImportedMeasureEvidence] = []
        var importedMeasureBarlines: [PDFImportedMeasureBarlines] = []
    }

    private static func readPage(_ page: PDFPage, text: String, pageNumber: Int, title: String,
                                 isIRealDocument: Bool) throws -> PageDraft {
        if let imported = try IRealPDFMeasureReader.read(from: page, text: text,
                                                       isIRealDocument: isIRealDocument) {
            return PageDraft(rows: imported.rows, usesDrawnBarlines: true,
                importedCues: imported.cues, importedRepeatRanges: imported.repeats,
                importedMeasureEvidence: imported.evidence, importedMeasureBarlines: imported.barlines)
        }
        if text.contains("|") {
            let gridText = try PDFStaffChordReader.textRemovingOverprintedGlyphs(text, from: page)
            if let grid = try? PDFEditableChartDraft.read(title: title, pages: [gridText]) {
                return PageDraft(rows: grid.rows, usesDrawnBarlines: false)
            }
        }
        let systems: [PDFStaffSystemGeometry]
        do {
            systems = try PDFStaffBarlineDetector.detect(in: page)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PDFEditableChartReadError.unsupportedStaffPage(pageNumber)
        }
        if systems.isEmpty {
            do {
                let grids = try PDFChordGridDetector.detect(in: page)
                guard !grids.isEmpty else {
                    throw PDFEditableChartReadError.unsupportedStaffPage(pageNumber)
                }
                let rows = try PDFStaffChordReader.read(from: page, grids: grids)
                return PageDraft(rows: rows, usesDrawnBarlines: true,
                    importedMeasureBarlines: sourceBarlines(grids.map(\.barlineTypes)))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw PDFEditableChartReadError.unsupportedStaffPage(pageNumber)
            }
        }
        let rows = try PDFStaffChordReader.read(from: page, systems: systems)
        return PageDraft(rows: rows, usesDrawnBarlines: true,
            importedMeasureBarlines: sourceBarlines(systems.map(\.barlineTypes)))
    }

    /// A source edge is independent of chord count and chord spacing. Record
    /// ordinary edges too so native chart defaults cannot invent a double bar.
    private static func sourceBarlines(_ rows: [[BarlineType]]) -> [PDFImportedMeasureBarlines] {
        rows.enumerated().flatMap { row, kinds -> [PDFImportedMeasureBarlines] in
            guard kinds.count >= 2 else { return [] }
            return (0..<(kinds.count - 1)).map { column in
                PDFImportedMeasureBarlines(location: .init(rowIndex: row, measureIndex: column),
                    leading: column == 0 ? kinds[0] : nil, trailing: kinds[column + 1])
            }
        }
    }
}

/// Branded iReal Pro PDFs can expose a separate accessibility text label for
/// each measure. These labels avoid ambiguities in the notation font's text.
private enum IRealPDFMeasureReader {
    // PDFKit may join two marked runs without a separator ("Bar LineBar 2").
    private static let measureLabel = try! NSRegularExpression(pattern: #"Bar ([0-9]+),[ \t]*"#)
    private static let endOfLabel = try! NSRegularExpression(pattern:
        #"(?i)(?:(?:opening|closing) (?:repeat|double|final) |(?:double|final) )?bar line|(?:first|second|third|fourth) ending|made with iReal Pro"#)
    private static let spokenChord = try! NSRegularExpression(pattern:
        #"^[ \t]*('[A-G]'|[a-g])(?: (Flat|Sharp))?(?: (Half Diminished|Diminished|Augmented|Minor|Major))?(?: (Add 9|13|11|9|7|6|5|4|2))?(?:[ \t]*(Sus(?:2|4)?))?(?: Over ('[A-G]'|[a-g])(?: (Flat|Sharp))?)?"#)

    private struct Measure {
        let identifier: String
        let chordText: String
        let originalDescription: String
        let frame: CGRect
    }

    struct ImportedPage {
        let rows: [[String]]
        let cues: [PDFImportedCue]
        let repeats: [PDFImportedRepeatRange]
        let evidence: [PDFImportedMeasureEvidence]
        let barlines: [PDFImportedMeasureBarlines]
    }

    private struct Description {
        var harmony: [String] = []
        var original: [String] = []
        var requiresReview = false
    }

    private struct SourceCue {
        let identifier: String
        let text: String
        var atFraction: Double = 0
    }

    private struct SourceRepeat {
        let start: String
        let end: String
        let openingText: String
        let closingText: String
    }

    private struct TypedPage {
        var descriptions: [String: Description]
        var cues: [SourceCue] = []
        var repeats: [SourceRepeat] = []
        var leadingBarlines: [String: BarlineType] = [:]
        var trailingBarlines: [String: BarlineType] = [:]
    }

    static func read(from page: PDFPage, text: String, isIRealDocument: Bool) throws -> ImportedPage? {
        guard isIRealDocument else { return nil }
        let source = text as NSString
        let labels = measureLabel.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !labels.isEmpty else { return nil }
        let barNumbers = labels.map { source.substring(with: $0.range(at: 1)) }
        let typed = try invisibleMeasureDescriptions(in: page, barNumbers: barNumbers)

        var measures: [Measure] = []
        for (index, label) in labels.enumerated() {
            try Task.checkCancellation()
            guard let frame = page.selection(for: label.range)?.bounds(for: page).standardized,
                  !frame.isEmpty, [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite)
            else { return nil }

            let start = NSMaxRange(label.range)
            let end = index + 1 < labels.count ? labels[index + 1].range.location : source.length
            let tail = NSRange(location: start, length: end - start)
            let terminator = endOfLabel.firstMatch(in: text, range: tail)?.range.location ?? end
            let original = typed?.descriptions[barNumbers[index]]
            // The plain PDFKit fallback remains strict. Without verified
            // original spans it cannot distinguish a caption from chord text.
            let description = normalized(original?.harmony.joined(separator: " ")
                ?? source.substring(with: NSRange(location: start, length: terminator - start)))
            let parsed = original?.requiresReview == true ? nil : chords(in: description)
            let chordText = parsed ?? "[\(description)]"
            measures.append(Measure(identifier: barNumbers[index], chordText: chordText,
                originalDescription: normalized(original?.original.joined(separator: " ") ?? description),
                frame: frame))
        }

        var rows: [[Measure]] = []
        for measure in measures.sorted(by: { $0.frame.minY > $1.frame.minY }) {
            if let first = rows.last?.first,
               first.frame.minY - measure.frame.minY <= min(first.frame.height, measure.frame.height) * 0.85 {
                rows[rows.count - 1].append(measure)
            } else {
                rows.append([measure])
            }
        }
        let orderedRows = rows.map { $0.sorted(by: { $0.frame.minX < $1.frame.minX }) }
        var locations: [String: PDFImportedMeasureLocation] = [:]
        var evidence: [PDFImportedMeasureEvidence] = []
        for (rowIndex, row) in orderedRows.enumerated() {
            for (measureIndex, measure) in row.enumerated() {
                let location = PDFImportedMeasureLocation(rowIndex: rowIndex, measureIndex: measureIndex)
                locations[measure.identifier] = location
                evidence.append(PDFImportedMeasureEvidence(location: location,
                    sourceBarIdentifier: measure.identifier, originalDescription: measure.originalDescription))
            }
        }
        var cues = (typed?.cues ?? []).compactMap { cue -> PDFImportedCue? in
            guard let location = locations[cue.identifier] else { return nil }
            return PDFImportedCue(location: location, text: cue.text, atFraction: cue.atFraction)
        }
        func isOrdered(_ first: PDFImportedMeasureLocation, _ last: PDFImportedMeasureLocation) -> Bool {
            first.rowIndex < last.rowIndex
                || (first.rowIndex == last.rowIndex && first.measureIndex <= last.measureIndex)
        }
        let repeats = (typed?.repeats ?? []).compactMap { range -> PDFImportedRepeatRange? in
            guard let start = locations[range.start], let end = locations[range.end], isOrdered(start, end)
            else {
                // Source order cannot override the displayed row order. Keep
                // ambiguous endpoints readable instead of inventing a link.
                if let start = locations[range.start] {
                    cues.append(PDFImportedCue(location: start, text: range.openingText))
                }
                if let end = locations[range.end] {
                    cues.append(PDFImportedCue(location: end, text: range.closingText))
                }
                return nil
            }
            return PDFImportedRepeatRange(start: start, end: end)
        }
        let barlines = try orderedRows.enumerated().flatMap { rowIndex, row -> [PDFImportedMeasureBarlines] in
            try row.enumerated().map { measureIndex, measure in
                // At a shared boundary an explicitly opening source rule belongs
                // to the preceding cell's right edge, never an extra measure.
                let nextLeading = measureIndex + 1 < row.count
                    ? typed?.leadingBarlines[row[measureIndex + 1].identifier] : nil
                return PDFImportedMeasureBarlines(
                    location: .init(rowIndex: rowIndex, measureIndex: measureIndex),
                    leading: measureIndex == 0 ? (typed?.leadingBarlines[measure.identifier] ?? .single) : nil,
                    trailing: try mergingBoundary(typed?.trailingBarlines[measure.identifier], nextLeading) ?? .single)
            }
        }
        // Sparse source IDs are provenance, never instructions to insert cells.
        return ImportedPage(rows: orderedRows.map { $0.map(\.chordText) }, cues: cues,
            repeats: repeats, evidence: evidence, barlines: barlines)
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func invisibleMeasureDescriptions(in page: PDFPage, barNumbers: [String]) throws -> TypedPage? {
        guard let reference = page.pageRef else { return nil }
        let spans = InvisibleText.read(reference)
        var labels: [Int: String] = [:]
        var labelSpans: [String: InvisibleText.Span] = [:]
        for (index, span) in spans.enumerated() {
            let value = span.text as NSString
            let matches = measureLabel.matches(in: span.text, range: NSRange(location: 0, length: value.length))
            if matches.isEmpty { continue }
            guard matches.count == 1, matches[0].range.location == 0 else { return nil }
            let identifier = value.substring(with: matches[0].range(at: 1))
            guard labelSpans[identifier] == nil else { return nil }
            labels[index] = identifier
            labelSpans[identifier] = span
        }
        // Trust original spans only when they identify every positioned label
        // once. Visible-only labels or duplicate IDs retain the strict fallback.
        guard labels.count == barNumbers.count, Set(labels.values) == Set(barNumbers),
              Set(barNumbers).count == barNumbers.count, let firstLabelIndex = labels.keys.min()
        else { return nil }

        var result = TypedPage(descriptions: Dictionary(uniqueKeysWithValues: barNumbers.map { ($0, Description()) }))
        var activeBar: String?
        var lastBar: String?
        var openings: [(identifier: String, text: String)] = []

        func nextBar(after index: Int) -> String? {
            labels.keys.filter { $0 > index }.min().flatMap { labels[$0] }
        }
        func isCaption(_ span: InvisibleText.Span, relativeTo identifier: String) -> Bool {
            guard let origin = span.origin, let anchor = labelSpans[identifier]?.origin else { return false }
            return abs(origin.y - anchor.y) > max(8, (labelSpans[identifier]?.fontSize ?? 9) * 1.25)
        }
        func nearestBar(to span: InvisibleText.Span, following: String?) -> String? {
            let candidates = [lastBar, following].compactMap { $0 }
            guard let origin = span.origin else { return candidates.first }
            return candidates.min { left, right in
                guard let lhs = labelSpans[left]?.origin, let rhs = labelSpans[right]?.origin else { return false }
                let leftDistance = abs(lhs.y - origin.y) * 100 + abs(lhs.x - origin.x)
                let rightDistance = abs(rhs.y - origin.y) * 100 + abs(rhs.x - origin.x)
                return leftDistance < rightDistance
            }
        }
        func keepCue(_ text: String, sourceText: String? = nil, at identifier: String?, fraction: Double = 0) {
            guard let identifier else { return }
            let symbolName = ["symbol: segno": "Segno", "symbol: coda": "Coda"][text.lowercased()]
            result.cues.append(SourceCue(identifier: identifier, text: symbolName ?? text, atFraction: fraction))
            result.descriptions[identifier]?.original.append(sourceText ?? text)
        }
        func keepHarmony(_ text: String, at identifier: String, requiresReview: Bool = false) {
            guard !text.isEmpty else { return }
            result.descriptions[identifier]?.harmony.append(text)
            result.descriptions[identifier]?.original.append(text)
            if requiresReview { result.descriptions[identifier]?.requiresReview = true }
        }

        func keepPlainBoundary(_ text: String, following: String?) throws -> Bool {
            let lower = text.lowercased()
            guard isPlainBoundary(lower) else { return false }
            let kind: BarlineType = lower.contains("final") ? .final
                : lower.contains("double") ? .double : .single
            if lower.hasPrefix("opening"), let owner = following {
                result.leadingBarlines[owner] = try mergingBoundary(result.leadingBarlines[owner], kind)
                result.descriptions[owner]?.original.append(text)
            } else if let owner = lastBar {
                result.trailingBarlines[owner] = try mergingBoundary(result.trailingBarlines[owner], kind)
                result.descriptions[owner]?.original.append(text)
            } else if let owner = following {
                result.leadingBarlines[owner] = try mergingBoundary(result.leadingBarlines[owner], kind)
                result.descriptions[owner]?.original.append(text)
            }
            return true
        }

        for (index, span) in spans.enumerated() {
            try Task.checkCancellation()
            let text = normalized(span.text)
            guard !text.isEmpty else { continue }
            let following = nextBar(after: index)
            if let identifier = labels[index] {
                activeBar = identifier
                lastBar = identifier
                let source = span.text as NSString
                let label = measureLabel.firstMatch(in: span.text,
                    range: NSRange(location: 0, length: source.length))!
                let rest = NSRange(location: NSMaxRange(label.range), length: source.length - NSMaxRange(label.range))
                if let terminator = endOfLabel.firstMatch(in: span.text, range: rest) {
                    keepHarmony(normalized(source.substring(with: NSRange(location: rest.location,
                        length: terminator.range.location - rest.location))), at: identifier)
                    // Normal barline terms remain structural evidence even
                    // when the exporter puts them in the chord label's Tj.
                    _ = try keepPlainBoundary(normalized(source.substring(with: terminator.range)), following: following)
                    let trailing = normalized(source.substring(from: NSMaxRange(terminator.range)))
                    // Mixed text within one source span has no independent
                    // caption provenance. Keep any residue in whole-cell review.
                    if !trailing.isEmpty { keepHarmony(trailing, at: identifier, requiresReview: true) }
                    activeBar = nil
                } else {
                    keepHarmony(normalized(source.substring(with: rest)), at: identifier)
                }
                continue
            }

            let lower = text.lowercased()
            if lower == "made with ireal pro" { continue }
            if index < firstLabelIndex,
               ["title:", "style:", "composer:"].contains(where: { lower.hasPrefix($0) }) {
                // These complete source spans are exporter header fields, not
                // musical content. Their context is explicit even when this
                // exporter uses text transforms outside the bounded scanner.
                if let firstBar = labels[firstLabelIndex] { result.descriptions[firstBar]?.original.append(text) }
                continue
            }
            if index < firstLabelIndex, let origin = span.origin,
               let first = labelSpans[labels[firstLabelIndex]!], let anchor = first.origin,
               origin.y > anchor.y + max(24, first.fontSize * 3) {
                // Document heading/style/composer spans are above the music.
                continue
            }
            if lower == "opening repeat bar line" {
                if let following {
                    openings.append((following, text))
                    result.descriptions[following]?.original.append(text)
                } else { keepCue(text, at: lastBar) }
                activeBar = nil
                continue
            }
            if lower == "closing repeat bar line" {
                if let opening = openings.popLast(), let lastBar {
                    result.repeats.append(SourceRepeat(start: opening.identifier, end: lastBar,
                        openingText: opening.text, closingText: text))
                    result.descriptions[lastBar]?.original.append(text)
                } else { keepCue(text, at: lastBar ?? following) }
                activeBar = nil
                continue
            }
            if try keepPlainBoundary(text, following: following) {
                activeBar = nil
                continue
            }
            if lower == "time signature: 4, 4" {
                if let owner = activeBar ?? following ?? lastBar { result.descriptions[owner]?.original.append(text) }
                continue
            }
            if isCount(text) {
                keepCue(text, at: activeBar ?? lastBar ?? following, fraction: 1)
                continue
            }
            if let caption = followingCaptionName(for: text) {
                // Section/ending controls precede the measure they introduce.
                // They must not attach to the preceding active chord merely
                // because a transformed source span has no trusted origin.
                keepCue(caption, sourceText: text, at: following ?? activeBar ?? lastBar)
                continue
            }
            if isKnownCaption(lower) || lower.hasPrefix("time signature:") {
                keepCue(text, at: activeBar ?? following ?? lastBar)
                continue
            }
            if let activeBar {
                if isCaption(span, relativeTo: activeBar) {
                    keepCue(text, at: activeBar)
                } else {
                    keepHarmony(text, at: activeBar)
                }
            } else if let owner = nearestBar(to: span, following: following) {
                if isCaption(span, relativeTo: owner) {
                    keepCue(text, at: owner)
                } else {
                    keepHarmony(text, at: owner, requiresReview: true)
                }
            }
        }
        for opening in openings { keepCue(opening.text, at: opening.identifier) }
        return result
    }

    private static func isCount(_ text: String) -> Bool {
        text.range(of: #"^[1-9][0-9]*x$"#, options: .regularExpression) != nil
    }

    /// A generic exporter "Bar Line" terminates a cell without overriding a
    /// more specific normal style. Contradictory decorated styles cannot be
    /// resolved from source order and must not silently replace one another.
    private static func mergingBoundary(_ first: BarlineType?, _ second: BarlineType?) throws -> BarlineType? {
        guard let first else { return second }
        guard let second else { return first }
        if first == second { return first }
        if first == .single { return second }
        if second == .single { return first }
        throw PDFEditableChartDraftError.unsupportedStructure
    }

    private static func isPlainBoundary(_ text: String) -> Bool {
        ["bar line", "double bar line", "final bar line", "opening double bar line",
         "closing double bar line", "opening final bar line", "closing final bar line"].contains(text)
    }

    private static func followingCaptionName(for text: String) -> String? {
        let lower = text.lowercased()
        if ["pre-chorus", "first ending", "second ending"].contains(lower) { return text }
        if lower.hasPrefix("symbol:") {
            let name = normalized(String(text.dropFirst("symbol:".count)))
            if !name.lowercased().hasPrefix("symbol:"), isKnownCaption(name.lowercased()) {
                return name
            }
        }
        if lower.hasPrefix("rehearsal symbol:") {
            let name = normalized(String(text.dropFirst("rehearsal symbol:".count)))
            if name.range(of: #"^(?:[A-Za-z]|[1-9][0-9]*)$"#, options: .regularExpression) != nil {
                return name
            }
        }
        return nil
    }

    private static func isKnownCaption(_ text: String) -> Bool {
        let names = ["intro", "introduction", "verse", "chorus", "chr", "bridge", "instrumental", "outro",
                     "solo", "interlude", "d.s.", "d.s. al fine", "d.s. al coda", "d.c.", "d.c. al fine",
                     "d.c. al coda", "fine", "segno", "coda", "to coda", "symbol: segno", "symbol: coda"]
        return names.contains(text)
            || text.range(of: #"^(?:vs|verse|chr|chorus) [1-9][0-9]*(?:\s*(?:&|,|and|-)\s*[1-9][0-9]*)*$"#,
                          options: .regularExpression) != nil
    }

    private static func chords(in description: String) -> String? {
        let source = description as NSString
        var remaining = NSRange(location: 0, length: source.length)
        var result: [String] = []
        while remaining.length > 0 {
            let tail = source.substring(with: remaining)
            guard let match = spokenChord.firstMatch(in: tail, range: NSRange(location: 0, length: remaining.length))
            else { return nil }

            let chord = tail as NSString
            func capture(_ index: Int) -> String {
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : chord.substring(with: range)
            }
            let pitch = pitchName(capture(1), accidental: capture(2))
            let bassPitch = capture(6)
            let bass = bassPitch.isEmpty ? "" : "/" + pitchName(bassPitch, accidental: capture(7))
            // Preserve the spoken added-tone distinction from dominant or
            // major ninths. Other qualifiers still use the strict shared parser.
            let isAddedNinth = capture(4) == "Add 9"
            let extensionText = isAddedNinth ? "add9" : capture(4)
            let suffix: String
            switch capture(3) {
            case "Minor": suffix = "m"
            case "Major": suffix = capture(4).isEmpty || isAddedNinth ? "" : "maj"
            case "Diminished": suffix = "°"
            case "Half Diminished": suffix = "ø"
            case "Augmented": suffix = "+"
            default: suffix = ""
            }
            let token = pitch + suffix + extensionText + capture(5).lowercased() + bass
            guard PDFEditableChartDraft.parsedChordToken(token) != nil else { return nil }
            result.append(token)
            remaining.location += match.range.length
            remaining.length -= match.range.length
        }
        return result.joined(separator: " ")
    }

    private static func pitchName(_ pitch: String, accidental: String) -> String {
        let accidentalText: String
        switch accidental {
        case "Flat": accidentalText = "b"
        case "Sharp": accidentalText = "#"
        default: accidentalText = ""
        }
        return pitch.trimmingCharacters(in: CharacterSet(charactersIn: "'")).uppercased() + accidentalText
    }

    private final class InvisibleText {
        struct Span {
            let text: String
            let origin: CGPoint?
            let fontSize: CGFloat
        }

        private struct State {
            let mode: CGPDFInteger
            let fontSize: CGFloat
            let untransformed: Bool
        }

        var mode: CGPDFInteger = 0
        var fontSize: CGFloat = 9
        var origin: CGPoint?
        var untransformed = true
        private var savedStates: [State] = []
        var spans: [Span] = []

        static func read(_ page: CGPDFPage) -> [Span] {
            let reader = InvisibleText()
            guard let operators = CGPDFOperatorTableCreate() else { return [] }
            defer { CGPDFOperatorTableRelease(operators) }
            CGPDFOperatorTableSetCallback(operators, "q") { _, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                reader.savedStates.append(State(mode: reader.mode, fontSize: reader.fontSize,
                    untransformed: reader.untransformed))
            }
            CGPDFOperatorTableSetCallback(operators, "Q") { _, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                if let state = reader.savedStates.popLast() {
                    reader.mode = state.mode
                    reader.fontSize = state.fontSize
                    reader.untransformed = state.untransformed
                }
                reader.origin = nil
            }
            CGPDFOperatorTableSetCallback(operators, "Tr") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                var mode: CGPDFInteger = 0
                if CGPDFScannerPopInteger(scanner, &mode) { reader.mode = mode }
            }
            CGPDFOperatorTableSetCallback(operators, "Tf") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                var size: CGPDFReal = 0
                var name: UnsafePointer<CChar>?
                if CGPDFScannerPopNumber(scanner, &size), CGPDFScannerPopName(scanner, &name),
                   size.isFinite, size > 0 {
                    reader.fontSize = CGFloat(size)
                }
            }
            CGPDFOperatorTableSetCallback(operators, "Tm") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                var values: [CGPDFReal] = []
                for _ in 0..<6 {
                    var value: CGPDFReal = 0
                    guard CGPDFScannerPopNumber(scanner, &value), value.isFinite else {
                        reader.origin = nil
                        return
                    }
                    values.insert(value, at: 0)
                }
                // This adapter uses caption geometry only for the exporter's
                // independent, horizontal text matrices. Other transforms keep
                // their text but cannot authorize removing unknown harmony.
                reader.origin = reader.untransformed && values[0] == 1 && values[1] == 0
                    && values[2] == 0 && values[3] == 1
                    ? CGPoint(x: CGFloat(values[4]), y: CGFloat(values[5])) : nil
            }
            CGPDFOperatorTableSetCallback(operators, "cm") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                var values: [CGPDFReal] = []
                for _ in 0..<6 {
                    var value: CGPDFReal = 0
                    guard CGPDFScannerPopNumber(scanner, &value), value.isFinite else {
                        reader.untransformed = false
                        reader.origin = nil
                        return
                    }
                    values.insert(value, at: 0)
                }
                if values != [1, 0, 0, 1, 0, 0] { reader.untransformed = false }
                reader.origin = nil
            }
            for operation in ["BT", "ET", "Td", "TD", "T*", "TJ", "'", "\""] {
                CGPDFOperatorTableSetCallback(operators, operation) { _, info in
                    guard let info else { return }
                    Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue().origin = nil
                }
            }
            CGPDFOperatorTableSetCallback(operators, "Tj") { scanner, info in
                guard let info else { return }
                let reader = Unmanaged<InvisibleText>.fromOpaque(info).takeUnretainedValue()
                var value: CGPDFStringRef?
                if reader.mode == 3, CGPDFScannerPopString(scanner, &value),
                   let value, let text = CGPDFStringCopyTextString(value) as String? {
                    reader.spans.append(Span(text: text, origin: reader.origin, fontSize: reader.fontSize))
                }
                // A following Tj without a fresh Tm has an advanced text cursor.
                reader.origin = nil
            }
            let stream = CGPDFContentStreamCreateWithPage(page)
            defer { CGPDFContentStreamRelease(stream) }
            let scanner = CGPDFScannerCreate(stream, operators, Unmanaged.passUnretained(reader).toOpaque())
            defer { CGPDFScannerRelease(scanner) }
            return CGPDFScannerScan(scanner) ? reader.spans : []
        }
    }
}
