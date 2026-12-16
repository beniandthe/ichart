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
    let bullets: [String]
    let example: String?
    let isOverview: Bool

    /// Keep a plain-text version for callers that need the whole section.
    var text: String { bullets.joined(separator: " ") }

    init(title: String, bullets: [String], example: String? = nil, isOverview: Bool = false) {
        self.title = title
        self.bullets = bullets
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
                bullets: [
                    "Double-tap a chord to edit it, or select it and tap Correct.",
                    "Tap a chord, then tap the red X to delete it."
                ],
                isOverview: true
            ), .init(
                title: "Move a chord",
                bullets: [
                    "Drag a chord with Apple Pencil, then lift to place it.",
                    "Drag to the first guide to snap to beat 1.",
                    "Drag past the left barline to move the chord to the previous measure."
                ]
            ), .init(
                title: "Resize a chord",
                bullets: [
                    "Tap a chord and drag a side handle to change its width.",
                    "Tap Reset Width to let iChart size the chord."
                ]
            ), .init(
                title: "Moving text cues",
                bullets: [
                    "Tap a cue, then tap Aa to edit its text or style.",
                    "Use the size controls on the cue to resize it.",
                    "Tap the red X to delete the cue."
                ] + Self.cueMoveGuidance
            ), .init(
                title: "Position endings and form markers",
                bullets: [
                    "Drag the vertical arrows to change the height.",
                    "Reset Position restores automatic height.",
                    "To move an ending, drag the separate arrows. To change its length, drag the connected arrow."
                ]
            ), .init(
                title: "Edit an ending",
                bullets: [
                    "Tap an ending bracket once to show its handles.",
                    "Tap the selected bracket again to edit the label, measures or right edge.",
                    "Tap Apply to save, or choose Delete Ending and confirm."
                ]
            ), .init(
                title: "Form markers",
                bullets: [
                    "Tap a form marker and drag its body left or right.",
                    "You can also choose Larger, Smaller, or Delete."
                ]
            ), Self.layoutPlacementGuide, Self.quickPlacementGuide]
            if layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet {
                details.append(Self.measureRowActionsGuide(layoutStyle: layoutStyle))
                details.append(.init(
                    title: "Single and double barlines",
                    bullets: [
                        "To change a double barline to a single barline, tap it and choose Make Single or the red X.",
                        "To merge two measures, tap the single barline between them, then tap the red X or Delete."
                    ],
                    isOverview: true
                ))
                details.append(.init(
                    title: "Move a measure",
                    bullets: [
                        "Select a measure and drag its grab handle or an empty part of the measure with Apple Pencil.",
                        "The chords and attached ink move with the measure.",
                        "Lift the Pencil when the dashed outline is where you want the measure."
                    ]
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
                        bullets: [
                            "Tap a converted mark, then drag to move it.",
                            "To attach the mark, lift the Pencil when the line appears.",
                            "Tap its red X to delete."
                        ]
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
                .init(title: "Add measures", bullets: [
                    "Select a measure. Tap Add bar after for one measure or Add bar stack for several.",
                    "Tap Add opening bar to insert a measure at the start of the chart.",
                    "Tap Add double bar to insert a measure that ends with a double barline."
                ]),
                Self.layoutPlacementGuide,
                Self.quickPlacementGuide,
                .init(title: "Delete one measure", bullets: usesPaperMeasureLayout
                    ? [
                        "Select a measure, tap Delete Measure… and check the measure number before you confirm.",
                        "This deletes the measure and its contents. The other measures move over to fill the gap."
                    ]
                    : [
                        "Select a measure, tap Delete Measure… and check the measure number before you confirm.",
                        "To change the first measure’s right barline to a single line, tap Reset Barline… when available."
                    ]),
                .init(title: "Delete a range", bullets: [
                    "Select the first measure and tap Delete Range… to start.",
                    "Tap the last measure and check the highlighted range, then tap Delete To or Cancel."
                ])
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
                    bullets: [
                        "Tap Add bar after to insert a measure and even out the row.",
                        "Tap Add bar stack to insert several measures.",
                        "Tap Add opening bar to insert a measure at the start of the chart.",
                        "Tap Add double bar to insert a measure that ends with a double barline."
                    ]
                )
                if !usesPaperMeasureLayout {
                    details.insert(Self.rhythmMeasureResizeGuide, at: 1)
                }
            }
            details.insert(.init(
                title: "Add at the end of a repeat",
                bullets: [
                    "Select the last measure of a repeat.",
                    "Choose Add Inside Repeat to play the new measure on each pass.",
                    "Choose Add After Repeat to play it after the last pass.",
                    "If several repeats end there, adding inside extends the outermost repeat.",
                    "To add several measures, tap Add bar stack and choose the count and placement."
                ]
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
                    .init(title: "Repeat a range", bullets: [
                        "In Repeats, select the first measure and tap Start.",
                        "Tap the last measure, check the highlight and tap End Repeat.",
                        "Tap Cancel to start over.",
                        "You can also tap Start Repeat and End Repeat in Quick Actions."
                    ]),
                    .init(title: "Repeat one measure", bullets: [
                        "Select the measure and tap 1 bar to put repeat signs around it.",
                        "For a chord repeat, write % in Write & Render."
                    ]),
                    .init(title: "Endings", bullets: [
                        "Tap Add Ending.",
                        "Choose a 1st, 2nd or custom ending, check its measures and right edge, then tap Apply.",
                        "To set the range on the chart, choose Start 1st Ending Here or Start 2nd Ending Here.",
                        "Tap the last measure and finish the ending.",
                        "Use Select to move or resize it."
                    ]),
                    .init(title: "Remove a repeat", bullets: [
                        "In Repeats, select the first or last measure of a repeat, then tap Delete.",
                        "If repeats share the measure, choose the range to remove."
                    ]),
                    .init(title: "Edit or remove an ending", bullets: [
                        "In Repeats, select a measure covered by an ending.",
                        "Tap Edit Ending to change it, or tap Delete Ending and confirm.",
                        "If endings overlap, choose the ending by label and range."
                    ])
                ]
            )
        case .timeSignatureEdit:
            return .init(
                title: "Change the meter from a measure",
                steps: ["Tap the starting measure, then choose a time signature above the chart."],
                detailsTitle: "Time signature guide",
                details: [
                    .init(title: "Choose a time signature", bullets: [
                        "Choose a time signature or tap Custom to choose a numerator from 1 to 24 and a denominator of 2, 4, 8 or 16.",
                        "Tap Continue to choose how many measures to change."
                    ]),
                    .init(title: "Choose the scope", bullets: [
                        "Set Following measures to the number of measures to include after this one, then tap Apply Count.",
                        "Enter 0 for the selected measure alone.",
                        "iChart adds measures if needed. The previous meter resumes afterward unless another change starts there.",
                        "Choose To Next Meter to stop at the next time signature.",
                        "Choose To End to replace all later time signatures."
                    ])
                ]
            )
        case .rhythmicNotationEdit:
            return .init(
                title: "Write rhythms in a measure",
                steps: ["Tap a measure, then write with Apple Pencil and check the preview."],
                detailsTitle: "Rhythm guide",
                details: [.init(title: "Staff notes", bullets: [
                    "Write one measure at a time.",
                    "Use Free Ink for staff notes you want to keep handwritten."
                ])]
            )
        case .headerEntry:
            return .init(
                title: "Write the chart heading",
                steps: ["Choose Typed or Handwritten. For handwriting, use the pencil or eraser."],
                detailsTitle: "Header guide",
                details: [
                    .init(title: "Typed or handwritten", bullets: [
                        "In Typed, edit the title, credit and style note with Keyboard or Scribble.",
                        "For Scribble, tap the field before writing.",
                        "Tap Apply to save the header.",
                        "In Handwritten, write directly in the page header."
                    ])
                ]
            )
        case .chordEntry:
            return chordEntryGuidance(layoutStyle: layoutStyle, manualRenderWithPreview: manualRenderWithPreview)
        case .noteEdit:
            return .init(
                title: "Edit a rendered rhythm note",
                steps: ["Tap a note, choose Rhythm, then select a new value."],
                detailsTitle: "Rhythm editing guide",
                details: [.init(title: "Handwritten notes", bullets: ["For handwritten notes, use Erase in Free Ink and write the note again."])]
            )
        case .freeHand:
            let supportsSymbolRendering = layoutStyle == .simpleChordSheet || layoutStyle == .rhythmSectionSheet
            var details = [EditorToolGuidanceSection(
                title: "Handwriting",
                bullets: [
                    "Choose Erase to remove handwriting.",
                    "Ink in or just below a measure follows it when the layout changes.",
                    "Ink directly below a chord can follow that chord."
                ]
            )]
            if supportsSymbolRendering {
                details += Self.freeInkPenGuidance
            }
            switch layoutStyle {
            case .simpleChordSheet:
                details.append(.init(
                    title: "Marks that can convert",
                    bullets: [
                        "Draw a fermata or accent anywhere.",
                        "Lift the Pencil and pause to convert.",
                        "Draw near a chord to attach the mark, or in open space to place it on its own.",
                        "Use Select to move or delete them."
                    ]
                ))
            case .rhythmSectionSheet:
                details.append(.init(
                    title: "Marks that can convert",
                    bullets: [
                        "Draw a fermata or accent anywhere.",
                        "Draw near a chord, rhythm note, staff ink or staff to attach the mark.",
                        "Draw in open space to place the mark on its own.",
                        "For a marcato (^), draw near a chord, rhythm note or staff ink.",
                        "Lift the Pencil and pause to convert.",
                        "Use Select to move or delete converted marks."
                    ]
                ))
            case .leadSheet:
                break
            }
            if supportsSymbolRendering {
                details.append(.init(
                    title: "Rendering symbols",
                    bullets: [
                        "Draw an accent (>) in one or two strokes.",
                        "Leave space around each symbol."
                    ]
                ))
            }
            if hasFreeInkArticulations && supportsSymbolRendering {
                details.append(.init(title: "Restore handwriting", bullets: ["Use Restore Ink to replace a converted mark with its original handwriting."]))
            }
            details.append(.init(title: "Move around the page", bullets: [
                "One finger scrolls.",
                "Two fingers pan and zoom."
            ]))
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
                    .init(title: "Cue placement", bullets: [
                        "The blue marker shows the cue’s beat.",
                        "Check the measure and placement in the Text panel before tapping Add."
                    ]),
                    .init(title: "Text entry", bullets: [
                        "Tap the field before writing with Scribble.",
                        "In Keyboard, press Return for a new line in the same cue."
                    ]),
                    .init(title: "Existing cues", bullets: [
                        "Tap a cue with Apple Pencil, then use Aa (Edit) or Delete.",
                        "Use the size controls on the cue to resize it.",
                        "Choose Bold, Italic or an alignment, then tap Apply."
                    ]),
                    .init(title: "Moving cues", bullets: Self.cueMoveGuidance)
                ]
            )
        case .formMarkerEdit:
            return .init(
                title: "Place a form marker",
                steps: ["Tap a measure, then choose a form marker."],
                detailsTitle: "Form Markers guide",
                details: [
                    .init(title: "Place and adjust", bullets: [
                        "After placing a marker, tap it in Select.",
                        "Drag it left or right, or use the vertical arrows to change its height.",
                        "Tap Larger or Smaller to resize the marker, or Delete to remove it."
                    ])
                ] + RoadmapType.navigationPointMarkerTypes.map {
                    .init(title: $0.editorMenuDisplayText, bullets: [$0.placementMeaning])
                }
            )
        }
    }

    static let freeInkPenGuidance: [EditorToolGuidanceSection] = [
        .init(title: "Pen Settings",
            bullets: [
                "Basic uses the default Chart Pen.",
                "With Pro, open Settings → Pen Settings or tap Pen Settings in Free Ink.",
                "Choose Chart Pen, Monoline, or Fountain Pen and set the width.",
                "Slide Stabilization right to straighten curves or left for tighter turns."
            ],
            isOverview: true),
        .init(title: "Compare pens",
            bullets: [
                "Draw a plus sign on the practice staff and switch pens.",
                "Fountain Pen makes broad vertical strokes and thin cross strokes.",
                "Monoline gives every stroke the same width.",
                "Chart Pen makes round strokes that get finer as you write faster."
            ]),
        .init(title: "Line presets",
            bullets: [
                "Try Small writing for letters or Long lines for quick sweeps.",
                "Natural turns off line correction."
            ],
            isOverview: true),
        .init(title: "Steady your strokes",
            bullets: [
                "Open More Pen Controls. Try one control at a time. Slide left for Off.",
                "StreamLine steadies small letters.",
                "Motion Filtering trims sudden bumps.",
                "With Motion Filtering on, raise Expression to keep more detail."
            ]),
        .init(title: "Pen pressure",
            bullets: [
                "With Chart Pen or Fountain Pen, raise Pressure Sensitivity for more contrast between light and firm strokes.",
                "Pressure Smoothing makes thickness change gradually.",
                "For an even line at any pressure, choose Monoline."
            ]),
        .init(title: "Finishing strokes",
            bullets: [
                "Use Start Taper and End Taper to narrow either end of a stroke.",
                "Raise Smoothing to soften bends. Lower it for tighter loops."
            ]),
        .init(title: "Compare the same strokes",
            bullets: [
                "Write on the practice staff, then move a slider.",
                "Compare Show Original and Show Preview to check loops and corners.",
                "Clear Pad removes only practice marks."
            ]),
        .init(title: "Save your pen",
            bullets: [
                "Tap Done to save or Cancel to discard changes.",
                "Pen settings apply to new Free Ink strokes."
            ])
    ]

    private static let cueMoveGuidance = [
        "Press and hold the cue, then drag it in any direction.",
        "Drag across a barline to move the cue to another measure. The blue line marks the measure.",
        "Lift to place the cue."
    ]

    private static let onDeviceChordRecognitionGuide = EditorToolGuidanceSection(
        title: "On-device recognition",
        bullets: [ChordInkWorkflowSettings.onDeviceRecognitionDescription]
    )

    private static let layoutPlacementGuide = EditorToolGuidanceSection(
        title: "Layout actions",
        bullets: [
            "In Select or Measures, tap a measure to use its Layout actions.",
            "A page break or key change can limit which rows you can join.",
            "Look for Quick Actions beside the chart or below the tools.",
            "Tap the arrow to hide or show Quick Actions.",
            "With larger text, scroll through the tools for more actions."
        ]
    )

    private static let quickPlacementGuide = EditorToolGuidanceSection(
        title: "Add items",
        bullets: [
            "Open Add Text, Form Markers or Time Signature, then choose where to place the item.",
            "For Start Repeat, select the first measure before you tap the button."
        ]
    )

    private static func measureRowActionsGuide(layoutStyle: ChartLayoutStyle) -> EditorToolGuidanceSection {
        var bullets = [
            "Start New Row begins a row at the selection.",
            "Join Row Above moves from the start of the row through your selection.",
            "Move to Row Below moves from your selection through the end of the row.",
            "Even System Measures gives the measures in the selected row matching widths.",
            "Use Merge with Next Measure to combine two adjacent measures."
        ]
        if layoutStyle == .simpleChordSheet {
            bullets.append("Fill Row expands a lone measure to fill its row.")
        }
        return .init(title: "Move and resize rows", bullets: bullets)
    }

    private static let rhythmMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a Rhythm row",
        bullets: [
            "Select a measure and drag either edge handle with Apple Pencil.",
            "Drag a shared barline to give one measure more room and the other less.",
            "If you run out of room, move a measure to another row.",
            "To join rows, check for a row break, page break or key change first."
        ]
    )

    private static let simpleMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a Simple row",
        bullets: [
            "Select a measure and drag either edge handle with Apple Pencil.",
            "Drag a shared barline to give one measure more room and the other less.",
            "If you run out of room, move a measure to another row.",
            "Use the grab handle to move the whole measure."
        ]
    )

    private static let paperMeasureResizeGuide = EditorToolGuidanceSection(
        title: "Resize a written measure",
        bullets: [
            "In Select or Measures, tap a measure and drag either edge handle with Apple Pencil.",
            "Drag a shared barline to give one measure more room and the other less.",
            "Use Write & Render to add a measure in a gap.",
            "Use Join Row Above or Move to Row Below to move measures between rows."
        ]
    )

    private static func reviewBullets(manualRenderWithPreview: Bool) -> [String] {
        let rewrite = "Tap Rewrite This Chord to erase that chord’s draft and try again."
        if manualRenderWithPreview {
            return [
                "Tap Review & Render to check suggested chords, enter missing chords or review an ending’s label and measures.",
                rewrite
            ]
        }
        return [
            "Tap Review Chord to check a suggested chord.",
            "Tap Fix Writing to review marks iChart couldn’t read or place.",
            "Use Review Ending to check an ending's label and measures.",
            rewrite
        ]
    }

    private func chordEntryGuidance(
        layoutStyle: ChartLayoutStyle,
        manualRenderWithPreview: Bool
    ) -> EditorToolGuidance {
        var details = [EditorToolGuidanceSection(
            title: "Chords and chord repeats",
            bullets: [
                "Write chords and chord-repeat symbols (%) in the blue lanes.",
                "Keep suffixes close to their roots.",
                "Leave a clear gap before the next chord."
            ],
            example: "C∆7    D−7    G7    %"
        )]
        details.append(Self.onDeviceChordRecognitionGuide)
        if !manualRenderWithPreview {
            details.append(.init(
                title: "Automatic rendering",
                bullets: [
                    "Leave a gap between chords so they render as you write.",
                    "Pause to finish the last chord."
                ]
            ))
        }
        switch layoutStyle {
        case .simpleChordSheet:
            details.append(.init(
                title: "Barlines",
                bullets: [
                    "Draw single or double barlines between chords with a gap on both sides.",
                    "Draw up or down. A short, nearly vertical line works.",
                    "A single chord in a measure goes on beat 1."
                ]
            ))
        case .rhythmSectionSheet:
            details.append(.init(
                title: "Barlines and measures",
                bullets: [
                    "The first chord in each measure renders on beat 1.",
                    "Draw a barline at a beat where you want to split a measure. Leave a gap on each side.",
                    "Draw up or down. A short, nearly vertical line works.",
                    "If a note crosses the split, erase the barline and try again between notes.",
                    "Draw barlines at the end of a row to add empty measures.",
                    "Use Measures to edit existing measures."
                ]
            ))
        case .leadSheet:
            break
        }
        details.append(.init(
            title: "Measure repeats",
            bullets: [
                "Use Repeats for measure repeats or ranges.",
                "Drawn bar-and-dot repeat signs are not recognized."
            ]
        ))
        details.append(.init(
            title: "Ending brackets",
            bullets: [
                "Draw an ending bracket in the blue lane.",
                manualRenderWithPreview
                    ? "Use Review & Render for chord corrections or ending review."
                    : "Use Review Ending when offered.",
                "Enter the label, check the range and right edge, then confirm the ending."
            ]
        ))
        details.append(.init(
            title: "Review prompts",
            bullets: Self.reviewBullets(manualRenderWithPreview: manualRenderWithPreview)
        ))
        details.append(.init(
            title: "Edit or clear handwriting",
            bullets: [
                "Finish any handwriting left in the lane.",
                "iChart saves the original handwriting with each chord.",
                "To clear all unrendered writing in Write & Render, tap Delete and confirm.",
                "To change one mark, use Erase."
            ]
        ))
        return .init(
            title: "Turn handwriting into chart notation",
            steps: [
                "Write with Apple Pencil in a highlighted lane and leave space between chords.",
                manualRenderWithPreview
                    ? "Check the previews. Tap Render for ready ink, or Review & Render when entries need attention."
                    : "Chords render as you write. Pause for the last chord and follow any review prompts."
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
                "Write chords and barlines with Apple Pencil in a blue lane. Leave space between chords and on each side of a barline.",
                manualRenderWithPreview
                    ? "Check the previews, then tap Render or Review & Render. Tap Done to finish the row."
                    : "Chords render as you write. Pause for the last mark, follow any review prompts, then tap Done."
            ],
            context: manualRenderWithPreview ? "Rendering: Manual" : "Rendering: Automatic",
            detailsTitle: "Write & Render guide",
            details: [
                Self.onDeviceChordRecognitionGuide,
                .init(title: "Start anywhere",
                    bullets: [
                        "Start with a barline or write the first chord.",
                        "If you start with a chord, draw the closing barline and iChart adds the opening one.",
                        "Tap the space between barlines in Select to choose that measure.",
                        "Draw barlines up or down. Leave a gap on each side."
                    ] + (layoutStyle == .rhythmSectionSheet ? ["Use Free Ink for handwritten notes on the staff."] : [])),
                .init(title: "Finish the row",
                    bullets: [
                        "Start near the left edge and tap Done to fit the measures to the row.",
                        "To leave space at the start of a row, draw the first barline farther to the right.",
                        "In Select, drag the grab handle to move a measure or an edge handle to resize it.",
                        "Drag a shared barline to adjust the widths on either side.",
                        "Write in a gap to add a measure."
                    ]),
                .init(title: "Keep writing",
                    bullets: manualRenderWithPreview
                        ? [
                            "Write in an empty part of the row.",
                            "Keep chord suffixes close to their roots.",
                            "Check the previews before rendering.",
                            "A single chord in a measure goes on beat 1."
                        ]
                        : [
                            "Write chords and barlines together.",
                            "Keep suffixes close to their roots.",
                            "A single chord in a measure goes on beat 1."
                        ]),
                .init(title: "Review writing",
                    bullets: Self.reviewBullets(manualRenderWithPreview: manualRenderWithPreview)
                        + (manualRenderWithPreview ? [] : [
                            "Finish any handwriting left in the lane."
                        ])),
                .init(title: "Ending brackets",
                    bullets: [
                        "Draw a bracket across the measures near the top of the blue lane. Start with a short hook down on the left.",
                        "Add a right hook for a closed ending, or leave that edge open.",
                        manualRenderWithPreview
                            ? "Use Review & Render to choose the label and check the measure range and right edge."
                            : "Use Review Ending when offered to choose the label and check the measure range and right edge."
                    ]),
                .init(title: "Repeats",
                    bullets: [
                        "Use Repeats for measure and range repeats.",
                        "Chord-repeat symbols (%) can be handwritten in the lane.",
                        "Drawn bar-and-dot repeat signs are not recognized."
                    ]),
                .init(title: "Edit or clear handwriting",
                    bullets: [
                        "iChart saves the original handwriting with each chord.",
                        "To clear all unrendered writing in Write & Render, tap Delete and confirm.",
                        "To change one mark, use Erase."
                    ])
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
