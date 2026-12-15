import SwiftUI
import UIKit

enum ChartAppearancePanel: String, Identifiable {
    case documentStyle
    case notationFont
    case engraving

    var id: String { rawValue }

    var title: String {
        switch self {
        case .documentStyle:
            return "Sheet Style"
        case .notationFont:
            return "Notation Fonts"
        case .engraving:
            return "Notation Size & Weight"
        }
    }

    var subtitle: String {
        switch self {
        case .documentStyle:
            return "Choose a background for this chart and its PDF."
        case .notationFont:
            return "Choose the notation symbol style used in the chart."
        case .engraving:
            return "Choose notation size, line weight and spacing."
        }
    }

    var instructionTitle: String {
        switch self {
        case .documentStyle: return "Choose the page style"
        case .notationFont: return "Choose notation symbols"
        case .engraving: return "Make the notation easier to read"
        }
    }

    func instruction(for layoutStyle: ChartLayoutStyle) -> String {
        switch self {
        case .documentStyle:
            return "Tap a background to use it on every page."
        case .notationFont:
            return "Compare the symbol samples, then tap a font."
        case .engraving:
            return "Compare the \(layoutStyle.displayText) preview, then choose a notation preset. Adjust repeat visibility below."
        }
    }
}

struct ChartAppearanceSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var chart: Chart
    let panel: ChartAppearancePanel
    var premiumFontAccess: () -> Bool = { false }
    var premiumStyleAccess: () -> Bool = { false }
    private var canUsePremiumFonts: Bool { premiumFontAccess() }
    @State private var operationMessage: String?
    @State private var operationID = UUID()
    @State private var showingUpgrade = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    EditorSheetInstruction(title: panel.instructionTitle, steps: [
                        panel.instruction(for: chart.layoutStyle),
                        "Changes apply immediately to this chart and to future PDF exports."
                    ] + (panel == .notationFont && !canUsePremiumFonts ? [
                        "Tap a locked font to see Pro options. Saved fonts stay in use."
                    ] : []) + (panel == .documentStyle && !premiumStyleAccess() ? [
                        "Tap a locked style to see Pro options. Saved styles stay in use."
                    ] : []))
                    .accessibilityIdentifier("appearance-sheet-instruction")
                }

                switch panel {
                case .documentStyle:
                    documentStyleRows
                case .notationFont:
                    notationFontRows
                case .engraving:
                    notationPreviewSection
                    engravingRows
                    notationReadabilityRows
                }
            }
            .navigationTitle(panel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        EditorPictographLabel(title: "Done")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
        }
        .overlay {
            if let operationMessage {
                ChartAppearanceOperationOverlay(message: operationMessage)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: operationMessage)
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showingUpgrade) {
            UpgradeSheetView(feature: panel == .documentStyle ? .sheetStyles : .fontPresets)
                .accessibilityIdentifier(panel == .documentStyle ? "styles-upgrade-sheet" : "fonts-upgrade-sheet")
        }
    }

    private var documentStyleRows: some View {
        Section("Style") {
            ForEach(StylePreset.sheetPresets(for: chart.layoutStyle), id: \.self) { preset in
                AppearanceChoiceRow(
                    title: preset.sheetDisplayText(for: chart.layoutStyle),
                    detail: preset.sheetDetailText(for: chart.layoutStyle),
                    isSelected: chart.stylePreset.selectedSheetRow(for: chart.layoutStyle) == preset,
                    requiresUpgrade: preset.requiresPro(for: chart.layoutStyle) && !premiumStyleAccess(),
                    upgradeHint: "Opens Pro sheet style options. This chart keeps its current style."
                ) {
                    guard !preset.requiresPro(for: chart.layoutStyle) || premiumStyleAccess() else {
                        showingUpgrade = true
                        return
                    }
                    guard chart.stylePreset.selectedSheetRow(for: chart.layoutStyle) != preset else { return }
                    applyAppearanceChange("Updating page style...") {
                        guard !preset.requiresPro(for: chart.layoutStyle) || premiumStyleAccess() else {
                            operationMessage = nil
                            showingUpgrade = true
                            return
                        }
                        chart.setStylePreset(preset)
                    }
                }
                .accessibilityIdentifier("appearance-style-\(preset.rawValue)")
            }
        }
    }

    private var notationFontRows: some View {
        Section("Notation Font") {
            ForEach(NotationFontPreset.selectableCases) { preset in
                AppearanceChoiceRow(
                    title: preset.displayText,
                    detail: preset.detailText,
                    preview: notationPreview(for: preset),
                    previewFont: preset.notationPreviewFont(size: 22),
                    isSelected: chart.notationFont.releaseSafePreset == preset,
                    requiresUpgrade: !canUsePremiumFonts && preset.requiresPremiumFonts
                ) {
                    let selection = ChartFontSelection.notation(preset)
                    guard ChartFontSelectionPolicy.canApply(selection, to: chart,
                        canUsePremiumFonts: canUsePremiumFonts) else {
                        showingUpgrade = true
                        return
                    }
                    applyAppearanceChange("Updating fonts...") {
                        guard ChartFontSelectionPolicy.apply(selection, to: &chart,
                            canUsePremiumFonts: premiumFontAccess()) else {
                            operationMessage = nil
                            showingUpgrade = true
                            return
                        }
                    }
                }
                .accessibilityIdentifier("appearance-font-\(preset.rawValue)")
            }
        }
    }

    private var engravingRows: some View {
        Section("Notation Preset") {
            ForEach(EngravingPreset.allCases) { preset in
                AppearanceChoiceRow(
                    title: preset.displayText,
                    detail: preset.detailText,
                    isSelected: chart.engravingPreset == preset
                ) {
                    applyAppearanceChange("Updating notation...") {
                        chart.setEngravingPreset(preset)
                    }
                }
                .accessibilityIdentifier("appearance-engraving-\(preset.rawValue)")
            }
        }
    }

    private var notationPreviewSection: some View {
        Section("Fitted Preview") {
            NotationReadabilityPreview(chart: chart)
                .frame(height: 118)
                .background(Color.white)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ChartAppearancePreviewPolicy.accessibilityLabel(for: chart))
        }
    }

    private var notationReadabilityRows: some View {
        Section {
            ForEach(NotationReadabilityPreset.allCases) { preset in
                AppearanceChoiceRow(
                    title: preset.displayText,
                    detail: preset.detailText,
                    isSelected: chart.notationReadability == preset
                ) {
                    applyAppearanceChange("Updating notation...") {
                        chart.setNotationReadability(preset)
                    }
                }
            }

            Toggle("Angled Repeat Wings", isOn: Binding(
                get: { chart.repeatWings },
                set: { chart.setRepeatWings($0) }
            ))
            .accessibilityHint("Add angled tips to repeat barlines.")
        } header: {
            Text("Notation Readability")
        } footer: {
            Text("Changes apply to this chart now and to future PDF exports.")
        }
    }

    private func notationPreview(for preset: NotationFontPreset) -> String {
        let four = NotationGlyphCatalog.timeSignatureDigit(4) ?? "4"
        let three = NotationGlyphCatalog.timeSignatureDigit(3) ?? "3"
        return "\(four)\(four)   \(three)\(four)"
    }

    private func applyAppearanceChange(_ message: String, perform work: @escaping () -> Void) {
        let nextOperationID = UUID()
        operationID = nextOperationID
        operationMessage = message

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 50_000_000)
            work()
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard operationID == nextOperationID else {
                return
            }

            operationMessage = nil
        }
    }
}

