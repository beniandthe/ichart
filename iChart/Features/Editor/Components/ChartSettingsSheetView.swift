import SwiftUI

/// The editor supplies values and admission rules, and dismisses this screen
/// before dispatching a selected destination from its sheet onDismiss callback.
struct ChartSettingsEntry: Identifiable {
    let id: String
    let title: String
    var value: String? = nil
    let detail: String
    let systemImage: String
    var isEnabled = true
    var disabledReason: String? = nil
    var role: ButtonRole? = nil
    var showsDisclosureIndicator = true
}

struct ChartSettingsSection: Identifiable {
    let id: String
    let title: String
    let entries: [ChartSettingsEntry]
}

struct ChartSettingsSheetView: View {
    let sections: [ChartSettingsSection]
    let onSelect: (String) -> Void
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Choose a setting to edit this chart. Appearance changes also apply to future PDF exports.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chart-settings-instruction")
                }

                ForEach(sections) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            entryRow(entry)
                        }
                    } header: {
                        Text(section.title)
                            .textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .accessibilityIdentifier("chart-settings-list")
            .navigationTitle("Chart Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", action: onClose)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("chart-settings-close")
                }
            }
        }
    }

    private func entryRow(_ entry: ChartSettingsEntry) -> some View {
        Button(role: entry.role) {
            guard entry.isEnabled else { return }
            onSelect(entry.id)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: entry.systemImage)
                    .font(.body)
                    .frame(width: 24)
                    .frame(minHeight: 24)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title)
                        .font(.headline)
                        .foregroundStyle(entry.role == .destructive ? Color.red : .primary)
                    if let value = entry.value, !value.isEmpty {
                        Text(value)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                    Text(entry.detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !entry.isEnabled, let reason = entry.disabledReason, !reason.isEmpty {
                        Text(reason)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                if entry.showsDisclosureIndicator {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                        .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            // List exposes the label through its generated native button.
            // Keep its identifier and spoken content on that label.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.title)
            .accessibilityValue(entry.value ?? "")
            .accessibilityHint(!entry.isEnabled ? (entry.disabledReason ?? entry.detail) : entry.detail)
            .accessibilityIdentifier(entry.id)
        }
        .buttonStyle(.iChartTapFeedback)
        .disabled(!entry.isEnabled)
    }
}

/// A sheet-local draft keeps opening, choosing and cancelling nonmutating.
/// The optional persisted interval distinguishes a new Off chart from a
/// legacy chart whose enabled numbering has always meant every measure.
struct ChartMeasureNumberSettingsDraft {
    let chartID: UUID
    var showsNumbers: Bool
    var intervalText: String

    init(chart: Chart) {
        chartID = chart.id
        showsNumbers = chart.showsMeasureNumbers
        let interval = chart.measureNumberInterval != nil || chart.showsMeasureNumbers
            ? chart.resolvedMeasureNumberInterval : ChartMeasureNumberDisplay.preferredNewInterval
        intervalText = String(interval)
    }

    var validatedInterval: Int? {
        let value = intervalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
              let interval = Int(value) else { return nil }
        return ChartMeasureNumberDisplay.validatedInterval(interval)
    }

    var previewText: String? {
        guard let interval = validatedInterval else { return nil }
        let numbers = stride(from: interval, through: ChartMeasureNumberDisplay.maximumLabelOrdinal, by: interval)
            .filter { $0 > 1 }
        let preview = numbers.prefix(3).map(String.init).joined(separator: ", ")
        return preview + (numbers.count > 3 ? ", …" : "")
    }

}

struct ChartMeasureNumberSettingsSheetView: View {
    @Binding private var chart: Chart
    let onClose: () -> Void
    @State private var draft: ChartMeasureNumberSettingsDraft
    @ScaledMetric(relativeTo: .body) private var actionButtonWidth: CGFloat = 64

    init(chart: Binding<Chart>, onClose: @escaping () -> Void) {
        _chart = chart
        self.onClose = onClose
        _draft = State(initialValue: ChartMeasureNumberSettingsDraft(chart: chart.wrappedValue))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Enter how often measure numbers appear. Every 4 shows 4, 8, 12 and so on; measure 1 is not labeled. Numbers stay above their own opening barline, including when they overlap other content. Labels stop at 1000. This changes the chart and PDF without moving measures, chords or ink. Tap Apply to save.")
                        .font(.system(.subheadline))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chart-measure-numbers-instruction")
                    Toggle("Show Measure Numbers", isOn: $draft.showsNumbers)
                        .accessibilityIdentifier("chart-measure-numbers-shown")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Show every")
                            .fixedSize(horizontal: false, vertical: true)
                        IChartTypedTextField(
                            placeholder: "Number of measures",
                            text: $draft.intervalText,
                            // iPad's floating number pad can cover the sheet's
                            // actions. Keep digits on the regular on-screen
                            // keyboard; the draft still validates whole numbers.
                            keyboardType: .numbersAndPunctuation,
                            accessibilityIdentifier: "chart-measure-numbers-custom-input",
                            accessibilityLabel: "Show every N measures",
                            accessibilityHint: "Enter a whole number from 1 to 1000 using the on-screen keyboard, then tap Apply.",
                            inputPolicy: .keyboardOnly,
                            compact: true
                        )
                        Text("measures")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if draft.validatedInterval == nil {
                            Text("Enter a whole number from 1 to 1000.")
                                .font(.system(.subheadline))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("chart-measure-numbers-validation")
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Numbering Interval")
                } footer: {
                    Text("The interval is remembered even when numbers are off.")
                }

                if let preview = draft.previewText {
                    Section {
                        Text(preview)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("chart-measure-numbers-preview")
                    } header: {
                        Text(draft.showsNumbers ? "Number Preview" : "Preview When Shown")
                    } footer: {
                        Text("Written empty measures are counted. Charts can continue past measure 1000; later measures have no number labels.")
                    }
                }
            }
            .font(.system(.body))
            .accessibilityIdentifier("chart-measure-numbers-form")
            .navigationTitle("Measure Numbers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onClose) {
                        Text("Cancel")
                            .fixedSize(horizontal: true, vertical: false)
                            .lineLimit(1)
                            .frame(minWidth: actionButtonWidth, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("chart-measure-numbers-cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: apply) {
                        Text("Apply")
                            .fixedSize(horizontal: true, vertical: false)
                            .lineLimit(1)
                            .frame(minWidth: actionButtonWidth, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.validatedInterval == nil)
                        .accessibilityIdentifier("chart-measure-numbers-apply")
                }
            }
        }
    }

    private func apply() {
        guard chart.id == draft.chartID else {
            onClose()
            return
        }
        guard let interval = draft.validatedInterval else { return }
        _ = chart.setMeasureNumberDisplay(shows: draft.showsNumbers, interval: interval)
        onClose()
    }
}
