import Foundation

struct EditorToolGuidance: Equatable {
    let title: String
    let steps: [String]
    let context: String?
    let detailsTitle: String
    let details: [EditorToolGuidanceSection]

    init(
        title: String,
        steps: [String],
        context: String? = nil,
        detailsTitle: String,
        details: [EditorToolGuidanceSection] = []
    ) {
        self.title = title
        self.steps = steps
        self.context = context
        self.detailsTitle = detailsTitle
        self.details = details
    }

    /// The purpose and immediate action are sufficient for a tool's hint.
    /// Longer gesture and recovery rules remain in the local guide.
    var accessibilitySummary: String {
        ([title] + steps + [context].compactMap { $0 }).map { text in
            guard let last = text.last, !".!?".contains(last) else { return text }
            return text + "."
        }.joined(separator: " ")
    }

    /// Compatibility/reference text for callers that need the complete guide.
    var referenceText: String {
        ([accessibilitySummary] + details.map { $0.text }).joined(separator: " ")
    }

    func replacingNextAction(_ action: String) -> Self {
        .init(title: title, steps: [action], context: context,
            detailsTitle: detailsTitle, details: details)
    }

    func withContext(_ context: String?) -> Self {
        .init(title: title, steps: steps, context: context,
            detailsTitle: detailsTitle, details: details)
    }
}

struct EditorToolGuidanceSection: Equatable {
    let title: String
    let text: String
    let example: String?
    let isOverview: Bool

    init(title: String, text: String, example: String? = nil, isOverview: Bool = false) {
        self.title = title
        self.text = text
        self.example = example
        self.isOverview = isOverview
    }
}

enum EditorCanvasMode: Hashable {
    case browse
    case measureEdit
    case repeatEdit
    case timeSignatureEdit
    case rhythmicNotationEdit
    case headerEntry
    case chordEntry
    case noteEdit
    case freeHand
    case textEdit
    case formMarkerEdit

    var telemetryValue: String {
        switch self {
        case .browse:
            return "browse"
        case .measureEdit:
            return "measure_edit"
        case .repeatEdit:
            return "repeat_edit"
        case .timeSignatureEdit:
            return "time_signature_edit"
        case .rhythmicNotationEdit:
            return "rhythmic_notation_edit"
        case .headerEntry:
            return "header_entry"
        case .chordEntry:
            return "chord_entry"
        case .noteEdit:
            return "note_edit"
        case .freeHand:
            return "free_hand"
        case .textEdit:
            return "text_edit"
        case .formMarkerEdit:
            return "form_marker_edit"
        }
    }

    var freeHandTabSymbol: String {
        switch self {
        case .browse, .measureEdit, .repeatEdit, .timeSignatureEdit, .rhythmicNotationEdit,
                .headerEntry, .chordEntry, .noteEdit, .freeHand, .textEdit, .formMarkerEdit:
            return "pencil.and.scribble"
        }
    }

    var showsActiveToolControls: Bool {
        switch self {
        case .browse:
            return false
        case .rhythmicNotationEdit:
            return RhythmRecognitionOverhaulGate.shipsDedicatedRhythmTool
        default:
            return true
        }
    }

    var activeToolTitle: String {
        switch self {
        case .browse:
            return "Select"
        case .measureEdit:
            return "Measures"
        case .repeatEdit:
            return "Repeats"
        case .timeSignatureEdit:
            return "Time Signature"
        case .rhythmicNotationEdit:
            return "Rhythm"
        case .headerEntry:
            return "Header"
        case .chordEntry:
            return "Write & Render"
        case .noteEdit:
            return "Rhythm Edit"
        case .freeHand:
            return "Free Ink"
        case .textEdit:
            return "Text"
        case .formMarkerEdit:
            return "Form Markers"
        }
    }

    var activeToolSymbol: String {
        switch self {
        case .browse:
            return "cursorarrow"
        case .measureEdit:
            return "rectangle.split.3x1"
        case .repeatEdit:
            return "repeat"
        case .timeSignatureEdit:
            return "metronome"
        case .rhythmicNotationEdit:
            return "music.note"
        case .headerEntry:
            return "character.cursor.ibeam"
        case .chordEntry:
            return "pencil"
        case .noteEdit:
            return "selection.pin.in.out"
        case .freeHand:
            return "pencil.and.scribble"
        case .textEdit:
            return "text.bubble"
        case .formMarkerEdit:
            return "signpost.right"
        }
    }

