import PencilKit
import SwiftUI

/// The practice canvas belongs to the sheet and never receives a chart binding.
struct FreeInkPenSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var style: FreeInkPenStyle
    @State private var width: Double
    @State private var practiceSession = UUID()
    let onApply: (FreeInkPenSettings) -> Void

    init(settings: FreeInkPenSettings, onApply: @escaping (FreeInkPenSettings) -> Void) {
        _style = State(initialValue: settings.style)
        _width = State(initialValue: settings.width)
        self.onApply = onApply
    }

    private var settings: FreeInkPenSettings {
        FreeInkPenSettings(style: style, width: width)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Pen style") {
                    ForEach(FreeInkPenStyle.allCases, id: \.self) { candidate in
                        Button {
                            style = candidate
                        } label: {
                            HStack {
                                Text(candidate.displayName)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if style == candidate {
                                    Image(systemName: "checkmark")
                                        .accessibilityHidden(true)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(style == candidate ? [.isSelected] : [])
                        .accessibilityIdentifier("free-ink-pen-style-\(candidate.rawValue)")
                    }
                }

                Section("Line width") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(width, format: .number.precision(.fractionLength(1))) pt")
                            .monospacedDigit()
                        Slider(value: $width, in: FreeInkPenSettings.widthRange, step: 0.1) {
                            Text("Pen width")
                        }
                        .accessibilityValue("\(width, format: .number.precision(.fractionLength(1))) points")
                        .accessibilityIdentifier("free-ink-pen-width")
                    }
                }

                Section {
                    ZStack {
                        practicePaper
                            .accessibilityHidden(true)
                        FreeInkPracticeCanvas(settings: settings)
                            .id(practiceSession)
                    }
                    .frame(height: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    Button("Clear Pad") { practiceSession = UUID() }
                        .accessibilityIdentifier("free-ink-clear-practice-staff")
                } header: {
                    Text("Practice staff")
                } footer: {
                    Text("Try the pen here with Apple Pencil. Tap Done to use it for new Free Ink. Practice marks stay off your chart.")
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
        .accessibilityIdentifier("free-ink-pen-settings-sheet")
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

private struct FreeInkPracticeCanvas: UIViewRepresentable {
    let settings: FreeInkPenSettings

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        LeadSheetLiveInkCanvasAppearancePolicy.configure(canvas)
        canvas.drawingPolicy = .pencilOnly
        canvas.isScrollEnabled = false
        canvas.tool = settings.tool
        canvas.accessibilityIdentifier = "free-ink-practice-staff"
        canvas.accessibilityLabel = "Practice staff"
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let tool = settings.tool
        if let current = canvas.tool as? PKInkingTool,
           current.inkType == tool.inkType, current.width == tool.width {
            return
        }
        canvas.tool = tool
    }
}
