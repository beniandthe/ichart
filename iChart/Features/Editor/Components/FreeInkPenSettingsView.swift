import PencilKit
import SwiftUI

/// The Settings and Free Ink shortcuts share the same live plan check.
struct FreeInkPenSettingsSheet: View {
    @EnvironmentObject private var store: ChartLibraryStore
    private var preferences = PenSettingsPreferences()

    var body: some View {
        if store.canUse(.penSettings) {
            FreeInkPenSettingsView(settings: preferences.value) { settings in
                guard store.canUse(.penSettings) else { return }
                preferences.value = settings
            }
        } else {
            UpgradeSheetView(feature: .penSettings)
                .accessibilityIdentifier("pen-settings-upgrade-sheet")
        }
    }
}

/// The practice canvas belongs to the sheet and never receives a chart binding.
struct FreeInkPenSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var style: FreeInkPenStyle
    @State private var width: Double
    @State private var stabilization: Double
    @State private var smoothing: Double
    @State private var streamLine: Double
    @State private var motionFiltering: Double
    @State private var expression: Double
    @State private var pressureSmoothing: Double
    @State private var taper: Double
    @State private var endTaper: Double
    @State private var pressureSensitivity: Double
    @State private var showsOriginal = false
    @State private var showsMoreControls = false
    @State private var practiceSession = FreeInkPracticeStore()
    let onApply: (FreeInkPenSettings) -> Void

    init(settings: FreeInkPenSettings, onApply: @escaping (FreeInkPenSettings) -> Void) {
        _style = State(initialValue: settings.style)
        _width = State(initialValue: settings.width)
        _stabilization = State(initialValue: settings.stabilization)
        _smoothing = State(initialValue: settings.smoothing)
        _streamLine = State(initialValue: settings.streamLine)
        _motionFiltering = State(initialValue: settings.motionFiltering)
        _expression = State(initialValue: settings.expression)
        _pressureSmoothing = State(initialValue: settings.pressureSmoothing)
        _taper = State(initialValue: settings.taper)
        _endTaper = State(initialValue: settings.endTaper)
        _pressureSensitivity = State(initialValue: settings.pressureSensitivity)
        self.onApply = onApply
    }

    private var settings: FreeInkPenSettings {
        FreeInkPenSettings(
            style: style, width: width, stabilization: stabilization,
            smoothing: smoothing, streamLine: streamLine, motionFiltering: motionFiltering,
            expression: expression, pressureSmoothing: pressureSmoothing, taper: taper,
            endTaper: endTaper, pressureSensitivity: pressureSensitivity
        )
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let pin = proxy.size.height >= 480 && !dynamicTypeSize.isAccessibilitySize
                VStack(spacing: 0) {
                    Form {
                        penSection
                        lineSection
                        if showsMoreControls { extraControls }
                        if !pin {
                            Section { practicePad }
                        }
                    }
                    .listSectionSpacing(.compact)
                    if pin {
                        Divider()
                        practicePad
                            .padding(.horizontal, 18)
                            .padding(.bottom, 12)
                            .background(Color(uiColor: .secondarySystemGroupedBackground))
                    }
                }
            }
            .navigationTitle("Pen Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply(settings)
                        dismiss()
                    }
                    .accessibilityIdentifier("free-ink-pen-settings-done")
                }
            }
        }
        .onChange(of: settings) { _, _ in showsOriginal = false }
        // A hand resting beside the practice staff can tap the sheet backdrop.
        // Only explicit Cancel and Done should end this practice session.
        .interactiveDismissDisabled()
        .accessibilityIdentifier("free-ink-pen-settings-sheet")
    }

    private var practicePad: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Practice staff").font(.headline).fixedSize()
                    Spacer()
                    compareButton.fixedSize(horizontal: true, vertical: false)
                    clearButton.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Practice staff").font(.headline)
                    HStack { compareButton; Spacer(); clearButton }
                }
            }
            ZStack {
                practicePaper.accessibilityHidden(true)
                FreeInkPracticeCanvas(settings: settings, store: practiceSession, showsOriginal: showsOriginal)
                    .id(ObjectIdentifier(practiceSession))
            }
            .frame(height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
            Text(showsOriginal
                 ? "Original ink. Tap Show Preview to draw again."
                 : "Write a chord at your usual pace. Try Small writing, then Show Original.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var compareButton: some View {
        Button(showsOriginal ? "Show Preview" : "Show Original") { showsOriginal.toggle() }
            .frame(minHeight: 44)
            .padding(.horizontal, 6)
            .buttonStyle(.borderless)
            .accessibilityHint("Compare your captured practice strokes with the current settings")
            .accessibilityIdentifier("free-ink-practice-compare")
    }

    private var clearButton: some View {
        Button("Clear Pad") {
            practiceSession = FreeInkPracticeStore()
            showsOriginal = false
        }
        .frame(minHeight: 44)
        .buttonStyle(.borderless)
        .accessibilityIdentifier("free-ink-clear-practice-staff")
    }

    private var penSection: some View {
        Section {
            ViewThatFits(in: .horizontal) {
                if !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 4) { penChoices(inOneRow: true) }
                }
                VStack(spacing: 4) { penChoices(inOneRow: false) }
            }
            .listRowInsets(EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5))
        } header: {
            Text("Try a pen for new Free Ink strokes.")
                .textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            Text(style.writingHint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var linePresets: some View {
        let current = settings.linePreset
        return Menu {
            ForEach(PenLinePreset.allCases, id: \.self) { preset in
                Button {
                    stabilization = preset.stabilization
                    streamLine = preset.streamLine
                    motionFiltering = 0
                    expression = 0
                    smoothing = 0
                } label: {
                    if current == preset {
                        Label(preset.rawValue, systemImage: "checkmark")
                    } else {
                        Text(preset.rawValue)
                    }
                    Text(preset.explanation)
                }
                .accessibilityIdentifier("pen-line-preset-\(preset.rawValue)")
            }
        } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(current?.rawValue ?? "Custom")
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }.foregroundStyle(Color.accentColor)
            } label: {
                Text("Line presets").foregroundStyle(.primary)
            }
        }
        .accessibilityLabel("Line presets")
        .accessibilityValue(current?.rawValue ?? "Custom")
        .accessibilityHint("Replace line correction settings. Keep your pen, width, pressure and taper.")
        .accessibilityIdentifier("pen-line-presets")
    }

    private var lineSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Line width") {
                    Text("\(width, format: .number.precision(.fractionLength(1))) pt").monospacedDigit()
                }
                .accessibilityHidden(true)
                Slider(value: $width, in: FreeInkPenSettings.widthRange, step: 0.1) {
                    Text("Pen width")
                }
                .accessibilityValue("\(width, format: .number.precision(.fractionLength(1))) points")
                .accessibilityIdentifier("free-ink-pen-width")
            }
            linePresets
            strengthSlider("Stabilization", value: $stabilization, id: "free-ink-pen-stabilization",
                hint: "Slide right to straighten curves and reduce wiggles. Slide left for finer turns.")
            morePenControlsButton
        }
    }

    private var activeControls: [String] {
        var names: [String] = []
        if streamLine > 0 { names.append("StreamLine") }
        if motionFiltering > 0 {
            names.append("Motion Filtering")
            if expression > 0 { names.append("Expression") }
        }
        if smoothing > 0 { names.append("Smoothing") }
        if pressureSmoothing > 0 && style != .monoline { names.append("Pressure Smoothing") }
        if pressureSensitivity > 0 && style != .monoline { names.append("Pressure Sensitivity") }
        if taper > 0 { names.append("Start Taper") }
        if endTaper > 0 { names.append("End Taper") }
        return names
    }

    private var morePenControlsButton: some View {
        let active = activeControls
        let summary = active.count == 1 ? "\(active[0]) on" : "\(active.count) active"
        return Button {
            withAnimation { showsMoreControls.toggle() }
        } label: {
            HStack {
                Text("More Pen Controls")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: showsMoreControls ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("More Pen Controls")
        .accessibilityValue([showsMoreControls ? "Expanded" : "Collapsed",
                             active.isEmpty ? "No additional effects" : "On, " + active.formatted()].joined(separator: ". "))
        .accessibilityIdentifier("free-ink-pen-more-controls")
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }

    @ViewBuilder
    private var extraControls: some View {
        Section("Line control") {
            strengthSlider("StreamLine", value: $streamLine, id: "free-ink-pen-streamline",
                hint: "Smooths small shakes in letters at any speed.")
        }
        Section("Shake reduction") {
            strengthSlider("Motion Filtering", value: $motionFiltering, id: "free-ink-pen-motion-filtering",
                hint: "Trims sudden bumps while you write, even on slow lines.")
            strengthSlider("Expression", value: $expression, id: "free-ink-pen-expression",
                hint: motionFiltering == 0
                    ? "Turn on Motion Filtering to bring back some detail."
                    : "Keeps more of the bends that Motion Filtering removes.")
                .disabled(motionFiltering == 0)
        }
        Section("Pen pressure") {
            strengthSlider("Pressure Sensitivity", value: $pressureSensitivity, id: "free-ink-pen-sensitivity",
                hint: style == .monoline
                    ? "Choose Chart Pen or Fountain Pen for pressure control."
                    : "Off keeps the pen’s natural response. Raise it for more contrast between light and firm strokes.")
                .disabled(style == .monoline)
            strengthSlider("Pressure Smoothing", value: $pressureSmoothing, id: "free-ink-pen-pressure-smoothing",
                hint: style == .monoline
                    ? "Monoline keeps an even width."
                    : "Makes thickness change more gradually as you press or lift.")
                .disabled(style == .monoline)
        }
        Section("Stroke ends") {
            strengthSlider("Start Taper", value: $taper, id: "free-ink-pen-taper",
                hint: "Narrows the starting tip as the stroke gets longer.")
            strengthSlider("End Taper", value: $endTaper, id: "free-ink-pen-end-taper",
                hint: "Narrows the moving tip. Short ticks and dots keep their width.")
        }
        Section("Broad curves") {
            strengthSlider("Smoothing", value: $smoothing, id: "free-ink-pen-smoothing",
                hint: "Softens broad bends. Lower it to keep loops round and distinct.")
        }
    }

    private func strengthSlider(_ title: String, value: Binding<Double>, id: String, hint: String) -> some View {
        let amount = value.wrappedValue
        let label = amount == 0 ? "Off" : amount.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                Text(label).monospacedDigit().fixedSize()
            } label: {
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityHidden(true)
            Slider(value: value, in: 0...1, step: 0.01) { Text(title) }
                .accessibilityValue(label)
                .accessibilityHint(hint)
                .accessibilityIdentifier(id)
            Text(hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
    }

    private func penChoices(inOneRow: Bool) -> some View {
        ForEach(FreeInkPenStyle.allCases, id: \.self) { candidate in
            let selected = style == candidate
            Button {
                style = candidate
            } label: {
                Text(candidate.displayName)
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: inOneRow, vertical: true)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .background(selected ? Color.blue : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("free-ink-pen-style-\(candidate.rawValue)")
        }
    }

    private var practicePaper: some View {
        Canvas { context, size in
            let staffSpacing: CGFloat = 8
            let top = size.height / 2 - 2 * staffSpacing
            var staff = Path()
            for line in 0..<5 {
                let y = top + CGFloat(line) * staffSpacing
                staff.move(to: CGPoint(x: 0, y: y))
                staff.addLine(to: CGPoint(x: size.width, y: y))
            }
            staff.move(to: CGPoint(x: size.width / 2, y: top))
            staff.addLine(to: CGPoint(x: size.width / 2, y: top + 4 * staffSpacing))
            context.stroke(staff, with: .color(.black.opacity(0.25)), lineWidth: 1)
        }
        .background(Color.white)
    }
}

final class FreeInkPracticeStore {
    // These originals belong to one practice pad. They are never serialized
    // or put back into a chart. Clear Pad replaces this entire store.
    private var samples: [HandwritingPenSample] = []
    private var renderedSettings: FreeInkPenSettings?
    private(set) var drawing = PKDrawing()

    // After a fast pair of contacts PencilKit may deliver both strokes together.
    // Only the newly appended suffix can contain untouched PencilKit input.
    @MainActor fileprivate func capture(_ drawing: PKDrawing, contacts: inout [FreeInkPenSettings],
                                        guide: FreeInkLiveGuide?) {
        let strokes = drawing.strokes
        if strokes.count < samples.count {
            samples.removeLast(samples.count - strokes.count)
            contacts.removeAll()
        }
        for stroke in strokes.dropFirst(samples.count) {
            let recorded = contacts.isEmpty ? nil : contacts.removeFirst()
            let pen = guide == nil ? recorded : recorded.map { _ in FreeInkPenSettings.practiceCapture }
            samples.append(HandwritingPenSample(raw: stroke, pen: pen, contact: guide?.takeContact(for: stroke)))
        }
    }

    /// A nil target means Original. Reuse the rendered prefix while writing
    /// with one pen, and restart from raw points for every slider change.
    @discardableResult
    fileprivate func refresh(_ target: FreeInkPenSettings?) -> Bool {
        var output = drawing.strokes
        let reset = target != renderedSettings || output.count > samples.count
        guard reset || output.count < samples.count else { return false }
        if reset { output.removeAll(keepingCapacity: true) }
        var changed = reset
        for sample in samples.dropFirst(output.count) {
            if let target, let replay = sample.replay(with: target) {
                output.append(replay)
                changed = true
            } else {
                output.append(sample.raw)
            }
        }
        drawing = PKDrawing(strokes: output)
        renderedSettings = target
        return changed
    }
}

struct FreeInkPracticeCanvas: UIViewRepresentable {
    let settings: FreeInkPenSettings
    let store: FreeInkPracticeStore
    var showsOriginal = false

    func makeCoordinator() -> Coordinator {
        Coordinator(settings: settings, store: store, showsOriginal: showsOriginal)
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var settings: FreeInkPenSettings
        let store: FreeInkPracticeStore
        var guide: FreeInkLiveGuide?
        private var showsOriginal: Bool
        private var contacts: [FreeInkPenSettings] = []
        private var pencilDown = false
        private var detached = false
        private(set) var scheduledReplay: Task<Void, Never>?

        init(settings: FreeInkPenSettings, store: FreeInkPracticeStore = FreeInkPracticeStore(),
             showsOriginal: Bool = false) {
            self.settings = settings
            self.store = store
            self.showsOriginal = showsOriginal
            store.refresh(showsOriginal ? nil : settings)
        }

        func update(_ canvas: PKCanvasView, settings: FreeInkPenSettings, showsOriginal: Bool) {
            let switching = self.showsOriginal != showsOriginal
            let changed = self.settings != settings
            self.settings = settings
            self.showsOriginal = showsOriginal
            guard !detached, !pencilDown else { return }
            configureTool(canvas)
            if switching {
                settle(canvas)
            } else if changed, !showsOriginal, scheduledReplay == nil {
                // Coalesce slider events into one preview using the latest
                // settings. Never hold the pad or its canvas alive for this.
                scheduledReplay = Task { @MainActor [weak self, weak canvas] in
                    try? await Task.sleep(for: .milliseconds(40))
                    guard !Task.isCancelled, let self, let canvas else { return }
                    self.scheduledReplay = nil
                    self.settle(canvas)
                }
            }
        }

        private func configureTool(_ canvas: PKCanvasView) {
            canvas.isUserInteractionEnabled = !showsOriginal
            if showsOriginal { guide?.cancelPreview() }
            guide?.isEnabled = !showsOriginal
            let tool = FreeInkPenSettings.practiceCapture.tool
            if let current = canvas.tool as? PKInkingTool,
               current.inkType == tool.inkType, current.width == tool.width { return }
            canvas.tool = tool
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            guard !detached, !showsOriginal else { return }
            scheduledReplay?.cancel()
            scheduledReplay = nil
            store.capture(canvasView.drawing, contacts: &contacts, guide: guide)
            contacts.append(settings)
            pencilDown = true
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            guard pencilDown, !detached else { return }
            pencilDown = false
            if canvasView.drawingGestureRecognizer.state == .cancelled {
                _ = contacts.popLast()
            }
            settle(canvasView)
            configureTool(canvasView)
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            settle(canvasView)
        }

        private func settle(_ canvas: PKCanvasView) {
            guard !detached, !pencilDown else { return }
            store.capture(canvas.drawing, contacts: &contacts, guide: guide)
            if store.refresh(showsOriginal ? nil : settings) { canvas.drawing = store.drawing }
        }

        func detach(_ canvas: PKCanvasView) {
            detached = true
            scheduledReplay?.cancel()
            scheduledReplay = nil
            guide?.cancelPreview()
            canvas.delegate = nil
            store.capture(canvas.drawing, contacts: &contacts, guide: guide)
        }

        func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
            guide?.didRender(canvasView)
        }
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawing = store.drawing
        canvas.delegate = context.coordinator
        LeadSheetLiveInkCanvasAppearancePolicy.configure(canvas)
        canvas.drawingPolicy = .pencilOnly
        canvas.isScrollEnabled = false
        canvas.tool = FreeInkPenSettings.practiceCapture.tool
        let guide = FreeInkLiveGuide(canvas: canvas)
        guide.currentSettings = { [weak coordinator = context.coordinator] in coordinator?.settings }
        context.coordinator.guide = guide
        context.coordinator.update(canvas, settings: settings, showsOriginal: showsOriginal)
        canvas.accessibilityIdentifier = "free-ink-practice-staff"
        canvas.accessibilityLabel = "Practice staff"
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.update(canvas, settings: settings, showsOriginal: showsOriginal)
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.detach(canvas)
    }
}