    var showsMeasureResizeHandles: Bool {
        self == .browse || self == .measureEdit
    }

    var showsTimeSignatureTargeting: Bool {
        self == .timeSignatureEdit
    }

    var showsRhythmicNotationTargeting: Bool {
        self == .rhythmicNotationEdit
    }

    var showsNoteSelectionTargeting: Bool {
        self == .noteEdit
    }

    var locksDocumentActions: Bool {
        self == .freeHand || self == .headerEntry || self == .chordEntry || self == .noteEdit
    }

    var allowsTopBarExport: Bool {
        self != .freeHand && self != .headerEntry
    }

    var allowsMeasureSelection: Bool {
        self != .freeHand
            && self != .headerEntry
            && self != .chordEntry
            && self != .noteEdit
    }

    func activeToolInstruction(
        layoutStyle: ChartLayoutStyle,
        manualRenderWithPreview: Bool,
        hasFreeInkArticulations: Bool = false,
        usesPaperMeasureLayout: Bool = false
    ) -> String {
        toolGuidance(
            layoutStyle: layoutStyle,
            manualRenderWithPreview: manualRenderWithPreview,
            hasFreeInkArticulations: hasFreeInkArticulations,
            usesPaperMeasureLayout: usesPaperMeasureLayout
        ).referenceText
    }

