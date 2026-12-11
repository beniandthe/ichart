#if canImport(UIKit)
import XCTest
@testable import iChart

final class EditorCommandLayoutPolicyTests: XCTestCase {
    func testImmediateQuickActionsRequireExplicitLiveMeasuresInSupportedModes() throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let chart = Chart.blank(title: "Quick Actions", measureCount: 2, layoutStyle: style)
            let id = try XCTUnwrap(chart.measures.first?.id)
            for mode in [EditorCanvasMode.browse, .measureEdit, .repeatEdit] {
                XCTAssertEqual(EditorCommandLayoutPolicy.quickActionMeasureTargetID(in: chart,
                    mode: mode, selectedMeasureID: id, hasSelectedRenderedObject: false), id)
                for target in [nil, UUID()] as [UUID?] {
                    XCTAssertNil(EditorCommandLayoutPolicy.quickActionMeasureTargetID(in: chart,
                        mode: mode, selectedMeasureID: target, hasSelectedRenderedObject: false))
                }
                XCTAssertNil(EditorCommandLayoutPolicy.quickActionMeasureTargetID(in: chart,
                    mode: mode, selectedMeasureID: id, hasSelectedRenderedObject: true))
            }
            for mode in [EditorCanvasMode.chordEntry, .freeHand, .headerEntry, .textEdit,
                         .formMarkerEdit, .timeSignatureEdit, .rhythmicNotationEdit, .noteEdit] {
                XCTAssertNil(EditorCommandLayoutPolicy.quickActionMeasureTargetID(in: chart,
                    mode: mode, selectedMeasureID: id, hasSelectedRenderedObject: false))
            }
            var stale = chart
            stale.systems.removeAll()
            XCTAssertNil(EditorCommandLayoutPolicy.quickActionMeasureTargetID(in: stale,
                mode: .browse, selectedMeasureID: id, hasSelectedRenderedObject: false))
        }
    }

    func testSelectedChordWidthControlIsContextualAndUsesTheSafeResetPolicy() throws {
        XCTAssertEqual(EditorChordWidthAdjustmentPolicy.selectionInstruction,
                       "Drag the chord to move it. Drag a handle on the side of the chord box left or right to change its width.")
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let editor = try String(contentsOf: projectRoot.appendingPathComponent("iChart/Features/Editor/EditorView.swift"))
        XCTAssertTrue(editor.contains("if canResetSelectedChordWidth {"))
        XCTAssertTrue(editor.contains("title: \"Reset Width\""))
        XCTAssertTrue(editor.contains("action: resetSelectedChordWidth"))
        XCTAssertTrue(editor.contains(".accessibilityHint(EditorChordWidthAdjustmentPolicy.selectionInstruction)"))
        let selectedLabelStart = try XCTUnwrap(editor.range(of: "private var selectedRenderedEditLabel: some View {"))
        let selectedLabelEnd = try XCTUnwrap(editor.range(of: "private var measureToolControls: some View {",
            range: selectedLabelStart.upperBound..<editor.endIndex))
        let selectedLabel = String(editor[selectedLabelStart.upperBound..<selectedLabelEnd.lowerBound])
        XCTAssertTrue(selectedLabel.contains("if let chord = selectedChord {"))
        XCTAssertTrue(selectedLabel.contains("chart.displayedChordSymbol(for: chord,"))
        XCTAssertTrue(selectedLabel.contains("in: chart.measureContainingChordEvent(id: chord.id)?.id).displayText"))
        XCTAssertTrue(selectedLabel.contains("Text(displayedChordText)"))
        XCTAssertTrue(selectedLabel.contains(".font(.headline)"))
        XCTAssertTrue(selectedLabel.contains(".fixedSize(horizontal: false, vertical: true)"))
        XCTAssertTrue(selectedLabel.contains(".accessibilityLabel(\"Selected chord\")"))
        XCTAssertTrue(selectedLabel.contains(".accessibilityValue(displayedChordText)"))
        XCTAssertTrue(selectedLabel.contains(".accessibilityIdentifier(\"editor-selected-chord\")"))
        XCTAssertFalse(selectedLabel.contains("EditorPictographLabel(title: \"Chord\", pictograph: .chord)"))
        XCTAssertTrue(editor.contains("EditorChordWidthAdjustmentPolicy.resetWidth("))
        XCTAssertTrue(editor.contains("for: selectedChordID, in: &chart, pageSize: latestEditorContentSize"))
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestinations, [.select, .chords, .ink, .measures, .repeats])
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryControlCount, 5,
                       "Selected-object polish must not add a permanent toolbar destination")
    }

    func testClearDraftInkRequestsConfirmationWithoutClearingAndChecksTheConfirmedChart() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let editor = try String(contentsOf: projectRoot.appendingPathComponent("iChart/Features/Editor/EditorView.swift"))
        XCTAssertTrue(editor.contains("title: \"Clear Draft Ink\""))
        XCTAssertTrue(editor.contains("action: requestClearChordDraftInk"))
        XCTAssertFalse(editor.contains("action: handleDiscardChordDrafts"),
                       "The visible clear action cannot bypass confirmation")
        let requestStart = try XCTUnwrap(editor.range(of: "private func requestClearChordDraftInk()"))
        let clearStart = try XCTUnwrap(editor.range(of: "private func handleDiscardChordDrafts()"))
        let requestSource = String(editor[requestStart.lowerBound..<clearStart.lowerBound])
        XCTAssertTrue(requestSource.contains("pendingChordDraftClearChartID = chart.id"))
        XCTAssertFalse(requestSource.contains("setPageHandwrittenChordDrawing"))
        XCTAssertFalse(requestSource.contains("chordPreviewState.discard()"))
        XCTAssertFalse(requestSource.contains("handleDiscardChordDrafts()"))
        XCTAssertTrue(editor.contains("\"Clear draft ink?\""))
        XCTAssertTrue(editor.contains("presenting: pendingChordDraftClearChartID"))
        XCTAssertTrue(editor.contains("Button(\"Clear Draft Ink\", role: .destructive)"))
        XCTAssertTrue(editor.contains("guard requestedChartID == chart.id else { return }"),
                       "A stale confirmation must not clear another chart")
        XCTAssertTrue(editor.contains("Button(\"Cancel\", role: .cancel) {}"))
        XCTAssertTrue(editor.contains("This removes all unrendered writing in Write & Render. Rendered notation and Free Ink stay unchanged."))
    }

    func testQuickStartPreparesEnoughMeasuresForItsChordExercise() {
        XCTAssertEqual(IChartQuickStartSetupPolicy.minimumStartingMeasureCount, 4)
        XCTAssertEqual(
            IChartQuickStartSetupPolicy.initialMeasureCount(
                profileDefault: 1,
                isGuidedSimpleChart: true
            ),
            4
        )
        XCTAssertEqual(
            IChartQuickStartSetupPolicy.initialMeasureCount(
                profileDefault: 8,
                isGuidedSimpleChart: true
            ),
            8
        )
        XCTAssertEqual(
            IChartQuickStartSetupPolicy.initialMeasureCount(
                profileDefault: 1,
                isGuidedSimpleChart: false
            ),
            1
        )
    }

    func testQuickStartUsesEightOutcomeStepsInOneLinearPath() {
        let steps = IChartEditorGuidedTourStep.quickStartSteps

        XCTAssertEqual(
            steps,
            [
                .setup,
                .writeChords,
                .renderChords,
                .shapeForm,
                .addCue,
                .review,
                .export,
                .finish
            ]
        )
        XCTAssertEqual(steps.first?.progressText, "1 of 8")
        XCTAssertEqual(steps.last?.progressText, "8 of 8")

        for (step, nextStep) in zip(steps.dropLast(), steps.dropFirst()) {
            XCTAssertEqual(step.nextStep, nextStep)
        }
        XCTAssertNil(steps.last?.nextStep)
    }

    func testQuickStartKeepsOptionalExitAndCoreTargetsClear() {
        XCTAssertNil(IChartEditorGuidedTourStep.setup.forwardActionTitle)
        XCTAssertEqual(IChartEditorGuidedTourStep.writeChords.targetText, "Write & Render • C | F | G | C |")
        XCTAssertEqual(IChartEditorGuidedTourStep.renderChords.targetText, "Check notation • review remaining ink")
        XCTAssertEqual(IChartEditorGuidedTourStep.shapeForm.targetText, "Measures • Add bar after")
        XCTAssertEqual(IChartEditorGuidedTourStep.addCue.targetText, "Add Text")
        XCTAssertEqual(IChartEditorGuidedTourStep.export.forwardActionTitle, "Skip Export")
        XCTAssertEqual(IChartEditorGuidedTourStep.finish.forwardActionTitle, "Done")
    }

    func testNavigationUsesSymmetricColumnsSoTitleSharesTheToolStripAxis() {
        let availableWidth: CGFloat = 984
        let columnWidth = EditorCommandLayoutPolicy.navigationColumnWidth(
            for: availableWidth
        )

        XCTAssertEqual(EditorCommandLayoutPolicy.navigationColumnCount, 3)
        XCTAssertEqual(columnWidth, 328, accuracy: 0.001)
        XCTAssertEqual(columnWidth * 3, availableWidth, accuracy: 0.001)
        XCTAssertEqual(
            columnWidth + columnWidth / 2,
            availableWidth / 2,
            accuracy: 0.001
        )
        XCTAssertEqual(EditorCommandLayoutPolicy.navigationColumnWidth(for: -1), 0)
    }

    func testHeaderFieldReturnSequenceAdvancesThroughTheForm() {
        XCTAssertEqual(ChartHeaderTextInputField.allCases, [.title, .composerCredit, .styleNote])
        XCTAssertEqual(ChartHeaderTextInputField.title.next, .composerCredit)
        XCTAssertEqual(ChartHeaderTextInputField.composerCredit.next, .styleNote)
        XCTAssertNil(ChartHeaderTextInputField.styleNote.next)
    }

    func testPrimaryBarKeepsFrequentCommandsVisibleWithoutCrowding() {
        XCTAssertEqual(
            EditorCommandLayoutPolicy.primaryDestinations,
            [.select, .chords, .ink, .measures, .repeats]
        )
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryControlCount, 5)
        XCTAssertLessThanOrEqual(
            EditorCommandLayoutPolicy.primaryControlCount,
            EditorCommandLayoutPolicy.maximumPrimaryControlCount
        )
        XCTAssertGreaterThanOrEqual(EditorCommandLayoutPolicy.minimumTapTarget, 44)
    }

    func testEveryEditorSystemHasOneTopLevelPlacement() {
        let placements = Dictionary(
            uniqueKeysWithValues: EditorCommandDestination.allCases.map {
                ($0, EditorCommandLayoutPolicy.placement(of: $0))
            }
        )

        XCTAssertEqual(Set(placements.keys), Set(EditorCommandDestination.allCases))
        XCTAssertEqual(placements[.documentSettings], .documentMenu)
        XCTAssertEqual(placements[.select], .primaryBar)
        XCTAssertEqual(placements[.chords], .primaryBar)
        XCTAssertEqual(placements[.ink], .primaryBar)
        XCTAssertEqual(placements[.measures], .primaryBar)
        XCTAssertEqual(placements[.repeats], .primaryBar)
        XCTAssertEqual(placements[.timeSignature], .sidebar)
        XCTAssertEqual(placements[.rhythm], .sidebar)
        XCTAssertEqual(placements[.text], .sidebar)
        XCTAssertEqual(placements[.formMarkers], .sidebar)
    }

    func testSidebarOnlyAddsRhythmWhenThatSystemShipsIt() {
        XCTAssertEqual(
            EditorCommandLayoutPolicy.sidebarDestinations(includesDedicatedRhythmTool: false),
            [.text, .formMarkers, .timeSignature]
        )
        XCTAssertEqual(
            EditorCommandLayoutPolicy.sidebarDestinations(includesDedicatedRhythmTool: true),
            [.text, .formMarkers, .timeSignature, .rhythm]
        )
    }

    func testFormMarkerToolPreservesEveryShippedMarker() {
        XCTAssertEqual(
            RoadmapType.navigationPointMarkerTypes,
            [
                .codaMarker,
                .toCoda,
                .segno,
                .ds,
                .dsAlCoda,
                .dc,
                .dcAlFine,
                .fine,
                .noChord
            ]
        )
    }

    func testToolbarAndSidebarToolSelectionAreUnambiguous() {
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .browse), .select)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .noteEdit), .select)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .measureEdit), .measures)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .chordEntry), .chords)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .freeHand), .ink)
        XCTAssertEqual(EditorCommandLayoutPolicy.primaryDestination(for: .repeatEdit), .repeats)
        XCTAssertNil(EditorCommandLayoutPolicy.primaryDestination(for: .formMarkerEdit))

        XCTAssertEqual(EditorCommandLayoutPolicy.sidebarDestination(for: .timeSignatureEdit), .timeSignature)
        XCTAssertEqual(EditorCommandLayoutPolicy.sidebarDestination(for: .rhythmicNotationEdit), .rhythm)
        XCTAssertEqual(EditorCommandLayoutPolicy.sidebarDestination(for: .textEdit), .text)
        XCTAssertEqual(EditorCommandLayoutPolicy.sidebarDestination(for: .formMarkerEdit), .formMarkers)
        XCTAssertNil(EditorCommandLayoutPolicy.sidebarDestination(for: .repeatEdit))
        XCTAssertNil(EditorCommandLayoutPolicy.sidebarDestination(for: .browse))
        XCTAssertNil(EditorCommandLayoutPolicy.sidebarDestination(for: .chordEntry))
    }

    func testReadyChartAllowsOneTapSwitchingFromEveryMode() {
        let editorDestinations: [EditorCommandDestination] = [
            .select,
            .chords,
            .ink,
            .measures,
            .repeats,
            .timeSignature,
            .rhythm,
            .text,
            .formMarkers
        ]

        for mode in EditorCanvasMode.allUITestCases {
            for destination in editorDestinations {
                XCTAssertTrue(
                    EditorCommandLayoutPolicy.canActivate(
                        destination,
                        chartIsReady: true,
                        from: mode
                    ),
                    "Expected one-tap switch from \(mode) to \(destination)"
                )
            }
        }
    }

    func testDocumentSettingsStayLockedOnlyDuringInkCriticalModes() {
        XCTAssertFalse(
            EditorCommandLayoutPolicy.canActivate(
                .documentSettings,
                chartIsReady: true,
                from: .chordEntry
            )
        )
        XCTAssertFalse(
            EditorCommandLayoutPolicy.canActivate(
                .documentSettings,
                chartIsReady: true,
                from: .freeHand
            )
        )
        XCTAssertTrue(
            EditorCommandLayoutPolicy.canActivate(
                .documentSettings,
                chartIsReady: true,
                from: .browse
            )
        )
    }
}

private extension EditorCanvasMode {
    static let allUITestCases: [EditorCanvasMode] = [
        .browse,
        .measureEdit,
        .repeatEdit,
        .timeSignatureEdit,
        .rhythmicNotationEdit,
        .headerEntry,
        .chordEntry,
        .noteEdit,
        .freeHand,
        .textEdit,
        .formMarkerEdit
    ]
}
#endif
