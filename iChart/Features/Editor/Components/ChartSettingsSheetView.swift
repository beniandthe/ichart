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