    func toolGuidance(
        layoutStyle: ChartLayoutStyle,
        manualRenderWithPreview: Bool,
        hasFreeInkArticulations: Bool = false,
        isClosingRepeatSelected: Bool = false,
        isLayoutMeasureSelected: Bool = false,
        usesPaperMeasureLayout: Bool = false
    ) -> EditorToolGuidance {
        if self == .chordEntry, usesPaperMeasureLayout {
            return paperWritingGuidance(layoutStyle: layoutStyle, manualRenderWithPreview: manualRenderWithPreview)
        }
        switch self {
        case .browse:
            var details = [EditorToolGuidanceSection(
                title: "Chords",
                text: "Double-tap a chord to correct it, or select it and choose Correct. Tap the red X to delete only the selected chord, even when the X overlaps another chord.",
                isOverview: true
            ), .init(
                title: "Move a chord",
                text: "Drag a chord with Apple Pencil, then lift to place it. Snap to beat 1 at the first guide or drag closer to the left barline. Cross the barline to move into the previous measure in the row."
            ), .init(
                title: "Resize a chord",
                text: "Tap a chord and drag a side handle to change its width. Reset Width restores automatic fitting for newly converted PDF chords and natural width for other chords. The chord stays in place."
            ), .init(
                title: "Moving text cues",
                text: "Tap a cue to show Aa (Edit), its attached size controls, and the red X (Delete). Edit changes the wording and style of the whole cue. Apply saves the changes and Cancel keeps the cue unchanged. " + Self.cueMoveGuidance
            ), .init(
                title: "Position endings and form markers",
                text: "Drag the vertical arrows to change the height. Reset Position restores automatic height. On an ending, separate arrows move the range and the connected arrow changes its length. Staff spacing stays fixed unless you adjust System Spacing."
            ), .init(
                title: "Edit an ending",
                text: "Tap an ending bracket once to show its handles. Tap the selected bracket again to edit the label, measures or right edge. Tap Apply to save, or choose Delete Ending and confirm."
            ), .init(
                title: "Form markers",
                text: "Tap a form marker and drag its body left or right. You can also choose Larger, Smaller, or Delete."
            ), Self.layoutPlacementGuide, Self.quickPlacementGuide]
            if layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet {
                details.append(Self.measureRowActionsGuide(layoutStyle: layoutStyle))
                details.append(.init(
                    title: "Single and double barlines",
                    text: "Tap a double barline, then tap its red X or Make Single. Both measures stay separate. To merge measures, tap a single barline and use its red X when available.",
                    isOverview: true
                ))
                details.append(.init(
                    title: "Move a measure",
                    text: "Tap a measure. Drag its grab handle or an empty part of it with Apple Pencil. Chords and attached ink follow. "
                        + "Lift to place the measure in the row. "
                        + "Moving or resizing does not add measures. When measures reorder, the dashed outline shows where yours will land."
                ))
                if usesPaperMeasureLayout {
                    details.append(Self.paperMeasureResizeGuide)
                } else if layoutStyle == .rhythmSectionSheet {
                    details.append(Self.rhythmMeasureResizeGuide)
                } else if layoutStyle == .simpleChordSheet {
                    details.append(Self.simpleMeasureResizeGuide)
                }
                if hasFreeInkArticulations {
                    details.append(.init(
                        title: "Converted marks",
                        text: "Tap a converted mark, then drag to move it. Release to attach when the line is visible. Tap its red X to delete."
                    ))
                }
            }
            return .init(
                title: "Edit items on the chart",
                steps: ["Use Apple Pencil to select, move, or delete items on the chart. Scroll with a finger.",
                        isLayoutMeasureSelected
                            ? "Drag the selected measure's grab handle to move it, or its edge handles to resize it."
                            : "Drag a chord to move it. Tap it to resize or delete it."],
                detailsTitle: "Select guide",
                details: details
            )
        case .measureEdit:
            var details: [EditorToolGuidanceSection] = [
                .init(title: "Add measures", text: "Select a measure and tap Add bar after to insert one measure or Add bar stack to choose how many. Add opening bar inserts a new measure before the chart's first measure. Add double bar inserts a new measure after the selection with a double right edge."),
                Self.layoutPlacementGuide,
                Self.quickPlacementGuide,
                .init(title: "Delete one measure", text: usesPaperMeasureLayout
                    ? "Select the measure, tap Delete Measure…, and confirm the measure shown. The measure and its contents are removed, and the remaining measures close its space. Deleting the last written measure leaves a blank writing row."
                    : "Select the measure, tap Delete Measure…, and confirm the measure shown. When the first measure shows Reset Barline…, you can restore its right barline to a single line."),
                .init(title: "Delete a range", text: "Select the first measure and tap Delete Range… to start. Tap the last measure and check the highlighted range, then tap Delete To or Cancel.")
            ]
            if layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet {
                details.insert(Self.measureRowActionsGuide(layoutStyle: layoutStyle), at: 2)
            }
            if usesPaperMeasureLayout {
                details.insert(Self.paperMeasureResizeGuide, at: 1)
            } else if layoutStyle == .simpleChordSheet {
                details.insert(Self.simpleMeasureResizeGuide, at: 1)
            }
            if layoutStyle == .rhythmSectionSheet {
                details[0] = .init(
                    title: "Add measures",
                    text: "Add bar after inserts one measure and gives the row even widths, including when the row is full. Add bar stack chooses how many measures to insert. Add opening bar inserts a new measure before the chart's first measure. Add double bar inserts a new measure after the selection with a double right edge."
                )
                if !usesPaperMeasureLayout {
                    details.insert(Self.rhythmMeasureResizeGuide, at: 1)
                }
            }
            details.insert(.init(
                title: "Add at the end of a repeat",
                text: "Select the last measure of a repeat. Add Inside Repeat includes the new measure in the loop and moves the closing repeat sign. Add After Repeat puts the new measure after the closing sign. If several repeats end there, adding inside extends the outermost repeat. For several measures at the end of a repeat, tap Add bar stack and choose the count and placement. After Repeat is selected when the sheet opens."
            ), at: 1)
            return .init(
                title: "Change measures and rows",
                steps: [isClosingRepeatSelected
                    ? "Choose Add Inside Repeat or Add After Repeat."
                    : "Tap a measure, then choose an action."],
                detailsTitle: "Measures guide",
                details: details
            )
        case .repeatEdit:
            return .init(
                title: "Repeat measures or add an ending",
                steps: ["Tap a measure, then choose a repeat or ending action."],
                detailsTitle: "Repeats and endings",
                details: [
                    .init(title: "Repeat a range", text: "In Repeats, select the first measure and tap Start. Tap the last measure, check the highlight and tap End Repeat. Cancel discards the range without changing the chart. Quick Actions uses Start Repeat and End Repeat. If Quick Actions is hidden, finish with End Repeat in Repeats."),
                    .init(title: "Repeat one measure", text: "In Repeats, select a measure and choose 1 bar to place repeat boundaries around it. This differs from a % chord-repeat symbol."),
                    .init(title: "Endings", text: "Tap Add Ending. Choose a 1st, 2nd or custom ending, check its measures and right edge, then tap Apply. To set the range on the chart, choose Start 1st Ending Here or Start 2nd Ending Here. Tap the last measure and finish the ending. Use Select to move or resize it."),
                    .init(title: "Remove a repeat", text: "In Repeats, select the first or last measure of a repeat, then tap Delete. If repeats share the measure, choose the range to remove."),
                    .init(title: "Edit or remove an ending", text: "In Repeats, select a measure covered by an ending. Tap Edit Ending to change it, or tap Delete Ending and confirm. If endings overlap, choose the ending by label and range.")
                ]
            )
        case .timeSignatureEdit:
            return .init(
                title: "Change the meter from a measure",
                steps: ["Tap the starting measure, then choose a time signature above the chart."],
                detailsTitle: "Time signature guide",
                details: [
                    .init(title: "Choose a time signature", text: "Choose a time signature or tap Custom to choose a numerator from 1 to 24 and a denominator of 2, 4, 8 or 16. Tap Continue to choose how many measures to change."),
                    .init(title: "Choose the scope", text: "Apply Count changes the selected measure and the number of Following measures you enter. Enter 0 to change only the selected measure. iChart adds missing measures and resumes the previous meter afterward unless another change is already there. To Next Meter preserves the next existing change. To End replaces later time-signature changes. Cancel leaves the chart unchanged.")
                ]
            )
        case .rhythmicNotationEdit:
            return .init(
                title: "Write rhythms in a measure",
                steps: ["Tap a measure, then write with Apple Pencil and check the preview."],
                detailsTitle: "Rhythm guide",
                details: [.init(title: "Staff notes", text: "Write one measure at a time. Use Free Ink for staff notes you want to keep handwritten.")]
            )
        case .headerEntry:
            return .init(
                title: "Write the chart heading",
                steps: ["Choose Typed or Handwritten. For handwriting, use the pencil or eraser."],
                detailsTitle: "Header guide",
                details: [
                    .init(title: "Typed or handwritten", text: "The selected mode is blue. Switching keeps both versions. In Typed, edit the title, credit and style note with Keyboard or Scribble. For Scribble, tap the field before writing. Apply saves those fields. Cancel leaves them unchanged. In Handwritten, write directly in the page header.")
                ]
            )
        case .chordEntry:
            return chordEntryGuidance(layoutStyle: layoutStyle, manualRenderWithPreview: manualRenderWithPreview)
        case .noteEdit:
            return .init(
                title: "Edit a rendered rhythm note",
                steps: ["Tap a note, choose Rhythm, then select a new value."],
                detailsTitle: "Rhythm editing guide",
                details: [.init(title: "Handwritten notes", text: "For handwritten notes, use Erase in Free Ink and write the note again.")]
            )
        case .freeHand:
            let supportsSymbolRendering = layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet
            var details = [EditorToolGuidanceSection(
                title: "Handwriting",
                text: "Choose Erase to remove handwriting. Ink in or just below a measure follows it when the layout changes. Ink directly below a chord can follow that chord."
            )]
            if supportsSymbolRendering {
                details += Self.freeInkPenGuidance
            }
            switch layoutStyle {
            case .simpleChordSheet:
                details.append(.init(
                    title: "Marks that can convert",
                    text: "Draw a fermata or accent anywhere. Lift the Pencil and pause to convert. Marks near a rendered chord attach; others float. Use Select to move or delete them."
                ))
            case .rhythmSectionSheet:
                details.append(.init(
                    title: "Marks that can convert",
                    text: "Draw a fermata or accent anywhere. Near a chord, rhythm note, staff ink, or bare staff, the converted mark attaches; in open page space it floats. A marcato (^) needs a nearby chord, rhythm note, or staff ink and otherwise stays handwritten. Lift the Pencil and pause to convert. Use Select to move or delete converted marks."
                ))
            case .leadSheet:
                break
            }
            if supportsSymbolRendering {
                details.append(.init(
                    title: "Rendering symbols",
                    text: "Draw an accent (>) in one or two strokes. Leave clear space around each symbol. Other handwriting stays on the page, and iChart keeps the symbol's original strokes."
                ))
            }
            if hasFreeInkArticulations && supportsSymbolRendering {
                details.append(.init(title: "Restore handwriting", text: "Use Restore Ink to replace a converted mark with its original handwriting."))
            }
            details.append(.init(title: "Move around the page", text: "One finger scrolls. Two fingers pan and zoom."))
            return .init(
                title: "Write notes and reminders on the page",
                steps: [
                    supportsSymbolRendering
                        ? "Write with Apple Pencil. Staff notes stay handwritten. Customize your pen in Pen Settings (Pro)."
                        : "Use Apple Pencil to write, or choose Erase. Staff notes stay handwritten and follow their measure.",
                    supportsSymbolRendering
                        ? "Draw a fermata (arch over a dot) or accent (>). Lift the Pencil and pause to render."
                        : "One finger scrolls. Two fingers pan and zoom."
                ],
                detailsTitle: "Free Ink guide",
                details: details
            )
        case .textEdit:
            return .init(
                title: "Place or edit a text cue",
                steps: ["Tap where the cue should start, then choose Above or Below the measure line.",
                        "Enter the cue with Keyboard or Scribble, then tap Add or Apply."],
                detailsTitle: "Text guide",
                details: [
                    .init(title: "Cue placement", text: "The blue marker shows the cue’s beat. Check the measure and placement in the Text panel before tapping Add."),
                    .init(title: "Text entry", text: "Tap the field before writing with Scribble. In Keyboard, press Return for a new line in the same cue."),
                    .init(title: "Existing cues", text: "Tap a cue with Apple Pencil, then use Aa (Edit) or Delete. Use the cue's attached size controls to resize it. In Edit, choose Bold, Italic and Left, Center, or Right alignment, then tap Apply. These controls format the whole cue; Cancel keeps the cue unchanged."),
                    .init(title: "Moving cues", text: Self.cueMoveGuidance)
                ]
            )
        case .formMarkerEdit:
            return .init(
                title: "Place a form marker",
                steps: ["Tap a measure, then choose a form marker."],
                detailsTitle: "Form Markers guide",
                details: [
                    .init(title: "Place and adjust", text: "After placing a marker, tap it in Select. Drag it left or right, or use the vertical arrows to change its height. Choose Larger, Smaller, or Delete as needed. Moving or resizing a marker leaves staff spacing fixed.")
                ] + RoadmapType.navigationPointMarkerTypes.map {
                    .init(title: $0.editorMenuDisplayText, text: $0.placementMeaning)
                }
            )
        }
    }

