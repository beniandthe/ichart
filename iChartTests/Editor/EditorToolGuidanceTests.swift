#if canImport(UIKit) && canImport(PencilKit)
import XCTest
@testable import iChart

final class EditorToolGuidanceTests: XCTestCase {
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
                    XCTAssertTrue(recognition.text.contains("Your original ink stays saved"))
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
                XCTAssertTrue(guidance.steps[0].contains("missing left edge"))
                XCTAssertTrue(guidance.referenceText.contains("write a chord first"))
                XCTAssertTrue(guidance.referenceText.contains("Touching measures share that edge"))
                let measures = EditorCanvasMode.measureEdit.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual,
                    usesPaperMeasureLayout: true)
                XCTAssertTrue(measures.referenceText.contains("remaining measures close its space"))
                XCTAssertTrue(measures.referenceText.contains("last written measure leaves a blank writing row"))
                XCTAssertFalse(measures.referenceText.contains("Reset Barline"))
                XCTAssertTrue(guidance.referenceText.contains("shorter than the lane"))
                XCTAssertTrue(guidance.referenceText.contains("upward or downward"))
                XCTAssertTrue(guidance.referenceText.contains(
                    "Tap the space between barlines in Select to choose that measure."))
                XCTAssertTrue(guidance.referenceText.contains(
                    "Measures drawn farther along, or already positioned in Select, keep their placement."))
                XCTAssertTrue(guidance.referenceText.contains(
                    "Gaps stay empty after Done or reopening. Write in a gap to add a measure."))
                XCTAssertTrue(EditorCanvasMode.browse.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: manual).referenceText.contains(
                    "When measures reorder, the dashed outline shows where yours will land."))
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
                    XCTAssertTrue(guidance.steps[1].contains("between strokes as you move on"))
                    XCTAssertTrue(guidance.steps[1].contains("Pause to finish the last chord"))
                    XCTAssertTrue(guidance.steps[1].contains("Follow review prompts when offered."))
                    XCTAssertFalse(guidance.steps[1].contains("Render"))
                }
                // Advanced rules should not displace the next action above
                // the canvas, but must remain available from the same tool.
                XCTAssertFalse(guidance.accessibilitySummary.contains("bar-and-dot"))
                XCTAssertTrue(guidance.referenceText.contains("chord-repeat symbols (%)"))
                XCTAssertTrue(guidance.referenceText.contains("Use Repeats for measure repeats or ranges."))
                XCTAssertTrue(guidance.referenceText.contains("Drawn bar-and-dot repeat signs are not recognized."))
                XCTAssertTrue(guidance.referenceText.contains("Unplaced ink stays on the page."))
            }
        }
    }

    func testAutomaticCadenceGuideKeepsStructuralWaitLocalAndManualInstructionsUnchanged() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let automatic = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let cadence = try XCTUnwrap(automatic.details.first { $0.title == "Automatic rendering" })
            XCTAssertTrue(cadence.text.contains("between strokes as you move on with clear gaps"))
            XCTAssertTrue(cadence.text.contains("A brief pause finishes the last chord"))
            XCTAssertTrue(cadence.text.contains("Barlines and ending brackets wait briefly for their own writing"))
            XCTAssertTrue(cadence.text.contains("keep writing elsewhere while ready chords render"))
            XCTAssertTrue(automatic.steps[1].contains("Follow review prompts when offered."),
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
            XCTAssertFalse(simple.referenceText.contains("rhythmic boundary"))
            XCTAssertTrue(rhythm.referenceText.contains("split at a rhythmic boundary"))
            XCTAssertTrue(rhythm.referenceText.contains("Leave a gap on both sides"))
            XCTAssertTrue(rhythm.referenceText.contains("If a note crosses the cut, the line stays as ink."))
            XCTAssertTrue(rhythm.referenceText.contains("empty row end"))
            XCTAssertTrue(rhythm.referenceText.contains("Use Measures for other form edits."))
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
                XCTAssertTrue(guidance.referenceText.contains("as you write"))
                XCTAssertTrue(guidance.referenceText.contains("More Pen Controls"))
                XCTAssertTrue(guidance.referenceText.contains("StreamLine"))
                XCTAssertTrue(guidance.referenceText.contains("With Motion Filtering on, raise Expression"))
                XCTAssertTrue(guidance.referenceText.contains("Try one control at a time"))
                XCTAssertTrue(guidance.referenceText.contains("even with Stabilization off"))
                XCTAssertTrue(guidance.referenceText.contains("Show Original"))
                XCTAssertTrue(guidance.referenceText.contains("Show Preview"))
                XCTAssertTrue(guidance.referenceText.contains("Existing ink keeps its appearance"))
                XCTAssertTrue(guidance.referenceText.contains("Done to save or Cancel to discard changes"))
                XCTAssertTrue(guidance.referenceText.contains("Smoothing softens broader bends as you write"))
                XCTAssertTrue(guidance.referenceText.contains("Pressure Sensitivity"))
                XCTAssertTrue(guidance.referenceText.contains("Start Taper and End Taper"))
                XCTAssertTrue(guidance.referenceText.contains("Pressure Smoothing"))
                XCTAssertTrue(guidance.referenceText.contains("Taper"))
                XCTAssertTrue(guidance.referenceText.contains("only to new Free Ink strokes in both chart styles"))
                XCTAssertTrue(guidance.referenceText.contains("Settings → Pen Settings"))
                XCTAssertTrue(guidance.referenceText.contains("Small writing"))
                XCTAssertTrue(guidance.referenceText.contains("Long lines"))
                XCTAssertTrue(guidance.referenceText.contains("Natural turns off line correction"))
                XCTAssertTrue(guidance.referenceText.contains("Cancel"))
                XCTAssertTrue(guidance.referenceText.contains("practice staff"))
                XCTAssertTrue(guidance.referenceText.contains("Chart Pen, Monoline, or Fountain Pen"))
                XCTAssertTrue(guidance.referenceText.contains("straighten curves"))
                XCTAssertTrue(guidance.referenceText.contains("broad vertical strokes and thin cross strokes"))
                XCTAssertTrue(guidance.referenceText.contains("Monoline stays even"))
                XCTAssertTrue(guidance.referenceText.contains("finer as you write faster"))
                XCTAssertTrue(guidance.steps[1].contains("fermata (arch over a dot)"))
                XCTAssertTrue(guidance.steps[1].contains("accent (>)"))
                XCTAssertTrue(guidance.steps[1].contains("Lift the Pencil and pause to render"))
                XCTAssertTrue(guidance.accessibilitySummary.contains("fermata"))
                XCTAssertFalse(guidance.accessibilitySummary.contains("marcato"))
                XCTAssertTrue(guidance.referenceText.contains("One finger scrolls"))
                XCTAssertTrue(guidance.referenceText.contains("Two fingers pan and zoom"))
                XCTAssertTrue(guidance.referenceText.contains("Other handwriting stays on the page"))
                XCTAssertTrue(guidance.referenceText.contains("Draw an accent (>) in one or two strokes"))
                XCTAssertTrue(guidance.referenceText.contains("original strokes"))
                XCTAssertTrue(guidance.referenceText.contains("Ink in or just below a measure follows it"))
                XCTAssertTrue(guidance.referenceText.contains("Ink directly below a chord can follow that chord"))
                XCTAssertTrue(guidance.referenceText.contains("Restore Ink to replace a converted mark"))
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
            XCTAssertTrue(guidance.referenceText.contains("tap Delete Measure…, and confirm the measure shown."))
            XCTAssertTrue(guidance.referenceText.contains("tap Delete Range… to start. Tap the last measure"))
            XCTAssertTrue(guidance.referenceText.contains("Quick Actions to the left of the chart or below the tools in narrow windows or with larger text."))
            XCTAssertTrue(guidance.referenceText.contains("Tap the arrow to hide or show them."))
            XCTAssertTrue(guidance.referenceText.contains("With accessibility text sizes the tools scroll separately."))
            XCTAssertTrue(guidance.referenceText.contains("Gray actions stay visible when unavailable"))
            XCTAssertTrue(guidance.referenceText.contains("In Select or Measures, tap a measure to enable its Layout actions."))
            XCTAssertTrue(guidance.referenceText.contains("Choosing a chord won’t enable them."))
            XCTAssertTrue(guidance.referenceText.contains("such as at a page break or key change."))
            XCTAssertFalse(guidance.referenceText.contains("They hide when"))
            XCTAssertTrue(guidance.referenceText.contains("Even System Measures"))
            XCTAssertTrue(guidance.referenceText.contains("Merge with Next Measure removes an eligible divider."))
            XCTAssertTrue(guidance.referenceText.contains("Join Row Above moves from the start of the row through your selection"))
            XCTAssertTrue(guidance.referenceText.contains("Move to Row Below moves from your selection through the end of the row"))
            let selectGuide = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(selectGuide.referenceText.contains("Gray actions stay visible when unavailable"))
            XCTAssertTrue(selectGuide.referenceText.contains("In Select or Measures, tap a measure to enable its Layout actions."))
            XCTAssertTrue(selectGuide.referenceText.contains("Open Add Text, Form Markers or Time Signature"))
            XCTAssertTrue(selectGuide.referenceText.contains("then choose where to place the item."))
            XCTAssertFalse(selectGuide.referenceText.contains("Rhythm works the same way when available."))
            XCTAssertTrue(selectGuide.referenceText.contains("For Start Repeat, select the first measure"))
            XCTAssertFalse(selectGuide.referenceText.contains("They hide when"))
            XCTAssertTrue(selectGuide.referenceText.contains("Even System Measures"))
            if style == .rhythmSectionSheet {
                XCTAssertTrue(guidance.referenceText.contains("Add bar after inserts one measure and gives the row even widths"))
                XCTAssertTrue(guidance.referenceText.contains("an inside-edge resize can bring up a lone measure on the next row if its full width fits."))
                XCTAssertTrue(selectGuide.referenceText.contains("Manual row or page breaks and key changes keep their boundaries."))
                XCTAssertFalse(selectGuide.referenceText.contains("Fill Row"))
            } else {
                XCTAssertFalse(guidance.referenceText.contains("lone measure on the next row"))
                XCTAssertFalse(selectGuide.referenceText.contains("lone measure on the next row"))
                XCTAssertTrue(selectGuide.referenceText.contains("Fill Row"))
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
                XCTAssertTrue(guidance.referenceText.contains("Moving or resizing does not add measures."))
                XCTAssertFalse(guidance.steps.contains("Drag a chord to move it. Tap it to resize or delete it."))
            }
        }
    }

    func testLegacyMeasureResizeGuideOffersBothEdgesWithPhysicalBounds() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for mode in [EditorCanvasMode.browse, .measureEdit] {
                let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: false,
                    usesPaperMeasureLayout: false)
                let title = style == .simpleChordSheet ? "Resize a Simple row" : "Resize a Rhythm row"
                let resize = try XCTUnwrap(guide.details.first { $0.title == title })
                XCTAssertTrue(resize.text.contains("drag either edge handle"))
                XCTAssertFalse(resize.text.contains("row’s left margin stays fixed"))
                XCTAssertTrue(resize.text.contains("minimum width, the system edge or a neighboring measure"))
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
            XCTAssertTrue(closingRepeat.referenceText.contains("Add Inside Repeat includes the new measure in the loop"))
            XCTAssertTrue(closingRepeat.referenceText.contains("Add After Repeat puts the new measure after the closing sign."))
            XCTAssertTrue(closingRepeat.referenceText.contains("adding inside extends the outermost repeat."))
            XCTAssertTrue(closingRepeat.referenceText.contains("After Repeat is selected when the sheet opens."))
        }
    }

    func testRepeatGuideExplainsWhereToFinishOrCancelAfterHidingQuickActions() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.repeatEdit.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(guide.referenceText.contains("In Repeats, select the first measure and tap Start."))
            XCTAssertTrue(guide.referenceText.contains("Quick Actions uses Start Repeat and End Repeat."))
            XCTAssertTrue(guide.referenceText.contains("Tap the last measure, check the highlight and tap End Repeat."))
            XCTAssertFalse(guide.referenceText.contains("where you started"))
            XCTAssertTrue(guide.referenceText.contains("If Quick Actions is hidden, finish with End Repeat in Repeats."))
            XCTAssertTrue(guide.referenceText.contains("Cancel discards the range without changing the chart."))
            XCTAssertTrue(guide.referenceText.contains("choose 1 bar to place repeat boundaries"))
            XCTAssertTrue(guide.referenceText.contains("differs from a % chord-repeat symbol"))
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
            XCTAssertTrue(guide.referenceText.contains("separate arrows move the range and the connected arrow changes its length"))
            XCTAssertTrue(guide.referenceText.contains("Staff spacing stays fixed"))
            XCTAssertTrue(guide.referenceText.contains("System Spacing"))
        }
    }

    func testSelectionGuideOnlyOffersConvertedMarkActionsWhenPresent() {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let empty = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let withMarks = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false,
                hasFreeInkArticulations: true)
            XCTAssertTrue(empty.referenceText.contains("tap a single barline and use its red X when available"))
            XCTAssertFalse(empty.referenceText.contains("Tap a converted mark"))
            XCTAssertTrue(withMarks.referenceText.contains("Tap a converted mark"))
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
                XCTAssertTrue(guidance.referenceText.contains("Tap the red X to delete only the selected chord"))
                XCTAssertTrue(guidance.referenceText.contains("even when the X overlaps another chord"))
                XCTAssertTrue(guidance.steps.contains("Drag a chord to move it. Tap it to resize or delete it."))
                XCTAssertTrue(guidance.referenceText.contains("Tap a chord and drag a side handle to change its width."))
                XCTAssertTrue(guidance.referenceText.contains("Tap a double barline, then tap its red X or Make Single. Both measures stay separate."))
                XCTAssertTrue(guidance.referenceText.contains("Snap to beat 1 at the first guide"))
                XCTAssertTrue(guidance.referenceText.contains("Cross the barline to move into the previous measure"))
                XCTAssertTrue(guidance.referenceText.contains("Double-tap a chord to correct it"))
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
            XCTAssertTrue(form.referenceText.contains("Moving or resizing a marker leaves staff spacing fixed."))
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
            XCTAssertTrue(guidance.referenceText.contains("blue line stays at the center of its measure until you cross a barline"))
            XCTAssertTrue(guidance.referenceText.contains("disappears in the row margin"))
            XCTAssertTrue(guidance.referenceText.contains("Staff spacing stays fixed"))
            for label in ["Bold", "Italic", "alignment", "Apply", "whole cue"] {
                XCTAssertTrue(guidance.referenceText.contains(label), label)
            }
            for label in ["Left", "Center", "Right", "attached size controls", "Cancel keeps the cue unchanged"] {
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
            for label in ["Keyboard", "Scribble", "tap the field before writing", "Apply saves those fields",
                          "Cancel leaves them unchanged", "Switching keeps both versions",
                          "The selected mode is blue", "In Handwritten, write directly in the page header"] {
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
                XCTAssertTrue(guide.referenceText.contains("without printed end barlines"))
                XCTAssertTrue(guide.referenceText.contains("Two double barlines enclose one measure"))
                XCTAssertEqual(guide.referenceText.contains("The Rhythm staff stays visible"),
                               style == .rhythmSectionSheet)
                let endings = try XCTUnwrap(guide.details.first { $0.title == "Ending brackets" })
                XCTAssertTrue(endings.text.contains("long roof near the top of the blue lane"))
                XCTAssertTrue(endings.text.contains("short downward hook at the left"))
                XCTAssertTrue(endings.text.contains("right hook for a closed ending"))
                XCTAssertTrue(endings.text.contains(manual ? "Review & Render" : "Review Ending"))
                let recovery = try XCTUnwrap(guide.details.first { $0.title == "Review writing" })
                XCTAssertTrue(recovery.text.contains("Rewrite This Chord, when offered"))
                XCTAssertTrue(recovery.text.contains("just that chord's draft strokes"))
                if manual {
                    XCTAssertTrue(recovery.text.contains("Review & Render"))
                    XCTAssertFalse(recovery.text.contains("Fix Writing"))
                } else {
                    XCTAssertTrue(recovery.text.contains("Fix Writing for unclear or unplaced writing"))
                    XCTAssertTrue(recovery.text.contains("keep writing elsewhere"))
                }
                let source = try XCTUnwrap(guide.details.first { $0.title == "Your source writing" })
                XCTAssertTrue(source.text.contains("Original chord strokes stay saved with their chords"))
                XCTAssertTrue(source.text.contains("Delete asks for confirmation"))
                XCTAssertTrue(source.text.contains("all unrendered Write & Render ink"))
                XCTAssertTrue(source.text.contains("rendered notation and Free Ink stay unchanged"))
                XCTAssertTrue(source.text.contains("Use Erase to change only one mark"))
                XCTAssertTrue(guide.referenceText.contains("Drawn bar-and-dot repeat signs are not recognized"))
                XCTAssertFalse(guide.accessibilitySummary.contains("Delete asks for confirmation"),
                               "Recovery detail belongs in Guide, not another required writing step")
            }
        }
    }

    func testMeasureInsertionGuideDistinguishesANewMeasureFromEditingItsBoundary() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for paper in [false, true] {
                let guide = EditorCanvasMode.measureEdit.toolGuidance(
                    layoutStyle: style, manualRenderWithPreview: false, usesPaperMeasureLayout: paper)
                let insertion = try XCTUnwrap(guide.details.first { $0.title == "Add measures" })
                XCTAssertTrue(insertion.text.contains("Add opening bar inserts a new measure before the chart's first measure"))
                XCTAssertTrue(insertion.text.contains("Add double bar inserts a new measure after the selection with a double right edge"))
                XCTAssertFalse(insertion.text.contains("Double barline adds a double boundary"))
                XCTAssertTrue(guide.referenceText.contains("Add Inside Repeat includes the new measure in the loop"))
                XCTAssertTrue(guide.referenceText.contains("Add After Repeat puts the new measure after the closing sign"))
            }
        }
    }

    func testWrittenMeasureResizeGuideDoesNotPromiseLegacyAutomaticRowMigration() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for mode in [EditorCanvasMode.browse, .measureEdit] {
                let guide = mode.toolGuidance(layoutStyle: style, manualRenderWithPreview: false,
                                              usesPaperMeasureLayout: true)
                let resize = try XCTUnwrap(guide.details.first { $0.title == "Resize a written measure" })
                XCTAssertTrue(resize.text.contains("Touching measures share that edge"))
                XCTAssertTrue(resize.text.contains("Resizing stops at the minimum width, the system edge or a neighboring measure."))
                XCTAssertTrue(resize.text.contains("Moving or resizing does not add measures."))
                XCTAssertTrue(resize.text.contains("Space left by the edit stays empty after Done or reopening."))
                XCTAssertTrue(resize.text.contains("To add a measure there, write in that space with Write & Render."))
                XCTAssertTrue(resize.text.contains("Join Row Above or Move to Row Below"))
                XCTAssertFalse(guide.referenceText.contains("a lone measure on the next row moves up"))
                XCTAssertNil(guide.details.first { $0.title == "Resize a Rhythm row" })
                XCTAssertNil(guide.details.first { $0.title == "Resize a Simple row" })
            }
        }
        let legacy = EditorCanvasMode.measureEdit.toolGuidance(
            layoutStyle: .rhythmSectionSheet, manualRenderWithPreview: false)
        XCTAssertTrue(legacy.referenceText.contains("an inside-edge resize can bring up a lone measure on the next row if its full width fits"))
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
            XCTAssertTrue(scope.text.contains("Apply Count changes the selected measure and the number of Following measures"))
            XCTAssertTrue(scope.text.contains("Enter 0 to change only the selected measure"))
            XCTAssertTrue(scope.text.contains("iChart adds missing measures"))
            XCTAssertTrue(scope.text.contains("resumes the previous meter afterward unless another change is already there"))
            XCTAssertTrue(scope.text.contains("To Next Meter preserves the next existing change"))
            XCTAssertTrue(scope.text.contains("To End replaces later time-signature changes"))
            XCTAssertTrue(scope.text.contains("Cancel leaves the chart unchanged"))
        }
    }

    func testSelectGuideMapsSelectedArtifactSymbolsToTheirRealActions() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let guide = EditorCanvasMode.browse.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            XCTAssertTrue(guide.referenceText.contains("select it and choose Correct"))
            XCTAssertTrue(guide.referenceText.contains("Reset Width restores automatic fitting for newly converted PDF chords"))
            XCTAssertTrue(guide.referenceText.contains("natural width for other chords. The chord stays in place."))
            let cues = try XCTUnwrap(guide.details.first { $0.title == "Moving text cues" })
            XCTAssertTrue(cues.text.contains("Aa (Edit), its attached size controls, and the red X (Delete)"))
            XCTAssertFalse(cues.text.contains("Smaller"))
            XCTAssertFalse(cues.text.contains("Larger"))
            XCTAssertTrue(cues.text.contains("Apply saves the changes and Cancel keeps the cue unchanged"))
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
            XCTAssertEqual(ink.referenceText.contains("or bare staff"), style == .rhythmSectionSheet)
            XCTAssertEqual(ink.referenceText.contains("otherwise stays handwritten"), style == .rhythmSectionSheet)
        }
    }

    func testReviewGuideNamesOnlyTheActionsAvailableInItsRenderingMode() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let automatic = EditorCanvasMode.chordEntry.toolGuidance(
                layoutStyle: style, manualRenderWithPreview: false)
            let automaticReview = try XCTUnwrap(automatic.details.first { $0.title == "Review prompts" })
            XCTAssertTrue(automaticReview.text.contains("Review Chord to check a chord guess"))
            XCTAssertTrue(automaticReview.text.contains("Fix Writing for unclear or unplaced writing"))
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
