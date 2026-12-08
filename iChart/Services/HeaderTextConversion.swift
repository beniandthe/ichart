import Foundation

/// General header text only. These values never enter chord recognition or
/// recognition telemetry, and the frozen source is never replaced by OCR.
enum HeaderTextConversionField: String, CaseIterable, Identifiable, Hashable {
    case title, composerCredit, styleNote
    var id: Self { self }
    var displayName: String {
        switch self {
        case .title: return "Title"
        case .composerCredit: return "Composer / Credit"
        case .styleNote: return "Style Note"
        }
    }
}

enum HeaderTextRecognitionEngine: String, Equatable, Sendable {
    case pencilKit, vision
}

struct HeaderTextRecognitionOutput: Equatable, Sendable {
    let lines: [String]
    let engine: HeaderTextRecognitionEngine
}

struct HeaderTextConversionSnapshot: Identifiable, Equatable {
    let id: UUID
    let chart: Chart
    let sourceDrawingData: Data
    let sourceCoordinateSpace: PersistentInkCoordinateSpace?

    static func capture(chart: Chart) -> Self? {
        guard chart.hasCompletedInitialSetup, chart.headerInputMode == .handwritten,
              let data = chart.pageHandwrittenHeaderData, !data.isEmpty else { return nil }
        return Self(id: UUID(), chart: chart, sourceDrawingData: data,
            sourceCoordinateSpace: chart.pageHandwrittenHeaderCoordinateSpace)
    }
}

struct HeaderTextConversionDraft: Equatable {
    let snapshot: HeaderTextConversionSnapshot
    let recognizedLines: [String]
    private(set) var title: String
    private(set) var composerCredit: String
    private(set) var styleNote: String
    private(set) var assignedFields: Set<HeaderTextConversionField> = []

    init(snapshot: HeaderTextConversionSnapshot, recognizedLines: [String]) {
        self.snapshot = snapshot
        self.recognizedLines = Self.normalizedLines(recognizedLines)
        title = snapshot.chart.title
        composerCredit = snapshot.chart.composerCredit ?? ""
        styleNote = snapshot.chart.styleNote ?? ""
    }

    var canApply: Bool {
        !recognizedLines.isEmpty && !assignedFields.isEmpty
            && (!assignedFields.contains(.title) || !Self.trimmed(title).isEmpty)
    }

    /// Choosing a destination is explicit. Nothing guesses whether handwriting
    /// is a title, credit or style; assigning a second line replaces that field.
    @discardableResult
    mutating func assign(lineAt index: Int, to field: HeaderTextConversionField) -> Bool {
        guard recognizedLines.indices.contains(index) else { return false }
        updateText(recognizedLines[index], for: field)
        return true
    }

    mutating func updateText(_ text: String, for field: HeaderTextConversionField) {
        switch field {
        case .title: title = text
        case .composerCredit: composerCredit = text
        case .styleNote: styleNote = text
        }
        assignedFields.insert(field)
    }

    func text(for field: HeaderTextConversionField) -> String {
        switch field {
        case .title: return title
        case .composerCredit: return composerCredit
        case .styleNote: return styleNote
        }
    }

    static func normalizedLines(_ lines: [String]) -> [String] {
        lines.flatMap { $0.components(separatedBy: .newlines) }
            .map(trimmed).filter { !$0.isEmpty }
    }

    fileprivate static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct HeaderTextConversionUndo {
    let before: Chart
    let expectedAfter: Chart
}

enum HeaderTextConversionPolicy {
    /// The whole chart must still be the reviewed snapshot. This also rejects
    /// an ordinary Undo, whose timestamp advances even if header bytes return.
    @discardableResult
    static func apply(_ draft: HeaderTextConversionDraft, to chart: inout Chart) -> HeaderTextConversionUndo? {
        guard draft.canApply, chart == draft.snapshot.chart,
              chart.pageHandwrittenHeaderData == draft.snapshot.sourceDrawingData,
              chart.pageHandwrittenHeaderCoordinateSpace == draft.snapshot.sourceCoordinateSpace else { return nil }
        let before = chart
        if draft.assignedFields.contains(.title) { chart.title = HeaderTextConversionDraft.trimmed(draft.title) }
        if draft.assignedFields.contains(.composerCredit) { chart.composerCredit = normalizedOptional(draft.composerCredit) }
        if draft.assignedFields.contains(.styleNote) { chart.styleNote = normalizedOptional(draft.styleNote) }
        chart.headerInputMode = .typed
        chart.updatedAt = .now
        return HeaderTextConversionUndo(before: before, expectedAfter: chart)
    }

    @discardableResult
    static func undo(in chart: inout Chart, undo: HeaderTextConversionUndo) -> Bool {
        guard chart == undo.expectedAfter else { return false }
        chart = undo.before
        chart.updatedAt = .now
        return true
    }

    private static func normalizedOptional(_ text: String) -> String? {
        let trimmed = HeaderTextConversionDraft.trimmed(text)
        return trimmed.isEmpty ? nil : trimmed
    }
}