    static let freeInkPenGuidance: [EditorToolGuidanceSection] = [
        .init(title: "Pen Settings",
            text: "Basic uses the default Chart Pen. With Pro, open Settings → Pen Settings or tap Pen Settings in Free Ink. Choose Chart Pen, Monoline, or Fountain Pen and set the width. Slide Stabilization right to straighten curves or left for tighter turns.",
            isOverview: true),
        .init(title: "Compare pens",
            text: "Draw a plus sign on the practice staff and switch pens. Fountain Pen makes broad vertical strokes and thin cross strokes. Monoline stays even. Chart Pen makes round strokes that get finer as you write faster."),
        .init(title: "Line presets",
            text: "Try Small writing for letters or Long lines for quick sweeps. Natural turns off line correction. Each preset keeps your pen, width, pressure and taper.",
            isOverview: true),
        .init(title: "Steady your strokes",
            text: "Open More Pen Controls. Try one control at a time. Slide left for Off. StreamLine steadies small letters. Motion Filtering trims sudden bumps. With Motion Filtering on, raise Expression to keep more detail."),
        .init(title: "Pen pressure",
            text: "With Chart Pen or Fountain Pen, raise Pressure Sensitivity for more contrast between light and firm strokes. Pressure Smoothing makes thickness change gradually. Monoline ignores both controls."),
        .init(title: "Finishing strokes",
            text: "Start Taper and End Taper narrow the two tips independently as you write. Tiny dots and ticks keep their weight. Smoothing softens broader bends as you write, even with Stabilization off. Use less if loops get too round."),
        .init(title: "Compare the same strokes",
            text: "Write on the practice staff, then move a slider. Compare Show Original and Show Preview to check loops and corners. Clear Pad removes only practice marks."),
        .init(title: "Save your pen",
            text: "Tap Done to save or Cancel to discard changes. Your pen applies only to new Free Ink strokes in both chart styles. Existing ink keeps its appearance.")
    ]

