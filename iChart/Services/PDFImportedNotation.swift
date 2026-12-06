import Foundation

/// Zero-based location in the original displayed PDF row order. Source bar
/// identifiers are provenance, never a count of missing measures.
struct PDFImportedMeasureLocation: Sendable, Hashable {
    var rowIndex: Int
    var measureIndex: Int
}

struct PDFImportedCue: Sendable, Equatable {
    var location: PDFImportedMeasureLocation
    var text: String
    var atFraction: Double = 0
}

/// Only explicit, unambiguous opening/closing source pairs belong here.
struct PDFImportedRepeatRange: Sendable, Equatable {
    var start: PDFImportedMeasureLocation
    var end: PDFImportedMeasureLocation
}

struct PDFImportedMeasureEvidence: Sendable, Equatable {
    var location: PDFImportedMeasureLocation
    var sourceBarIdentifier: String
    var originalDescription: String
}

/// Printed normal barline kinds at a source measure's physical edges. Missing
/// edges preserve the ordinary chart defaults; repeat spans remain separate.
/// An interior leading edge shares the preceding measure's trailing boundary;
/// row-opening leading edges are independent of the previous printed row.
struct PDFImportedMeasureBarlines: Sendable, Equatable {
    var location: PDFImportedMeasureLocation
    var leading: BarlineType? = nil
    var trailing: BarlineType? = nil
}
