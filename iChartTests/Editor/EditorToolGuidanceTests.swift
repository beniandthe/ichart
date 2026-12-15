#if canImport(UIKit) && canImport(PencilKit)
import XCTest
@testable import iChart

final class EditorToolGuidanceTests: XCTestCase {
    func testGuidesDescribeActionsWithoutRetellingPastFixes() {
        let retired = ["even when the X overlaps", "both measures stay separate",
            "after Done or reopening", "staff spacing stays fixed", "moving or resizing does not add measures"]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [true, false] {
                for mode in [EditorCanvasMode.browse, .measureEdit, .chordEntry, .textEdit, .formMarkerEdit] {
                    let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: false,
                        hasFreeInkArticulations: true, usesPaperMeasureLayout: paper)
                    for phrase in retired {
                        XCTAssertFalse(guide.referenceText.localizedCaseInsensitiveContains(phrase), phrase)
                    }
                    if mode == .browse {
                        let bullets = guide.details.flatMap(\.bullets)
                        XCTAssertTrue(bullets.contains { $0.contains("chord") && $0.contains("red X") && $0.contains("delete") })
                        XCTAssertTrue(bullets.contains { $0.contains("double barline") && $0.contains("Make Single") })
                        XCTAssertTrue(bullets.contains { $0.contains("merge two measures") && $0.contains("single barline") })
                    }
                }
            }
        }
    }

    func testGuideDetailsProvideSeparateReadableStepsInBothChartStyles() {
        let modes: [EditorCanvasMode] = [.browse, .measureEdit, .repeatEdit, .timeSignatureEdit,
            .rhythmicNotationEdit, .headerEntry, .chordEntry, .noteEdit, .freeHand, .textEdit, .formMarkerEdit]
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for mode in modes {
                for manual in [false, true] {
                    let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: manual,
                        hasFreeInkArticulations: true, usesPaperMeasureLayout: true)
                    for section in guide.details {
                        XCTAssertFalse(section.title.isEmpty)
                        XCTAssertFalse(section.bullets.isEmpty, section.title)
                        for bullet in section.bullets {
                            XCTAssertFalse(bullet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            XCTAssertFalse(bullet.contains("\n"), section.title)
                            XCTAssertLessThanOrEqual(bullet.count, 150, "\(section.title) • \(bullet)")
                        }
                    }
                }
            }
        }
    }

    func testOnDeviceRecognitionGuidancePreservesWritingActionsAcrossStylesAndModes() throws {
        XCTAssertFalse(ChordInkWorkflowSettings.defaultOnlineRecognition)
        XCTAssertNotEqual(ChordInkWorkflowSettings.onlineRecognitionKey,
                          ChordInkWorkflowSettings.manualRenderWithPreviewKey)
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                for paper in [false, true] {
                    let guidance = EditorCanvasMode.chordEntry.toolGuidance(
                        layoutStyle: style, manualRenderWithPreview: manual,
                        usesPaperMeasureLayout: paper)
                    XCTAssertEqual(guidance.steps.count, 2)
                    XCTAssertFalse(guidance.steps[0].contains("Online"))
                    XCTAssertEqual(guidance.context, manual ? "Rendering: Manual" : "Rendering: Automatic")
                    let recognition = try XCTUnwrap(guidance.details.first {
                        $0.title == "On-device recognition"
                    })
                    XCTAssertEqual(recognition.text, ChordInkWorkflowSettings.onDeviceRecognitionDescription)
                    XCTAssertFalse(guidance.referenceText.contains("Pen Settings"))
                    XCTAssertFalse(guidance.referenceText.contains("line correction"))
                    XCTAssertTrue(recognition.text.contains("Automatic and Manual"))
                    XCTAssertTrue(recognition.text.contains("without an account or internet connection"))
                    XCTAssertTrue(guidance.referenceText.contains("iChart saves the original handwriting with each chord."))
                    XCTAssertTrue(recognition.text.contains("chords, barlines and ending brackets on your iPad"))
                    XCTAssertFalse(guidance.referenceText.contains("OpenAI"))
                    XCTAssertFalse(guidance.referenceText.contains("Turn the setting off"))
                    XCTAssertTrue(guidance.steps[1].contains(manual ? "Render" : "Pause"))
                }
            }
        }
    }

    func testPaperWritingGuideExplainsSelectableEnclosedSpacesInBothStyles() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let guidance = EditorCanvasMode.chordEntry.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual,
                    usesPaperMeasureLayout: true)
                XCTAssertTrue(guidance.steps[0].contains("Leave space between chords and on each side of a barline."))
                XCTAssertTrue(guidance.referenceText.contains("Start with a barline or write the first chord."))
                XCTAssertTrue(guidance.referenceText.contains("draw the closing barline and iChart adds the opening one"))
                let measures = EditorCanvasMode.measureEdit.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual,
                    usesPaperMeasureLayout: true)
                XCTAssertTrue(measures.referenceText.contains("check the measure number before you confirm"))
                XCTAssertTrue(measures.referenceText.contains("This deletes the measure and its contents. The other measures move over to fill the gap."))
                XCTAssertFalse(measures.referenceText.contains("Reset Barline"))
                XCTAssertTrue(guidance.referenceText.contains("Start near the left edge and tap Done to fit the measures to the row."))
                XCTAssertTrue(guidance.referenceText.contains("Draw barlines up or down. Leave a gap on each side."))
                XCTAssertTrue(guidance.referenceText.contains(
                    "Tap the space between barlines in Select to choose that measure."))
                XCTAssertTrue(guidance.referenceText.contains(
                    "To leave space at the start of a row, draw the first barline farther to the right."))
                XCTAssertTrue(guidance.referenceText.contains(
                    "Write in a gap to add a measure."))
                XCTAssertTrue(EditorCanvasMode.browse.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual).referenceText.contains(
                    "Lift the Pencil when the dashed outline is where you want the measure."))
            }
        }
    }

    func testWritingGuidanceIdentifiesInputAndRenderingModeAcrossBothLayouts() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let guidance = EditorCanvasMode.chordEntry.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual)
                XCTAssertEqual(guidance.title, "Turn handwriting into chart notation")
                XCTAssertEqual(guidance.steps.count, 2)
                XCTAssertTrue(guidance.steps[0].contains("Apple Pencil"))
                XCTAssertTrue(guidance.steps[0].contains("highlighted lane"))
                XCTAssertTrue(guidance.steps[0].contains("leave space"))
                XCTAssertEqual(guidance.context, manual ? "Rendering: Manual" : "Rendering: Automatic")
                if manual {
                    XCTAssertTrue(guidance.steps[1].contains("Check the previews"))
                    XCTAssertTrue(guidance.steps[1].contains("Render"))
                    XCTAssertTrue(guidance.steps[1].contains("Review & Render"))
                } else {
                    XCTAssertTrue(guidance.steps[1].contains("Chords render as you write."))
                    XCTAssertTrue(guidance.steps[1].contains("Pause for the last chord"))
                    XCTAssertTrue(guidance.steps[1].contains("follow any review prompts."))
                    XCTAssertFalse(guidance.steps[1].contains("Render"))
                }
                // Advanced rules should not displace the next action above
                // the canvas, but must remain available from the same tool.
                XCTAssertFalse(guidance.accessibilitySummary.contains("bar-and-dot"))
                XCTAssertTrue(guidance.referenceText.contains("chord-repeat symbols (%)"))
                XCTAssertTrue(guidance.referenceText.contains("Use Repeats for measure repeats or ranges."))
                XCTAssertTrue(guidance.referenceText.contains("Drawn bar-and-dot repeat signs are not recognized."))
                XCTAssertTrue(guidance.referenceText.contains("Finish any handwriting left in the lane."))
            }
        }
    }

    func testAutomaticGuideExplainsSpacingAndPauseWhileManualUsesPreviews() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let automatic = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let cadence = try XCTUnwrap(automatic.details.first { $0.title == "Automatic rendering" })
            XCTAssertTrue(cadence.text.contains("Leave a gap between chords so they render as you write."))
            XCTAssertTrue(cadence.text.contains("Pause to finish the last chord."))
            XCTAssertTrue(automatic.referenceText.contains("Use Review Ending when offered."))
            XCTAssertTrue(automatic.referenceText.contains("Tap Review Chord to check a suggested chord."))
            XCTAssertTrue(automatic.steps[1].contains("follow any review prompts."),
                "Review is conditional on an offered prompt while ordinary Automatic writing continues")
            XCTAssertFalse(automatic.steps[1].contains("Review & Render"))

            let manual = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: true)
            XCTAssertNil(manual.details.first { $0.title == "Automatic rendering" })
            XCTAssertEqual(manual.steps[1],
                "Check the previews. Tap Render for ready ink, or Review & Render when entries need attention.")
        }
        XCTAssertTrue(ChordInkWorkflowSettings.automaticRenderingDescription.contains("Leave space between chords"))
        XCTAssertTrue(ChordInkWorkflowSettings.automaticRenderingDescription.contains("renders as you move on"))
        XCTAssertTrue(ChordInkWorkflowSettings.automaticRenderingDescription.contains("Pause to finish the last chord"))
        XCTAssertEqual(ChordInkWorkflowSettings.manualRenderingDescription,
            "Check the previews, then tap Render or Review & Render.")
    }

    func testBarlineGuideKeepsLayoutSpecificConstraintsAndLegacyScope() {
        for manual in [false, true] {
            let simple = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: .simpleChordSheet, manualRenderWithPreview: manual)
            let rhythm = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: .rhythmSectionSheet, manualRenderWithPreview: manual)
            let legacy = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: .leadSheet, manualRenderWithPreview: manual)
            XCTAssertTrue(simple.referenceText.contains("Draw single or double barlines between chords with a gap on both sides"))
            XCTAssertFalse(simple.referenceText.contains("split a measure"))
            XCTAssertTrue(rhythm.referenceText.contains("Draw a barline at a beat where you want to split a measure"))
            XCTAssertTrue(rhythm.referenceText.contains("Leave a gap on each side."))
            XCTAssertTrue(rhythm.referenceText.contains("If a note crosses the split, erase the barline and try again between notes."))
            XCTAssertTrue(rhythm.referenceText.contains("Draw barlines at the end of a row to add empty measures."))
            XCTAssertTrue(rhythm.referenceText.contains("Use Measures to edit existing measures."))
            for guide in [simple, rhythm] {
                XCTAssertTrue(guide.referenceText.contains("Draw up or down. A short, nearly vertical line works."))
            }
            XCTAssertFalse(legacy.referenceText.contains("split"))
        }
    }

    func testFreeInkExplainerNamesTheTwoSharedSymbolsAndKeepsRecoveryInItsGuide() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            // Free Ink conversion does not depend on Write & Render's mode.
            for manual in [false, true] {
                let guidance = EditorCanvasMode.freeHand.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual,
                    hasFreeInkArticulations: true)
                XCTAssertEqual(guidance.title, "Write notes and reminders on the page")
                XCTAssertEqual(guidance.steps.count, 2)
                XCTAssertTrue(guidance.steps[0].contains("Staff notes stay handwritten"))
                XCTAssertTrue(guidance.steps[0].contains("Pen Settings"))
                XCTAssertTrue(guidance.steps[0].contains("Pen Settings (Pro)"))
                XCTAssertTrue(guidance.referenceText.contains("Basic uses the default Chart Pen."))
                XCTAssertTrue(guidance.referenceText.contains("With Pro, open Settings → Pen Settings"))
                XCTAssertTrue(guidance.referenceText.contains("Slide Stabilization right"))
                XCTAssertTrue(guidance.referenceText.contains("or left for tighter turns"))
                XCTAssertTrue(guidance.referenceText.contains("More Pen Controls"))
                XCTAssertTrue(guidance.referenceText.contains("StreamLine steadies small letters."))
                XCTAssertTrue(guidance.referenceText.contains("With Motion Filtering on, raise Expression"))
                XCTAssertTrue(guidance.referenceText.contains("Try one control at a time"))
                XCTAssertTrue(guidance.referenceText.contains("Slide left for Off."))
                XCTAssertTrue(guidance.referenceText.contains("Show Original"))
                XCTAssertTrue(guidance.referenceText.contains("Show Preview"))
                XCTAssertTrue(guidance.referenceText.contains("Clear Pad removes only practice marks."))
                XCTAssertTrue(guidance.referenceText.contains("Done to save or Cancel to discard changes"))
                XCTAssertTrue(guidance.referenceText.contains("Raise Smoothing to soften bends. Lower it for tighter loops."))
                XCTAssertTrue(guidance.referenceText.contains("Pressure Sensitivity"))
                XCTAssertTrue(guidance.referenceText.contains("Start Taper and End Taper"))
                XCTAssertTrue(guidance.referenceText.contains("Pressure Smoothing makes thickness change gradually."))
                XCTAssertTrue(guidance.referenceText.contains("Pen settings apply to new Free Ink strokes."))
                XCTAssertTrue(guidance.referenceText.contains("Settings → Pen Settings"))
                XCTAssertTrue(guidance.referenceText.contains("Small writing"))
                XCTAssertTrue(guidance.referenceText.contains("Long lines"))
                XCTAssertTrue(guidance.referenceText.contains("Natural turns off line correction"))
                XCTAssertTrue(guidance.referenceText.contains("Cancel"))
                XCTAssertTrue(guidance.referenceText.contains("practice staff"))
                XCTAssertTrue(guidance.referenceText.contains("Chart Pen, Monoline, or Fountain Pen"))
                XCTAssertTrue(guidance.referenceText.contains("straighten curves"))
                XCTAssertTrue(guidance.referenceText.contains("broad vertical strokes and thin cross strokes"))
                XCTAssertTrue(guidance.referenceText.contains("Monoline gives every stroke the same width."))
                XCTAssertTrue(guidance.referenceText.contains("finer as you write faster"))
                XCTAssertTrue(guidance.steps[1].contains("fermata (arch over a dot)"))
                XCTAssertTrue(guidance.steps[1].contains("accent (>)"))
                XCTAssertTrue(guidance.steps[1].contains("Lift the Pencil and pause to render"))
                XCTAssertTrue(guidance.accessibilitySummary.contains("fermata"))
                XCTAssertFalse(guidance.accessibilitySummary.contains("marcato"))
                XCTAssertTrue(guidance.referenceText.contains("One finger scrolls"))
                XCTAssertTrue(guidance.referenceText.contains("Two fingers pan and zoom"))
                XCTAssertTrue(guidance.referenceText.contains("Choose Erase to remove handwriting."))
                XCTAssertTrue(guidance.referenceText.contains("Draw an accent (>) in one or two strokes"))
                XCTAssertTrue(guidance.referenceText.contains("Leave space around each symbol."))
                XCTAssertTrue(guidance.referenceText.contains("Ink in or just below a measure follows it"))
                XCTAssertTrue(guidance.referenceText.contains("Ink directly below a chord can follow that chord"))
                XCTAssertTrue(guidance.referenceText.contains("Restore Ink to replace a converted mark with its original handwriting"))
                XCTAssertEqual(guidance.referenceText.contains("marcato"), style == .rhythmSectionSheet)
                let withoutMarks = EditorCanvasMode.freeHand.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual)
                XCTAssertFalse(withoutMarks.referenceText.contains("Restore Ink"),
                    "Restoration is offered after the chart contains a converted mark")
            }
        }
        let legacy = EditorCanvasMode.freeHand.toolGuidance(
            layoutStyle: .leadSheet, manualRenderWithPreview: false,
            hasFreeInkArticulations: true)
        XCTAssertFalse(legacy.referenceText.contains("More Pen Controls"))
        XCTAssertFalse(legacy.referenceText.contains("Restore Ink"))
        XCTAssertFalse(legacy.referenceText.contains("pause to convert"))
        XCTAssertFalse(legacy.accessibilitySummary.contains("fermata"))
        XCTAssertFalse(legacy.accessibilitySummary.contains("accent"))
        XCTAssertTrue(legacy.steps[1].contains("One finger scrolls"))
    }

    func testMeasuresGuideExplainsDirectRowActionsAndAvailability() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guidance = EditorCanvasMode.measureEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertEqual(guidance.steps, ["Tap a measure, then choose an action."])
            XCTAssertTrue(guidance.referenceText.contains("tap Delete Measure… and check the measure number before you confirm."))
            XCTAssertTrue(guidance.referenceText.contains("tap Delete Range… to start. Tap the last measure"))
            XCTAssertTrue(guidance.referenceText.contains("Look for Quick Actions beside the chart or below the tools."))
            XCTAssertTrue(guidance.referenceText.contains("Tap the arrow to hide or show Quick Actions."))
            XCTAssertTrue(guidance.referenceText.contains("With larger text, scroll through the tools for more actions."))
            XCTAssertTrue(guidance.referenceText.contains("check the highlighted range, then tap Delete To or Cancel."))
            XCTAssertTrue(guidance.referenceText.contains("In Select or Measures, tap a measure to use its Layout actions."))
            XCTAssertTrue(guidance.referenceText.contains("Start New Row begins a row at the selection."))
            XCTAssertTrue(guidance.referenceText.contains("A page break or key change can limit which rows you can join."))
            XCTAssertTrue(guidance.referenceText.contains("Even System Measures"))
            XCTAssertTrue(guidance.referenceText.contains("Use Merge with Next Measure to combine two adjacent measures."))
            XCTAssertTrue(guidance.referenceText.contains("Join Row Above moves from the start of the row through your selection"))
            XCTAssertTrue(guidance.referenceText.contains("Move to Row Below moves from your selection through the end of the row"))
            let selectGuide = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(selectGuide.referenceText.contains("Look for Quick Actions beside the chart or below the tools."))
            XCTAssertTrue(selectGuide.referenceText.contains("In Select or Measures, tap a measure to use its Layout actions."))
            XCTAssertTrue(selectGuide.referenceText.contains("Open Add Text, Form Markers or Time Signature"))
            XCTAssertTrue(selectGuide.referenceText.contains("then choose where to place the item."))
            XCTAssertTrue(selectGuide.referenceText.contains("For Start Repeat, select the first measure"))
            XCTAssertTrue(selectGuide.referenceText.contains("Even System Measures"))
            if style == .rhythmSectionSheet {
                XCTAssertTrue(guidance.referenceText.contains("Tap Add bar after to insert a measure and even out the row."))
                XCTAssertTrue(guidance.referenceText.contains("If you run out of room, move a measure to another row."))
                XCTAssertTrue(selectGuide.referenceText.contains("To join rows, check for a row break, page break or key change first."))
                XCTAssertFalse(selectGuide.referenceText.contains("Fill Row"))
            } else {
                XCTAssertFalse(guidance.details.contains { $0.title == "Resize a Rhythm row" })
                XCTAssertFalse(selectGuide.details.contains { $0.title == "Resize a Rhythm row" })
                XCTAssertTrue(selectGuide.referenceText.contains("Fill Row expands a lone measure to fill its row."))
            }
        }
    }

    func testSelectGuideShowsLayoutPromptForMeasureSelection() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let guidance = EditorCanvasMode.browse.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: false, isLayoutMeasureSelected: true,
                    usesPaperMeasureLayout: paper)
                let paperPrompt = "Drag the selected measure's grab handle to move it, or its edge handles to resize it."
                let legacyPrompt = "Drag the grab handle to move the measure. Use an inside handle or the row’s right handle to resize."
                XCTAssertTrue(guidance.steps.contains(paperPrompt))
                XCTAssertFalse(guidance.steps.contains(legacyPrompt))
                XCTAssertTrue(guidance.referenceText.contains("Drag a shared barline to give one measure more room and the other less."))
                XCTAssertFalse(guidance.steps.contains("Drag a chord to move it. Tap it to resize or delete it."))
            }
        }
    }

    func testLegacyMeasureResizeGuideExplainsHowToMakeRoomUsingBothEdges() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for mode in [EditorCanvasMode.browse, .measureEdit] {
                let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: false,
                    usesPaperMeasureLayout: false)
                let title = style == .simpleChordSheet ? "Resize a Simple row" : "Resize a Rhythm row"
                let resize = try XCTUnwrap(guide.details.first { $0.title == title })
                XCTAssertTrue(resize.text.contains("drag either edge handle"))
                XCTAssertTrue(resize.text.contains("Drag a shared barline to give one measure more room and the other less."))
                XCTAssertTrue(resize.text.contains("If you run out of room, move a measure to another row."))
                XCTAssertNil(guide.details.first { $0.title == "Resize a written measure" })
            }
        }
    }

    func testMeasuresGuideNamesRepeatChoicesForAClosingRepeat() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let ordinary = EditorCanvasMode.measureEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let closingRepeat = EditorCanvasMode.measureEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false, isClosingRepeatSelected: true)

            XCTAssertFalse(ordinary.accessibilitySummary.contains("Add Inside Repeat"))
            XCTAssertEqual(closingRepeat.steps, ["Choose Add Inside Repeat or Add After Repeat."])
            XCTAssertTrue(closingRepeat.referenceText.contains("Add Inside Repeat to play the new measure on each pass"))
            XCTAssertTrue(closingRepeat.referenceText.contains("Add After Repeat to play it after the last pass."))
            XCTAssertTrue(closingRepeat.referenceText.contains("adding inside extends the outermost repeat."))
            XCTAssertTrue(closingRepeat.referenceText.contains("tap Add bar stack and choose the count and placement."))
        }
    }

    func testRepeatGuideExplainsStartFinishCancelAndAlternateQuickActions() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.repeatEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(guide.referenceText.contains("In Repeats, select the first measure and tap Start."))
            XCTAssertTrue(guide.referenceText.contains("tap Start Repeat and End Repeat in Quick Actions."))
            XCTAssertTrue(guide.referenceText.contains("Tap the last measure, check the highlight and tap End Repeat."))
            XCTAssertFalse(guide.referenceText.contains("where you started"))
            XCTAssertTrue(guide.referenceText.contains("choose the range to remove"))
            XCTAssertTrue(guide.referenceText.contains("Tap Cancel to start over."))
            XCTAssertTrue(guide.referenceText.contains("tap 1 bar to put repeat signs around it."))
            XCTAssertTrue(guide.referenceText.contains("For a chord repeat, write % in Write & Render."))
            XCTAssertTrue(guide.referenceText.contains("tap Delete. If repeats share the measure"))
            XCTAssertTrue(guide.referenceText.contains("tap Delete Ending and confirm"))
            XCTAssertFalse(guide.referenceText.contains("Stop"))
        }
    }

    func testSelectGuideDistinguishesAnnotationHeightFromEndingRange() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(guide.referenceText.contains("vertical arrows to change the height"))
            XCTAssertTrue(guide.referenceText.contains("Reset Position restores automatic height"))
            XCTAssertTrue(guide.referenceText.contains("To move an ending, drag the separate arrows."))
            XCTAssertTrue(guide.referenceText.contains("To change its length, drag the connected arrow."))
            XCTAssertTrue(guide.referenceText.contains("edit the label, measures or right edge"))
        }
    }

    func testSelectionGuideOnlyOffersConvertedMarkActionsWhenPresent() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let empty = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let withMarks = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false,
                hasFreeInkArticulations: true)
            XCTAssertTrue(empty.referenceText.contains("To merge two measures, tap the single barline between them, then tap the red X or Delete."))
            XCTAssertFalse(empty.referenceText.contains("Tap a converted mark"))
            XCTAssertTrue(withMarks.referenceText.contains("Tap a converted mark, then drag to move it."))
            XCTAssertTrue(withMarks.referenceText.contains("To attach the mark, lift the Pencil when the line appears."))
            XCTAssertTrue(withMarks.referenceText.contains("Tap its red X to delete."))
        }
    }

    func testSelectionGuideExplainsDirectChordDragAndSeparateControlsInBothStyles() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let guidance = EditorCanvasMode.browse.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual)
                XCTAssertTrue(guidance.steps.joined().contains("Use Apple Pencil to select, move, or delete"))
                XCTAssertTrue(guidance.steps.joined().contains("Scroll with a finger"))
                XCTAssertTrue(guidance.referenceText.contains("Drag a chord with Apple Pencil, then lift to place it"))
                XCTAssertTrue(guidance.referenceText.contains("Tap a chord, then tap the red X to delete it."))
                XCTAssertTrue(guidance.referenceText.contains("To merge two measures, tap the single barline between them"))
                XCTAssertTrue(guidance.steps.contains("Drag a chord to move it. Tap it to resize or delete it."))
                XCTAssertTrue(guidance.referenceText.contains("Tap a chord and drag a side handle to change its width."))
                XCTAssertTrue(guidance.referenceText.contains("To change a double barline to a single barline, tap it and choose Make Single or the red X."))
                XCTAssertTrue(guidance.referenceText.contains("Drag to the first guide to snap to beat 1."))
                XCTAssertTrue(guidance.referenceText.contains("Drag past the left barline to move the chord to the previous measure."))
                XCTAssertTrue(guidance.referenceText.contains("Double-tap a chord to edit it, or select it and tap Correct."))
            }
        }
    }

    func testRecoveryOverridesKeepPurposeModeAndDetailedHelp() {
        let original = EditorCanvasMode.chordEntry.toolGuidance(
            layoutStyle: .rhythmSectionSheet, manualRenderWithPreview: false)
        let recovered = original.replacingNextAction("Erase the highlighted barline, then redraw it.")
        XCTAssertEqual(recovered.title, original.title)
        XCTAssertEqual(recovered.context, original.context)
        XCTAssertEqual(recovered.details, original.details)
        XCTAssertEqual(recovered.steps, ["Erase the highlighted barline, then redraw it."])
        XCTAssertEqual(original.steps.count, 2)
        XCTAssertEqual(original.withContext("Measure 8 selected").context, "Measure 8 selected")
    }

    func testFormAndMeterGuidesNameTheirDirectControlsInBothStyles() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let form = EditorCanvasMode.formMarkerEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertEqual(form.steps, ["Tap a measure, then choose a form marker."])
            XCTAssertTrue(form.referenceText.contains("After placing a marker, tap it in Select."))
            XCTAssertTrue(form.referenceText.contains("use the vertical arrows to change its height"))
            XCTAssertTrue(form.referenceText.contains("Tap Larger or Smaller to resize the marker, or Delete to remove it."))
            let meter = EditorCanvasMode.timeSignatureEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(meter.steps.contains("Tap the starting measure, then choose a time signature above the chart."))
            XCTAssertTrue(meter.referenceText.contains("tap Custom to choose"))
            XCTAssertFalse(meter.referenceText.contains("n/d"))
            XCTAssertTrue(meter.referenceText.contains("Tap Continue to choose how many measures to change."))
        }
    }

    func testTextGuideNamesPlacementAndEditingInBothStyles() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guidance = EditorCanvasMode.textEdit.toolGuidance(layoutStyle: style,
                manualRenderWithPreview: false)
            XCTAssertTrue(guidance.steps.contains("Tap where the cue should start, then choose Above or Below the measure line."))
            XCTAssertTrue(guidance.steps.contains("Enter the cue with Keyboard or Scribble, then tap Add or Apply."))
            XCTAssertTrue(guidance.referenceText.contains("Tap the field before writing with Scribble."))
            XCTAssertTrue(guidance.referenceText.contains("The blue marker shows the cue’s beat."))
            XCTAssertTrue(guidance.referenceText.contains("Press and hold the cue, then drag it in any direction"))
            XCTAssertTrue(guidance.referenceText.contains("Drag across a barline to move the cue to another measure."))
            XCTAssertTrue(guidance.referenceText.contains("The blue line marks the measure."))
            XCTAssertTrue(guidance.referenceText.contains("Lift to place the cue."))
            for label in ["Bold", "Italic", "alignment", "then tap Apply", "use Aa (Edit) or Delete"] {
                XCTAssertTrue(guidance.referenceText.contains(label), label)
            }
            for label in ["size controls on the cue", "press Return for a new line in the same cue"] {
                XCTAssertTrue(guidance.referenceText.contains(label), label)
            }
            for retiredLabel in ["Larger", "Smaller", "Text Preview", "Use + to Add", "checkmark to Apply"] {
                XCTAssertFalse(guidance.referenceText.contains(retiredLabel), retiredLabel)
            }
            XCTAssertFalse(guidance.referenceText.contains("Reset Position"))
        }
    }

    func testHeaderGuideUsesWrittenInputAndDraftActionsInBothStyles() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guidance = EditorCanvasMode.headerEntry.toolGuidance(layoutStyle: style,
                manualRenderWithPreview: false)
            XCTAssertTrue(guidance.steps[0].contains("Choose Typed"))
            XCTAssertTrue(guidance.steps[0].contains("pencil or eraser"))
            XCTAssertFalse(guidance.referenceText.contains("Pen Settings"))
            for label in ["In Typed, edit the title, credit and style note with Keyboard or Scribble.",
                          "For Scribble, tap the field before writing.", "Tap Apply to save the header.",
                          "In Handwritten, write directly in the page header."] {
                XCTAssertTrue(guidance.referenceText.contains(label), label)
            }
            XCTAssertFalse(guidance.accessibilitySummary.contains("keyboard icon"))
        }
    }

    func testPaperGuideTeachesDrawingRecoveryAndSourceInkWithoutAddingWritingSteps() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for manual in [false, true] {
                let guide = EditorCanvasMode.chordEntry.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual, usesPaperMeasureLayout: true)
                XCTAssertEqual(guide.steps.count, 2)
                XCTAssertTrue(guide.steps[0].contains("Apple Pencil"))
                XCTAssertTrue(guide.steps[1].contains("Done"))
                XCTAssertEqual(guide.steps[1].contains("Review & Render"), manual)
                XCTAssertEqual(guide.steps[1].contains("Pause for the last mark"), !manual)
                XCTAssertTrue(guide.referenceText.contains("Start with a barline or write the first chord."))
                XCTAssertTrue(guide.referenceText.contains("Drag a shared barline to adjust the widths on either side."))
                XCTAssertEqual(guide.referenceText.contains("Use Free Ink for handwritten notes on the staff."),
                               style == .rhythmSectionSheet)
                let endings = try XCTUnwrap(guide.details.first { $0.title == "Ending brackets" })
                XCTAssertTrue(endings.text.contains("Draw a bracket across the measures near the top of the blue lane."))
                XCTAssertTrue(endings.text.contains("Start with a short hook down on the left."))
                XCTAssertTrue(endings.text.contains("right hook for a closed ending, or leave that edge open"))
                XCTAssertTrue(endings.text.contains(manual ? "Review & Render" : "Review Ending"))
                let recovery = try XCTUnwrap(guide.details.first { $0.title == "Review writing" })
                XCTAssertTrue(recovery.text.contains("Tap Rewrite This Chord to erase that chord’s draft and try again."))
                if manual {
                    XCTAssertTrue(recovery.text.contains("Tap Review & Render to check suggested chords, enter missing chords or review an ending’s label and measures."))
                    XCTAssertFalse(recovery.text.contains("Fix Writing"))
                } else {
                    XCTAssertTrue(recovery.text.contains("Fix Writing to review marks iChart couldn’t read or place"))
                    XCTAssertTrue(recovery.text.contains("Finish any handwriting left in the lane."))
                }
                let source = try XCTUnwrap(guide.details.first { $0.title == "Edit or clear handwriting" })
                XCTAssertTrue(source.text.contains("iChart saves the original handwriting with each chord."))
                XCTAssertTrue(source.text.contains("To clear all unrendered writing in Write & Render, tap Delete and confirm."))
                XCTAssertTrue(source.text.contains("To change one mark, use Erase."))
                XCTAssertTrue(guide.referenceText.contains("Drawn bar-and-dot repeat signs are not recognized"))
                XCTAssertFalse(guide.accessibilitySummary.contains("Delete"),
                               "Keep deletion instructions in the Guide so the writing steps stay short")
            }
        }
    }

    func testMeasureInsertionGuideDistinguishesANewMeasureFromEditingItsBoundary() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let guide = EditorCanvasMode.measureEdit.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: false, usesPaperMeasureLayout: paper)
                let insertion = try XCTUnwrap(guide.details.first { $0.title == "Add measures" })
                XCTAssertTrue(insertion.text.contains("Add opening bar to insert a measure at the start of the chart."))
                XCTAssertTrue(insertion.text.contains("Add double bar to insert a measure that ends with a double barline."))
                XCTAssertFalse(insertion.text.contains("Double barline adds a double boundary"))
                XCTAssertTrue(guide.referenceText.contains("Add Inside Repeat to play the new measure on each pass."))
                XCTAssertTrue(guide.referenceText.contains("Add After Repeat to play it after the last pass."))
            }
        }
    }

    func testWrittenMeasureResizeGuideExplainsSharedEdgesGapsAndMovingBetweenRows() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for mode in [EditorCanvasMode.browse, .measureEdit] {
                let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: false,
                                              usesPaperMeasureLayout: true)
                let resize = try XCTUnwrap(guide.details.first { $0.title == "Resize a written measure" })
                XCTAssertTrue(resize.text.contains("In Select or Measures, tap a measure and drag either edge handle with Apple Pencil."))
                XCTAssertTrue(resize.text.contains("Drag a shared barline to give one measure more room and the other less."))
                XCTAssertTrue(resize.text.contains("Use Write & Render to add a measure in a gap."))
                XCTAssertTrue(resize.text.contains("Use Join Row Above or Move to Row Below to move measures between rows."))
                XCTAssertNil(guide.details.first { $0.title == "Resize a Rhythm row" })
                XCTAssertNil(guide.details.first { $0.title == "Resize a Simple row" })
            }
        }
        let legacy = EditorCanvasMode.measureEdit.toolGuidance(
            layoutStyle: .rhythmSectionSheet, manualRenderWithPreview: false)
        XCTAssertTrue(legacy.referenceText.contains("To join rows, check for a row break, page break or key change first."))
    }

    func testMeterGuideExplainsTheActualCustomValuesAndAllScopeEffects() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.timeSignatureEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertEqual(guide.steps.count, 1)
            let custom = try XCTUnwrap(guide.details.first { $0.title == "Choose a time signature" })
            XCTAssertTrue(custom.text.contains("numerator from 1 to 24"))
            XCTAssertTrue(custom.text.contains("denominator of 2, 4, 8 or 16"))
            XCTAssertTrue(custom.text.contains("Tap Continue to choose how many measures to change"))
            let scope = try XCTUnwrap(guide.details.first { $0.title == "Choose the scope" })
            XCTAssertTrue(scope.text.contains("Set Following measures to the number of measures to include after this one, then tap Apply Count."))
            XCTAssertTrue(scope.text.contains("Enter 0 for the selected measure alone."))
            XCTAssertTrue(scope.text.contains("iChart adds measures if needed."))
            XCTAssertTrue(scope.text.contains("The previous meter resumes afterward unless another change starts there."))
            XCTAssertTrue(scope.text.contains("To Next Meter to stop at the next time signature."))
            XCTAssertTrue(scope.text.contains("To End to replace all later time signatures."))
        }
    }

    func testSelectGuideMapsSelectedArtifactSymbolsToTheirRealActions() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(guide.referenceText.contains("select it and tap Correct"))
            XCTAssertTrue(guide.referenceText.contains("Tap Reset Width to let iChart size the chord."))
            let cues = try XCTUnwrap(guide.details.first { $0.title == "Moving text cues" })
            XCTAssertTrue(cues.text.contains("Tap a cue, then tap Aa to edit its text or style."))
            XCTAssertFalse(cues.text.contains("Smaller"))
            XCTAssertFalse(cues.text.contains("Larger"))
            XCTAssertTrue(cues.text.contains("Use the size controls on the cue to resize it."))
            XCTAssertTrue(cues.text.contains("Tap the red X to delete the cue."))
            let endings = try XCTUnwrap(guide.details.first { $0.title == "Edit an ending" })
            XCTAssertTrue(endings.text.contains("Tap an ending bracket once to show its handles"))
            XCTAssertTrue(endings.text.contains("Tap the selected bracket again to edit"))
            XCTAssertTrue(endings.text.contains("Delete Ending and confirm"))
            XCTAssertTrue(guide.referenceText.contains("Reset Position restores automatic height"))
            let markers = try XCTUnwrap(guide.details.first { $0.title == "Form markers" })
            XCTAssertTrue(markers.text.contains("drag its body left or right"))
            XCTAssertTrue(markers.text.contains("Larger, Smaller, or Delete"))
            XCTAssertFalse(markers.text.contains("Edit"), "Form markers have no wording editor")
            XCTAssertFalse(guide.referenceText.contains("dedicated Rhythm tool"))
        }
    }

    func testFormGuideReusesEachAvailableMarkersMeaningAndRhythmMarkAnchorsStayPrecise() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let form = EditorCanvasMode.formMarkerEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            for marker in RoadmapType.navigationPointMarkerTypes {
                let meaning = try XCTUnwrap(form.details.first { $0.title == marker.editorMenuDisplayText })
                XCTAssertEqual(meaning.text, marker.placementMeaning)
            }
            let ink = EditorCanvasMode.freeHand.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertEqual(ink.referenceText.contains("near a chord, rhythm note, staff ink or staff to attach the mark"), style == .rhythmSectionSheet)
            XCTAssertEqual(ink.referenceText.contains("For a marcato (^), draw near a chord, rhythm note or staff ink."), style == .rhythmSectionSheet)
        }
    }

    func testReviewGuideNamesOnlyTheActionsAvailableInItsRenderingMode() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let automatic = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let automaticReview = try XCTUnwrap(automatic.details.first { $0.title == "Review prompts" })
            XCTAssertTrue(automaticReview.text.contains("Review Chord to check a suggested chord"))
            XCTAssertTrue(automaticReview.text.contains("Fix Writing to review marks iChart couldn’t read or place"))
            XCTAssertTrue(automaticReview.text.contains("Review Ending to check an ending's label and measures"))
            XCTAssertFalse(automaticReview.text.contains("Review & Render"))

            let manual = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: true)
            let manualReview = try XCTUnwrap(manual.details.first { $0.title == "Review prompts" })
            XCTAssertTrue(manualReview.text.contains("Review & Render"))
            XCTAssertFalse(manualReview.text.contains("Review Chord"))
            XCTAssertFalse(manualReview.text.contains("Fix Writing"))
            XCTAssertFalse(manualReview.text.contains("Review Ending"))
        }
    }
}
#endif