    private static let cueMoveGuidance = "Press and hold the cue, then drag it in any direction. The blue line stays at the center of its measure until you cross a barline and disappears in the row margin. Lift to place the cue. Staff spacing stays fixed."

    private static let onDeviceChordRecognitionGuide = EditorToolGuidanceSection(
        title: "On-device recognition",
        text: ChordInkWorkflowSettings.onDeviceRecognitionDescription
    )

    private static let layoutPlacementGuide = EditorToolGuidanceSection(
        title: "Layout actions",
        text: "In Select or Measures, tap a measure to enable its Layout actions. Choosing a chord won’t enable them. Gray actions stay visible when unavailable, such as at a page break or key change. Look for Quick Actions to the left of the chart or below the tools in narrow windows or with larger text. Tap the arrow to hide or show them. With accessibility text sizes the tools scroll separately."
    )

    private static let quickPlacementGuide = EditorToolGuidanceSection(
        title: "Add items",
        text: "Open Add Text, Form Markers or Time Signature, then choose where to place the item. For Start Repeat, select the first measure before you tap the button."
    )

    private static func measureRowActionsGuide(layoutStyle: ChartLayoutStyle) -> EditorToolGuidanceSection {
        let move = "Start New Row begins a row at the selection. Join Row Above moves from the start of the row through your selection. Move to Row Below moves from your selection through the end of the row. The rows adjust to fit."
        let align = "Even System Measures gives the measures in the selected row matching widths. Merge with Next Measure removes an eligible divider."
        let fill = layoutStyle == .simpleChordSheet ? " Fill Row expands a lone measure to fill its row." : ""
        return .init(title: "Move and resize rows", text: move + " " + align + fill)
    }

