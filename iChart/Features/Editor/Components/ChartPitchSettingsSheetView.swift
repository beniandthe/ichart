import SwiftUI

struct ChartPitchSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var chart: Chart
    let selectedMeasureID: UUID?
    var onMeasureKeyChangeApplied: (UUID) -> Void = { _ in }
    @State private var intervalToApply = 1

    private var editableMeasureID: UUID? {
        guard chart.hasCompletedInitialSetup, let selectedMeasureID,
              chart.measure(id: selectedMeasureID) != nil else { return nil }
        return selectedMeasureID
    }

    private var selectedMeasureNumber: Int? {
        editableMeasureID.flatMap { chart.displayedMeasureNumber(for: $0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Choose the chart key or instrument view. Transpose Chords changes chord pitches immediately.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chart-pitch-instruction")
                    if !chart.hasCompletedInitialSetup {
                        Text("Finish chart setup before changing key or transposition.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    keyPicker("Chart Key", identifier: "chart-pitch-chart-key", selection: Binding(
                        get: { chart.displayedDocumentKey },
                        set: applyChartKey
                    ))
                    .accessibilityIdentifier("chart-pitch-chart-key")
                    .accessibilityValue(chart.displayedDocumentKey.titleDisplayText)
                    .disabled(!chart.hasCompletedInitialSetup)
                } header: {
                    Text("Chart Key")
                } footer: {
                    Text("Changes the chart key and transposes its chords. Later key changes move with it.")
                }

                Section {
                    Picker("Instrument", selection: Binding(
                        get: { chart.defaultTranspositionView },
                        set: selectInstrument
                    )) {
                        ForEach(TranspositionView.instrumentOptions) { view in
                            Text("\(view.displayText) (\(view.intervalDisplayText))").tag(view)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("chart-pitch-instrument")
                    .accessibilityValue("\(chart.defaultTranspositionView.displayText) (\(chart.defaultTranspositionView.intervalDisplayText))")
                    .disabled(!chart.hasCompletedInitialSetup)
                } header: {
                    Text("Instrument View")
                } footer: {
                    Text("Shows written pitches for the selected instrument. Changing instruments clears an older display offset.")
                }

                Section {
                    keyPicker(selectedMeasureNumber.map { "Key at Measure \($0)" } ?? "Key at Selected Measure",
                        identifier: "chart-pitch-measure-key", selection: Binding(
                            get: { editableMeasureID.map { chart.displayedEffectiveKey(forMeasureID: $0) } ?? chart.displayedDocumentKey },
                            set: applyMeasureKey
                        ))
                        .disabled(editableMeasureID == nil)
                        .accessibilityIdentifier("chart-pitch-measure-key")

                    if editableMeasureID == nil {
                        Text("Close settings and select a measure in Select to add a key change there.")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("chart-pitch-measure-key-unavailable")
                    } else if let id = editableMeasureID, chart.keyChange(atStartOf: id) != nil {
                        pitchAction("Remove Selected Key Change", identifier: "chart-pitch-remove-key-change",
                            role: .destructive, action: removeMeasureKey)
                    }
                } header: {
                    Text("Key Change Within the Chart")
                } footer: {
                    Text("Starts at the selected measure and runs to the next key change or chart end. A new row starts here. On the first measure, this changes Chart Key.")
                }

                Section {
                    pitchAction("Up Half Step", identifier: "chart-pitch-transpose-up") { shiftChords(by: 1) }
                    pitchAction("Down Half Step", identifier: "chart-pitch-transpose-down") { shiftChords(by: -1) }
                    Picker("Interval to Apply", selection: $intervalToApply) {
                        ForEach(1...11, id: \.self) { semitones in
                            Text(Chart.intervalDisplayText(forNormalizedSemitones: semitones)).tag(semitones)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("chart-pitch-interval")
                    pitchAction("Apply Interval", identifier: "chart-pitch-apply-interval") {
                        applyInterval(intervalToApply)
                    }
                } header: {
                    Text("Transpose Chords")
                } footer: {
                    Text("These actions change chord pitches. Each tap adds another shift; applying an interval again shifts them again.")
                }
                .disabled(!chart.hasCompletedInitialSetup)

                if chart.chordTranspositionSemitones != 0 {
                    Section {
                        pitchAction("Reset Display Offset", identifier: "chart-pitch-reset-offset", action: resetLegacyDisplayOffset)
                    } footer: {
                        Text("Clears only an older display offset. It does not undo earlier changes to chord pitches.")
                    }
                    .disabled(!chart.hasCompletedInitialSetup)
                }
            }
            .navigationTitle("Key & Transposition")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("chart-pitch-close")
                }
            }
        }
    }

    // Use the latest binding for every action, including after a parent edit.
    // These methods also let component tests cover native-picker semantics
    // without inventing an accessibility activation for a picker option.
    func applyChartKey(_ key: DocumentKey) {
        guard chart.hasCompletedInitialSetup else { return }
        _ = chart.setDisplayedDocumentKey(key)
    }

    func selectInstrument(_ view: TranspositionView) {
        guard chart.hasCompletedInitialSetup else { return }
        chart.setInstrumentTranspositionView(view)
    }

    func applyMeasureKey(_ key: DocumentKey) {
        guard let id = editableMeasureID,
              chart.setDisplayedKeyChange(key, atStartOf: id) else { return }
        onMeasureKeyChangeApplied(id)
    }

    func removeMeasureKey() {
        guard let id = editableMeasureID, chart.removeKeyChange(atStartOf: id) else { return }
        onMeasureKeyChangeApplied(id)
    }

    func shiftChords(by delta: Int) {
        guard chart.hasCompletedInitialSetup else { return }
        chart.transposeChordsByHalfSteps(delta)
    }

    func applyInterval(_ semitones: Int) {
        guard chart.hasCompletedInitialSetup, (1...11).contains(semitones) else { return }
        chart.setChordTranspositionSemitones(semitones)
    }

    func resetLegacyDisplayOffset() {
        guard chart.hasCompletedInitialSetup else { return }
        chart.setChordTranspositionSemitones(0)
    }

    private func pitchAction(_ title: String, identifier: String, role: ButtonRole? = nil,
        action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Text(title)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.iChartTapFeedback)
        .accessibilityIdentifier(identifier)
    }

    private func keyPicker(_ title: String, identifier: String, selection: Binding<DocumentKey>) -> some View {
        Picker(selection: selection) {
            Section("Major") {
                ForEach(DocumentKey.standardMajorKeys) { key in
                    Text(key.titleDisplayText).tag(key)
                }
            }
            Section("Minor") {
                ForEach(DocumentKey.standardMinorKeys) { key in
                    Text(key.titleDisplayText).tag(key)
                }
            }
        } label: {
            Text(title)
                .accessibilityIdentifier(identifier)
        }
        .pickerStyle(.menu)
    }
}