struct NotationReadabilityPreview: UIViewRepresentable {
    let chart: Chart

    func makeUIView(context: Context) -> NotationReadabilityPreviewView {
        NotationReadabilityPreviewView()
    }

    func updateUIView(_ view: NotationReadabilityPreviewView, context: Context) {
        view.applyAppearance(from: chart)
    }
}

final class NotationReadabilityPreviewView: UIView {
    private(set) var chart = ChartAppearancePreviewPolicy.sampleChart(
        for: Chart.blank(title: "Notation Preview", layoutStyle: .simpleChordSheet)
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .white
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    func applyAppearance(from source: Chart) {
        chart = ChartAppearancePreviewPolicy.sampleChart(for: source)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0 else {
            return
        }

        let page = LeadSheetPageLayoutEngine.pageLayout(
            for: chart,
            pageSize: CGSize(width: 720, height: 1_100)
        )
        guard let system = page.systems.first else {
            return
        }

        let previewMeasures = system.measures.filter { $0.sourceMeasureID != nil }
        let markTargets = chart.freeInkArticulations.compactMap { mark in
            FreeInkArticulationPlacement.target(for: mark, chart: chart, pageLayout: page)
                .map { (kind: mark.kind, target: $0) }
        }
        var contentFrames = previewMeasures.flatMap { measure in
            [measure.staffFrame] + measure.chordLayouts.map(\.naturalFrame)
                + measure.noteLayouts.map(\.selectionFrame) + measure.repeatMarkerLayouts.map(\.occupiedFrame)
        }
        contentFrames += system.endingLayouts.map(\.frame)
        contentFrames += markTargets.map { $0.target.markFrame }
        contentFrames += [system.clefFrame, system.timeSignatureFrame].compactMap { $0 }
        contentFrames += system.keySignatureLayouts.map(\.frame)
        guard let firstFrame = contentFrames.first else {
            return
        }
        let contentFrame = contentFrames.dropFirst().reduce(firstFrame) { $0.union($1) }
            .insetBy(dx: -16, dy: -16)
        let scale = min(bounds.width / contentFrame.width, bounds.height / contentFrame.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(
            x: (bounds.width - contentFrame.width * scale) / 2,
            y: (bounds.height - contentFrame.height * scale) / 2
        )
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -contentFrame.minX, y: -contentFrame.minY)

        let renderer = LeadSheetNotationRenderer(chart: chart)
        renderer.drawStaffLines(for: system)
        if let clefFrame = system.clefFrame { renderer.drawClef(in: clefFrame) }
        renderer.drawKeySignature(system.keySignatureLayouts)
        if let timeSignatureFrame = system.timeSignatureFrame {
            renderer.drawTimeSignature(chart.defaultMeter, in: timeSignatureFrame)
        }
        for ending in system.endingLayouts {
            renderer.drawEnding(ending)
        }
        if let firstMeasure = previewMeasures.first {
            renderer.drawRepeatBoundary(LeadSheetRepeatBoundaryPolicy.leadingMarkers(atStartOf: firstMeasure))
        }
        for (index, measure) in previewMeasures.enumerated() {
            for chord in measure.chordLayouts {
                renderer.drawChord(chord)
            }
            for note in measure.noteLayouts {
                renderer.drawNote(note)
            }
            let nextMeasure = previewMeasures.indices.contains(index + 1) ? previewMeasures[index + 1] : nil
            let markers = LeadSheetRepeatBoundaryPolicy.repeatMarkers(after: measure, before: nextMeasure)
            if markers.isEmpty {
                renderer.drawBarline(measure.barlineAfter, in: measure.trailingBarlineFrame)
            } else {
                renderer.drawRepeatBoundary(markers)
            }
        }
        for mark in markTargets { renderer.drawFreeInkArticulation(mark.kind, at: mark.target) }
    }
}

enum ChartAppearancePreviewPolicy {
    static func accessibilityLabel(for chart: Chart) -> String {
        let content = chart.layoutStyle == .simpleChordSheet
            ? "chords, a repeat, a first ending and a fermata"
            : "chords, staff rhythms, a repeat and a first ending"
                + (chart.layoutStyle == .rhythmSectionSheet ? " and a fermata" : "")
        return "\(chart.layoutStyle.displayText) preview with \(content). \(chart.engravingPreset.displayText) notation preset. \(chart.notationReadability.displayText) readability. Angled repeat wings \(chart.repeatWings ? "on" : "off")."
    }