    private static let rhythmMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a Rhythm row",
        text: "Select a measure and drag either edge handle with Apple Pencil. Touching measures share that edge, so resizing adjusts their neighboring widths. Resizing stops at the minimum width, the system edge or a neighboring measure. In an older row, an inside-edge resize can bring up a lone measure on the next row if its full width fits. Manual row or page breaks and key changes keep their boundaries."
    )

    private static let simpleMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a Simple row",
        text: "Select a measure and drag either edge handle with Apple Pencil. Touching measures share that edge, so resizing adjusts their neighboring widths. Resizing stops at the minimum width, the system edge or a neighboring measure. Use the grab handle to move the whole measure."
    )

    private static let paperMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a written measure",
        text: "In Select or Measures, tap a measure and drag either edge handle with Apple Pencil. Touching measures share that edge, so resizing adjusts their neighboring widths. Resizing stops at the minimum width, the system edge or a neighboring measure. A measure drawn away from the row's left edge keeps its placement. Moving or resizing does not add measures. Space left by the edit stays empty after Done or reopening. To add a measure there, write in that space with Write & Render. Use Join Row Above or Move to Row Below to move measures between rows."
    )

    private func chordEntryGuidance(
        layoutStyle: ChartLayoutStyle,
        manualRenderWithPreview: Bool
    ) -> EditorToolGuidance {
        var details = [EditorToolGuidanceSection(
            title: "Chords and chord repeats",
            text: "Write chords and chord-repeat symbols (%) in the blue lanes. Keep suffixes close to their roots. Leave a clear gap before the next chord.",
            example: "C∆7    D−7    G7    %"
        )]
        details.append(Self.onDeviceChordRecognitionGuide)
        if !manualRenderWithPreview {
            details.append(.init(
                title: "Automatic rendering",
                text: "Complete chords render between strokes as you move on with clear gaps. A brief pause finishes the last chord. Barlines and ending brackets wait briefly for their own writing to settle; keep writing elsewhere while ready chords render."
            ))
        }
        switch layoutStyle {
        case .simpleChordSheet:
            details.append(.init(
                title: "Barlines",
                text: "Draw single or double barlines between chords with a gap on both sides. They can be shorter than the lane and drawn in either direction. A lone rendered chord moves to beat 1 when barlines form its measure."
            ))
        case .rhythmSectionSheet:
            details.append(.init(
                title: "Barlines and measures",
                text: "The first chord in each measure renders on beat 1. Draw a barline to split at a rhythmic boundary. Leave a gap on both sides. It can be shorter than the lane and drawn in either direction. A lone rendered chord moves to beat 1 when barlines form its measure. If a note crosses the cut, the line stays as ink. Draw barlines on their own at the empty row end to add measures. Use Measures for other form edits."
            ))
        case .leadSheet:
            break
        }
        details.append(.init(
            title: "Measure repeats",
            text: "Use Repeats for measure repeats or ranges. Drawn bar-and-dot repeat signs are not recognized."
        ))
        details.append(.init(
            title: "Ending brackets",
            text: manualRenderWithPreview
                ? "Draw an ending bracket in the blue lane. Use Review & Render for chord corrections or ending review. Enter the label, check the range and right edge, then confirm the ending."
                : "Draw an ending bracket in the blue lane. Use Review Ending when offered. Enter the label, check the range and right edge, then confirm the ending."
        ))
        details.append(.init(
            title: "Review prompts",
            text: manualRenderWithPreview
                ? "Use Review & Render to check chord guesses, enter missing chords, or review an ending's label and measures. Use Rewrite This Chord, when offered, to clear just that chord's draft strokes and write it again."
                : "Use Review Chord to check a chord guess, Fix Writing for unclear or unplaced writing, and Review Ending to check an ending's label and measures. Use Rewrite This Chord, when offered, to clear just that chord's draft strokes and write it again."
        ))
        details.append(.init(
            title: "Your source writing",
            text: "Unplaced ink stays on the page. Rendering replaces only the writing used by the rendered notation. Original chord strokes stay saved with their chords. Delete asks for confirmation, then removes all unrendered writing in Write & Render; rendered notation and Free Ink stay unchanged. Use Erase to change only one mark."
        ))
        return .init(
            title: "Turn handwriting into chart notation",
            steps: [
                "Write with Apple Pencil in a highlighted lane and leave space between chords.",
                manualRenderWithPreview
                    ? "Check the previews. Tap Render for ready ink, or Review & Render when entries need attention."
                    : "Complete chords render between strokes as you move on. Pause to finish the last chord. Follow review prompts when offered."
            ],
            context: manualRenderWithPreview ? "Rendering: Manual" : "Rendering: Automatic",
            detailsTitle: "Write & Render guide",
            details: details
        )
    }

    private func paperWritingGuidance(layoutStyle: ChartLayoutStyle, manualRenderWithPreview: Bool) -> EditorToolGuidance {
        .init(
            title: "Write your chart",
            steps: [
                "Write chords and barlines with Apple Pencil in a blue lane. Leave gaps. Closing a measure adds its missing left edge.",
                manualRenderWithPreview
                    ? "Check the previews, then tap Render or Review & Render. Tap Done to finish the row."
                    : "Chords render as you write. Pause for the last mark, follow any review prompts, then tap Done."
            ],
            context: manualRenderWithPreview ? "Rendering: Manual" : "Rendering: Automatic",
            detailsTitle: "Write & Render guide",
            details: [
                Self.onDeviceChordRecognitionGuide,
                .init(title: "Start anywhere",
                    text: "Rows start without printed end barlines. Draw a starting barline or write a chord first and close its measure. iChart adds a missing left edge. Two double barlines enclose one measure. Tap the space between barlines in Select to choose that measure. Barlines can be shorter than the lane. Draw them nearly vertical, upward or downward, with a gap on each side."
                        + (layoutStyle == .rhythmSectionSheet ? " The Rhythm staff stays visible." : "")),
                .init(title: "Finish the row",
                    text: "Tap Done to fit new measures that start near the left edge. Measures drawn farther along, or already positioned in Select, keep their placement. In Select, drag the grab handle to move a measure or an edge handle to resize it. Touching measures share that edge. Gaps stay empty after Done or reopening. Write in a gap to add a measure."),
                .init(title: "Keep writing",
                    text: manualRenderWithPreview
                        ? "Write in any empty row, including its right end. Keep chord suffixes close to their roots. Check the previews before rendering. A lone chord in a newly formed measure sits on beat 1."
                        : "Write chords and barlines in the same pass, including at the right end of a row. Keep suffixes close to their roots. Completed marks render while unfinished writing stays on the page. A lone chord in a newly formed measure sits on beat 1."),
                .init(title: "Review writing",
                    text: manualRenderWithPreview
                        ? "Use Review & Render to check chord guesses, enter a missing chord, or choose an ending's label and measures. Use Rewrite This Chord, when offered, to clear just that chord's draft strokes and write it again."
                        : "Use Review Chord for a chord guess, Fix Writing for unclear or unplaced writing, and Review Ending for an ending's label and measures. Use Rewrite This Chord, when offered, to clear just that chord's draft strokes and write it again. Your unfinished handwriting stays on the page; keep writing elsewhere while completed marks render."),
                .init(title: "Ending brackets",
                    text: "Draw a long roof near the top of the blue lane across the intended measures, with a short downward hook at the left. Add a right hook for a closed ending, or leave that edge open. "
                        + (manualRenderWithPreview
                            ? "Use Review & Render to choose the label and check the measure range and right edge."
                            : "Use Review Ending when offered to choose the label and check the measure range and right edge.")),
                .init(title: "Repeats",
                    text: "Use Repeats for measure and range repeats. Chord-repeat symbols (%) can be handwritten in the lane. Drawn bar-and-dot repeat signs are not recognized."),
                .init(title: "Your source writing",
                    text: "Rendering replaces only the strokes used by that notation. Original chord strokes stay saved with their chords. Unfinished writing stays in the lane; Free Ink stays on the page. Delete asks for confirmation, then removes all unrendered Write & Render ink; rendered notation and Free Ink stay unchanged. Use Erase to change only one mark.")
            ])
    }

    var allowsNoteSelection: Bool {
        self == .noteEdit
    }

    var allowsDirectRhythmicNotationInk: Bool {
        self == .rhythmicNotationEdit
            && RhythmRecognitionOverhaulGate.shipsDedicatedRhythmTool
    }

    var allowsPageInkEditing: Bool {
        self == .freeHand
    }

    var allowsHeaderInkEditing: Bool {
        self == .headerEntry
    }

    var allowsChordInkEditing: Bool {
        self == .chordEntry
    }

    var allowsChordObjectEditing: Bool {
        self == .browse || self == .chordEntry
    }

    var allowsCueTextEditing: Bool {
        self == .browse || self == .textEdit
    }

    var allowsHeaderAuthoringSelection: Bool {
        self == .browse
    }

    var requiresChordSelectionBeforeObjectActions: Bool {
        self == .browse || self == .chordEntry
    }

    var drawsAllChordObjectEditBoxes: Bool {
        self == .chordEntry
    }

    var drawsAllChordObjectEditControls: Bool {
        false
    }

    var allowsNoteSelectionInk: Bool {
        self == .noteEdit
    }

    var allowsAnyInkEditing: Bool {
        allowsPageInkEditing
            || allowsHeaderInkEditing
            || allowsChordInkEditing
            || allowsDirectRhythmicNotationInk
            || allowsNoteSelectionInk
    }

    var allowsPassiveInkPersistence: Bool {
        allowsPageInkEditing || allowsHeaderInkEditing
    }

    var restrictsPageScrollToOutsideMargins: Bool {
        allowsAnyInkEditing
    }
}