    static func sampleChart(for source: Chart) -> Chart {
        var sample = Chart.blank(title: "Notation Preview", measureCount: 2, layoutStyle: source.layoutStyle)
        sample.stylePreset = .plainWhite
        sample.notationReadability = source.notationReadability
        sample.repeatWings = source.repeatWings
        sample.notationFont = source.notationFont
        sample.typography = source.typography
        sample.engravingPreset = source.engravingPreset
        sample.staffSystemDensity = source.staffSystemDensity
        sample.customSystemSpacingScale = source.customSystemSpacingScale
        sample.staffStyle = source.staffStyle
        sample.defaultClef = source.defaultClef
        for (index, text) in ["Cmaj7", "G7"].enumerated() {
            guard let symbol = try? ChordSymbolParser.parse(text) else {
                continue
            }
            sample.systems[0].measures[index].chordEvents = [ChordEvent(
                id: UUID(),
                symbol: symbol,
                startPosition: BeatPosition(beat: 1, subdivision: 0, subdivisionsPerBeat: 2),
                duration: .whole,
                rhythmPlacement: source.layoutStyle == .simpleChordSheet ? .hidden : .aboveChord,
                tieOut: false,
                hitStyle: .none,
                rawInput: text
            )]
        }
        if source.layoutStyle != .simpleChordSheet {
            sample.systems[0].measures[0].rhythmMap = MeasureRhythmMap(
                values: [.quarter, .quarterRest, .quarter, .quarter]
            )
            sample.systems[0].measures[1].rhythmMap = MeasureRhythmMap(values: [.half, .half])
        }
        let measures = sample.measures
        sample.addRepeatSpan(startMeasureID: measures[0].id, endMeasureID: measures[1].id)
        sample.addEndingSpan(.ending1, startMeasureID: measures[1].id, endMeasureID: measures[1].id)
        if let chordID = measures.first?.chordEvents.first?.id,
           source.layoutStyle == .simpleChordSheet || source.layoutStyle == .rhythmSectionSheet {
            // The preview is never saved. This rendered sample mark has no
            // authored handwriting and cannot consume or replace chart ink.
            sample.freeInkArticulations = [FreeInkArticulation(kind: .fermata,
                measureID: measures[0].id, sourceInkData: Data(), attachment: .chord(id: chordID))]
        }
        return sample
    }
}

private struct ChartAppearanceOperationOverlay: View {
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .progressViewStyle(.circular)

            Text(message)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .foregroundStyle(.primary)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 18, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}

private struct AppearanceChoiceRow: View {
    let title: String
    let detail: String
    var preview: String?
    var previewFont: Font?
    let isSelected: Bool
    var requiresUpgrade = false
    var upgradeHint = "Opens Pro font options. The chart keeps its current fonts."
    let action: () -> Void

    var body: some View {
        IChartTapFeedbackButton(isRaised: true, action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(requiresUpgrade ? Color.secondary : Color.primary)

                    if requiresUpgrade {
                        ProFeatureBadge()
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(requiresUpgrade ? Color.secondary : IChartInterfaceStyle.actionText)
                    }
                }

                if let preview {
                    Text(preview)
                        .font(previewFont ?? .subheadline.weight(.semibold))
                        .foregroundStyle(requiresUpgrade ? Color.secondary : Color.primary)
                }

                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(requiresUpgrade
            ? upgradeHint
            : "Updates this chart and future PDF exports.")
    }
}
