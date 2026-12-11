#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import SwiftUI
import UIKit
import XCTest
@testable import iChart

/// Hosted activation verifies actual rendered controls and their ordinary
/// actions. It does not claim physical Pencil/finger corner-tap evidence.
@MainActor
final class EditorPictographicSurfaceTests: XCTestCase {
    func testCatalogPaintsAllEditorRolesAndKeepsImportantMeaningsDistinct() throws {
        NotationFontRegistrar.registerBundledFontsIfNeeded()
        let roles = catalogRoles
        var masks: [EditorActionPictograph: [UInt8]] = [:]
        for (name, role) in roles {
            let image = role.templateImage
            XCTAssertEqual(image.renderingMode, .alwaysTemplate, name)
            let mask = try pixels(raster(role))
            XCTAssertGreaterThan(darkCount(mask), 15, "Missing pictograph: \(name)")
            masks[role] = mask
        }
        let pairs: [(EditorActionPictograph, EditorActionPictograph)] = [
            (.select, .writeAndRender), (.writeAndRender, .freeInk), (.measures, .repeats),
            (.startRepeat, .endRepeat), (.addInsideRepeat, .addAfterRepeat),
            (.joinRowAbove, .mergeMeasures), (.startNewRow, .moveToRowBelow),
            (.textAbove, .textBelow), (.larger, .smaller), (.editEnding, .removeEnding),
            (.timeSignature(numerator: 4, denominator: 4), .timeSignature(numerator: 6, denominator: 8)),
            (.formMarker(.segno), .formMarker(.codaMarker)),
            (.manipulation(.moveHorizontal), .manipulation(.lengthen))
        ]
        for (first, second) in pairs {
            XCTAssertTrue(try XCTUnwrap(masks[first]) != XCTUnwrap(masks[second]),
                "These actions must have different artwork: \(first), \(second)")
        }
        let measureRoles: [EditorActionPictograph] = [.measures, .repeats, .repeatMeasure, .startRepeat, .endRepeat,
            .addMeasureAfter, .addInsideRepeat, .addAfterRepeat, .addMultipleMeasures, .addMeasureAtBeginning,
            .addDoubleBarline, .deleteMeasure, .deleteMeasureRange, .confirmDeleteRange, .resetBarline,
            .startNewRow, .joinRowAbove, .moveToRowBelow, .evenSystemMeasures, .fillRow, .mergeMeasures,
            .applyMeasureCount, .applyToNextTimeSignature, .applyToEnd]
        for role in measureRoles {
            XCTAssertFalse(try hasClosedMeasureEnclosure(raster(role)),
                "Measure artwork must use open vertical barlines, not a closed box: \(role)")
        }
        let closedControl = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 40)).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
            UIColor.black.setStroke()
            let box = UIBezierPath(rect: CGRect(x: 8, y: 8, width: 48, height: 25)); box.lineWidth = 2; box.stroke()
        }
        XCTAssertTrue(try hasClosedMeasureEnclosure(closedControl), "The topology check must reject an actual closed-box control")
        let columns = 8
        let cell = CGSize(width: 92, height: 72)
        let size = CGSize(width: CGFloat(columns) * cell.width,
            height: CGFloat((roles.count + columns - 1) / columns) * cell.height)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
            for (index, item) in roles.enumerated() {
                let origin = CGPoint(x: CGFloat(index % columns) * cell.width, y: CGFloat(index / columns) * cell.height)
                item.1.templateImage.withTintColor(.black, renderingMode: .alwaysOriginal)
                    .draw(in: CGRect(x: origin.x + 14, y: origin.y + 3, width: 64, height: 40))
                (item.0 as NSString).draw(in: CGRect(x: origin.x + 3, y: origin.y + 46, width: 86, height: 24),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor.black])
            }
        }
        attach(sheet, name: "Editor pictograph contact sheet")
    }

    func testRepeatCaptionsNameTheActionWithoutChangingItsAccessibleMeaning() {
        let expected: [(EditorActionPictograph, String)] = [
            (.startRepeat, "Start"), (.endRepeat, "End Repeat"), (.repeatMeasure, "1 bar"),
            (.removeRepeat, "Delete"), (.addEnding, "Add Ending"),
            (.editEnding, "Edit Ending"), (.removeEnding, "Delete Ending"),
            (.endFirstEnding, "End 1st"), (.endSecondEnding, "End 2nd")
        ]
        for (role, caption) in expected {
            XCTAssertEqual(role.hybridCaption, caption)
        }
        XCTAssertEqual(EditorActionPictograph.resolve(title: "Start Repeat"), .startRepeat)
        XCTAssertEqual(EditorActionPictograph.resolve(title: "End Repeat"), .endRepeat)
        XCTAssertNotEqual(EditorActionPictograph.resolve(title: "Cancel"), .endRepeat,
            "End Repeat finishes a pending range; Cancel remains a separate command")
    }

    func testValueLabelsPaintReadableDataRatherThanAnActionIcon() async throws {
        let values = [DocumentKey.dFlatMajor.titleDisplayText,
            TranspositionView.bb.displayText, ChartFontFamilyPreset.leland.displayText, "Key (D♭)", "6/8"]
        let mounted = try await mount(ValueReferenceSurface(values: values), width: 420)
        let image = await screenshot(mounted.window)
        for index in values.indices {
            let actual = try await node(identifier: "pictograph-data-\(index)", in: mounted)
            let reference = try await node(identifier: "pictograph-reference-\(index)", in: mounted)
            XCTAssertEqual(actual.element.accessibilityLabel, values[index])
            let actualPixels = try pixels(crop(image, to: actual.frame(in: mounted.window)))
            let referencePixels = try pixels(crop(image, to: reference.frame(in: mounted.window)))
            XCTAssertGreaterThan(darkCount(actualPixels), 20)
            XCTAssertLessThanOrEqual(abs(darkCount(actualPixels) - darkCount(referencePixels)), 12,
                "The preserved value must visibly paint the same text as Text(value), not only announce it")
        }
        attach(image, name: "Key instrument font and meter data remain text")
        await mounted.close()
        let hybrids = try await mount(HybridCaptionReferenceSurface(), width: 420)
        let hybridImage = await screenshot(hybrids.window)
        for index in HybridCaptionReferenceSurface.entries.indices {
            let captioned = try await node(identifier: "hybrid-caption-\(index)", in: hybrids)
            let iconOnly = try await node(identifier: "hybrid-icon-\(index)", in: hybrids)
            let actual = captioned.frame(in: hybrids.window)
            let reference = iconOnly.frame(in: hybrids.window)
            let actualBand = CGRect(x: actual.minX, y: actual.minY + 33, width: actual.width, height: 20)
            let iconBand = CGRect(x: reference.minX, y: reference.minY + 33, width: reference.width, height: 20)
            XCTAssertGreaterThan(try darkCount(pixels(crop(hybridImage, to: actualBand))), 20,
                "A measure caption must visibly paint below its pictograph")
            XCTAssertLessThan(try darkCount(pixels(crop(hybridImage, to: iconBand))), 5,
                "The comparison band must not mistake pictograph strokes for a caption")
        }
        attach(hybridImage, name: "Visible measure captions compared with icon-only controls")
        await hybrids.close()
    }

    func testPrimaryAndSidebarActionsKeepReachableBoxesAcrossBothStylesAndWidths() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [regularWidth, 420, 320] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                var frames: [CGRect] = []
                for label in ["Select", "Write & Render", "Free Ink", "Measures", "Repeats"] {
                    let action = try await button(label: label, in: mounted)
                    assertBox(action, in: mounted)
                    let frame = action.frame(in: mounted.window)
                    XCTAssertTrue(frames.allSatisfy { !frame.insetBy(dx: 1, dy: 1).intersects($0.insetBy(dx: 1, dy: 1)) })
                    frames.append(frame)
                }
                for id in ["editor-sidebar-repeat", "editor-sidebar-text", "editor-sidebar-form-markers",
                           "editor-sidebar-time-signature"] {
                    assertBox(try await node(identifier: id, in: mounted), in: mounted)
                }
                let freeInk = try await button(label: "Free Ink", in: mounted)
                let before = try pixels(crop(await screenshot(mounted.window), to: freeInk.frame(in: mounted.window)))
                try await activate(freeInk)
                try await wait(mounted) { mounted.canvas?.interactionMode == .freeHand }
                let selected = try await button(label: "Free Ink", in: mounted)
                XCTAssertTrue(selected.element.accessibilityTraits.contains(.selected))
                try await Task.sleep(nanoseconds: 180_000_000)
                let after = try pixels(crop(await screenshot(mounted.window), to: selected.frame(in: mounted.window)))
                XCTAssertTrue(before != after, "Selected mode must have visible state as well as a semantic name")
                try await activate(try await button(label: "Select", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .browse }
                XCTAssertEqual(mounted.binding.wrappedValue.measures.flatMap(\.chordEvents), original.measures.flatMap(\.chordEvents))
                XCTAssertEqual(mounted.binding.wrappedValue.roadmapObjects, original.roadmapObjects)
                if width != 420 { attach(await screenshot(mounted.window), name: "\(style.rawValue) editor tools width \(Int(width))") }
                await mounted.close()
            }
        }
        // One bounded large-text check exercises the real helper and Guide,
        // rather than multiplying the entire tool matrix at every text size.
        let largeText = try await mountEditor(style: .rhythmSectionSheet, width: 320,
            dynamicTypeSize: .accessibility3)
        await settleDisplay(largeText.window)
        let purpose = try await node(identifier: "editor-guidance-purpose", in: largeText)
        let step = try await node(identifier: "editor-guidance-step-1", in: largeText)
        let guide = try await node(identifier: "editor-tool-guide-button", in: largeText)
        let purposeFrame = purpose.frame(in: largeText.window)
        let stepFrame = step.frame(in: largeText.window)
        let guideFrame = guide.frame(in: largeText.window)
        XCTAssertTrue(largeText.window.bounds.contains(purposeFrame))
        XCTAssertTrue(largeText.window.bounds.contains(stepFrame))
        XCTAssertGreaterThan(stepFrame.height, 44, "The long instruction must wrap at the large text size")
        XCTAssertFalse(purposeFrame.intersects(guideFrame))
        XCTAssertFalse(stepFrame.intersects(guideFrame))
        assertBox(guide, in: largeText)
        attach(await screenshot(largeText.window), name: "320-point helper wraps at accessibility3 with reachable Guide")
        try await activate(guide)
        // The toolbar can expose its pictograph's identifier on a label node.
        // Inspect and activate the actual semantic button, not that artwork.
        let done = try await button(label: "Done", in: largeText)
        let doneFrame = done.frame(in: largeText.window)
        if !done.isButton || doneFrame.width < 43.9 || doneFrame.height < 43.9
            || !largeText.window.bounds.insetBy(dx: -1, dy: -1).contains(doneFrame) {
            let nodes = try NativeAccessibilityLookup.nodes(in: largeText.window).filter {
                $0.identifier == "editor-tool-guide-done" || $0.element.accessibilityLabel == "Done"
            }
            var details = nodes.map { node in
                "\(String(reflecting: type(of: node.element))) id=\(node.identifier ?? "nil") button=\(node.isButton) frame=\(node.frame(in: largeText.window)) traits=\(node.element.accessibilityTraits.rawValue)"
            }.joined(separator: "\n")
            let ownerChain = viewChain(from: done.owner)
            let nativeControl = ownerChain.first { $0 is UIControl }
            details += "\nDone owner chain: \(viewDetails(ownerChain, in: largeText.window))"
            let target = CGRect(x: doneFrame.midX - 22, y: doneFrame.midY - 22, width: 44, height: 44)
            let probes = [CGPoint(x: target.midX, y: target.midY),
                CGPoint(x: target.minX + 1, y: target.minY + 1), CGPoint(x: target.maxX - 1, y: target.minY + 1),
                CGPoint(x: target.minX + 1, y: target.maxY - 1), CGPoint(x: target.maxX - 1, y: target.maxY - 1)]
            for point in probes {
                let hit = largeText.window.hitTest(point, with: nil)
                let isOwnedHit = nativeControl.map { control in hit === control || hit?.isDescendant(of: control) == true } ?? false
                details += "\n44-point probe \(point): ownedByDoneUIControl=\(isOwnedHit); \(viewDetails(viewChain(from: hit), in: largeText.window))"
            }
            let diagnostic = XCTAttachment(string: details)
            diagnostic.name = "Guide Done public accessibility nodes"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
            attach(await screenshot(largeText.window), name: "Guide Done button geometry diagnostic")
        }
        assertBox(done, in: largeText)
        try await activate(done)
        try await wait(largeText) { self.presentedController(in: largeText.host) == nil }
        XCTAssertEqual(largeText.canvas?.interactionMode, .browse)
        await largeText.close()
    }

    func testRepeatStartEndCancelAndMeasureInsertionChoicesKeepTheirMeaning() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for (width, textSize) in [
                (regularWidth, DynamicTypeSize.large), (320, .large),
                (regularWidth, .accessibility3), (320, .accessibility3),
                (regularWidth, .accessibility5), (320, .accessibility5)
            ] {
                let mounted = try await mountEditor(style: style, width: width, dynamicTypeSize: textSize)
                let compactScroll = try compactControlsScroll(in: mounted)
                if width == 320 && textSize.isAccessibilitySize {
                    XCTAssertNotNil(compactScroll, "Compact accessibility tools must expose their bounded native scroll")
                } else {
                    XCTAssertNil(compactScroll, "Normal and wide tool layouts retain their existing structure")
                }
                let ids = mounted.binding.wrappedValue.measures.map(\.id)
                let originalChords = mounted.binding.wrappedValue.measures.flatMap(\.chordEvents)
                try await activate(try await button(label: "Measures", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .measureEdit }
                try await selectMeasure(ids[0], in: mounted)
                for title in ["Add bar after", "Add bar stack", "Add opening bar", "Add double bar"] {
                    assertBox(try await button(label: title, in: mounted), in: mounted)
                }
                try await activate(try await button(label: "Add bar after", in: mounted))
                try await wait(mounted) { mounted.binding.wrappedValue.measures.count == ids.count + 1 }
                XCTAssertEqual(mounted.binding.wrappedValue.measures.flatMap(\.chordEvents), originalChords)
                if width == 320 {
                    attach(await screenshot(mounted.window), name: "\(style.rawValue) ordinary hybrid measure insertion")
                }
                try await activate(try await button(label: "Repeats", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .repeatEdit }
                try await selectMeasure(ids[0], in: mounted)
                let start = try await node(identifier: "editor-repeat-top-boundary", in: mounted)
                assertBox(start, in: mounted)
                XCTAssertEqual(start.element.accessibilityLabel, "Start Repeat")
                let startFrame = try stableControlFrame(start, in: mounted)
                for label in ["Start Repeat", "Repeat This Measure", "Remove Repeat", "Add Ending",
                              "Edit Ending…", "Remove Ending"] {
                    let action: NativeAccessibilityLookup.Node
                    if label == "Start Repeat" { action = start }
                    else { action = try await button(label: label, in: mounted) }
                    assertBox(action, in: mounted)
                    try assertBottomCaptionPaint(action, in: mounted,
                        image: await screenshot(mounted.window), textSize: textSize)
                }
                try await activate(try await node(identifier: "editor-repeat-top-boundary", in: mounted))
                let topGuidance = try await node(identifier: "editor-guidance-step-1", in: mounted)
                XCTAssertEqual(topGuidance.element.accessibilityLabel,
                    "Tap the last measure, then End Repeat in Repeats.")
                let end = try await node(identifier: "editor-repeat-top-boundary", in: mounted)
                XCTAssertEqual(end.element.accessibilityLabel, "End Repeat")
                assertBox(end, in: mounted)
                assertStableQuickBox(try stableControlFrame(end, in: mounted), comparedWith: startFrame)
                assertFullEndRepeatCaptionFits(end, textSize: textSize, in: mounted)
                let endImage = await screenshot(mounted.window)
                let endContext = "\(style.rawValue) Repeats End Repeat \(textSize) width \(Int(width))"
                attach(endImage, name: endContext)
                try assertBottomCaptionPaint(end, in: mounted, image: endImage,
                    textSize: textSize, context: endContext)
                assertBox(try await button(label: "Cancel", in: mounted), in: mounted)
                try await selectMeasure(ids[1], in: mounted)
                try await activate(try await node(identifier: "editor-repeat-top-boundary", in: mounted))
                try await wait(mounted) { mounted.binding.wrappedValue.roadmapObjects.contains { $0.type == .repeatSpan } }
                let repeatSpan = try XCTUnwrap(mounted.binding.wrappedValue.roadmapObjects.first { $0.type == .repeatSpan })
                XCTAssertEqual(repeatSpan.startMeasureID, ids[0]); XCTAssertEqual(repeatSpan.endMeasureID, ids[1])
                let saved = mounted.binding.wrappedValue
                try await selectMeasure(ids[2], in: mounted)
                try await activate(try await node(identifier: "editor-repeat-top-boundary", in: mounted))
                try await activate(try await button(label: "Cancel", in: mounted))
                XCTAssertEqual(mounted.binding.wrappedValue, saved, "Cancel cannot commit the pending repeat")
                try await activate(try await button(label: "Measures", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .measureEdit }
                try await selectMeasure(ids[1], in: mounted)
                XCTAssertEqual(mounted.canvas?.interactionMode, .measureEdit)
                let insertionLabels = ["Add Inside Repeat", "Add After Repeat", "Add bar stack",
                    "Add opening bar", "Add double bar"]
                for label in insertionLabels { _ = try await button(label: label, in: mounted) }
                // Compare one settled content layout. At accessibility sizes,
                // the bounded tools scroll need not show every row at once;
                // each complete action must still be reachable by scrolling.
                let snapshot = try NativeAccessibilityLookup.nodes(in: mounted.window)
                var insertionFrames: [CGRect] = []
                for label in insertionLabels {
                    let action = try XCTUnwrap(snapshot.first { $0.isButton && $0.element.accessibilityLabel == label })
                    XCTAssertTrue(action.isEnabled)
                    if compactScroll == nil { assertBox(action, in: mounted) }
                    let frame = try stableControlFrame(action, in: mounted)
                    XCTAssertGreaterThanOrEqual(frame.width, 43.9)
                    XCTAssertGreaterThanOrEqual(frame.height, 43.9)
                    XCTAssertTrue(insertionFrames.allSatisfy { !frame.insetBy(dx: 1, dy: 1).intersects($0.insetBy(dx: 1, dy: 1)) },
                        "Insertion pictographs must have independent boxes in the same layout")
                    insertionFrames.append(frame)
                }
                if compactScroll != nil {
                    let beforeInsertionScroll = try compactCanvasState(in: mounted)
                    for label in insertionLabels {
                        let action = try await button(label: label, in: mounted)
                        assertBox(action, in: mounted)
                        let image = await screenshot(mounted.window)
                        let context = "\(style.rawValue) reachable \(label) \(textSize) width \(Int(width))"
                        try assertBottomCaptionPaint(action, in: mounted,
                            image: image, textSize: textSize, context: context)
                        attach(image, name: context)
                        assertCompactCanvasUnchanged(beforeInsertionScroll, in: mounted)
                    }
                } else {
                    let insertionImage = await screenshot(mounted.window)
                    for label in insertionLabels {
                        let action = try XCTUnwrap(snapshot.first { $0.isButton && $0.element.accessibilityLabel == label })
                        try assertBottomCaptionPaint(action, in: mounted,
                            image: insertionImage, textSize: textSize)
                    }
                    if width == 320 {
                        attach(insertionImage, name: "\(style.rawValue) all five narrow hybrid repeat insertion actions")
                    }
                }
                XCTAssertEqual(mounted.binding.wrappedValue, saved)

                // Exercise the sidebar independently of the existing top-tool
                // flow, using the other row so a duplicate cannot hide a miss.
                try await activate(try await button(label: "Repeats", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .repeatEdit }
                try await selectMeasure(ids[2], in: mounted)
                let beforeQuickScroll = try compactPreservationState(in: mounted)
                let quickStart = try await node(identifier: "editor-sidebar-repeat", in: mounted)
                XCTAssertEqual(quickStart.element.accessibilityLabel, "Start Repeat")
                assertBox(quickStart, in: mounted)
                let quickStartFrame = try stableControlFrame(quickStart, in: mounted)
                let quickStartImage = await screenshot(mounted.window)
                if let beforeQuickScroll { assertCompactCanvasUnchanged(beforeQuickScroll, in: mounted) }
                try assertQuickRepeatWords(quickStart, in: mounted, image: quickStartImage)
                let adjacentStart = try await node(identifier: "editor-sidebar-text", in: mounted).frame(in: mounted.window)
                XCTAssertFalse(quickStart.frame(in: mounted.window).insetBy(dx: 1, dy: 1).intersects(adjacentStart.insetBy(dx: 1, dy: 1)))
                attach(quickStartImage, name: "\(style.rawValue) Quick Actions Start Repeat width \(Int(width))")
                try await activate(quickStart)
                let quickGuidance = try await node(identifier: "editor-guidance-step-1", in: mounted)
                XCTAssertEqual(quickGuidance.element.accessibilityLabel,
                    "Tap the last measure, then End Repeat in Quick Actions.")
                let pendingChart = mounted.binding.wrappedValue
                let beforeCollapse = try compactPreservationState(in: mounted)
                try await activate(try await node(identifier: "editor-quick-actions-toggle", in: mounted))
                let hiddenQuickGuidance = try await node(identifier: "editor-guidance-step-1", in: mounted)
                XCTAssertEqual(hiddenQuickGuidance.element.accessibilityLabel,
                    "Tap the last measure, then End Repeat in Repeats.")
                assertBox(try await node(identifier: "editor-repeat-top-boundary", in: mounted), in: mounted)
                if let beforeCollapse { assertCompactCanvasUnchanged(beforeCollapse, in: mounted) }
                try await activate(try await node(identifier: "editor-quick-actions-toggle", in: mounted))
                let reopenedQuickGuidance = try await node(identifier: "editor-guidance-step-1", in: mounted)
                XCTAssertEqual(reopenedQuickGuidance.element.accessibilityLabel,
                    "Tap the last measure, then End Repeat in Quick Actions.")
                XCTAssertEqual(mounted.binding.wrappedValue, pendingChart,
                    "Changing where the pending repeat is finished cannot alter saved chart content.")
                if let beforeCollapse { assertCompactCanvasUnchanged(beforeCollapse, in: mounted) }
                try await selectMeasure(ids[3], in: mounted)
                let quickEnd = try await node(identifier: "editor-sidebar-repeat", in: mounted)
                XCTAssertEqual(quickEnd.element.accessibilityLabel, "End Repeat")
                XCTAssertTrue(quickEnd.element.accessibilityTraits.contains(.selected))
                assertBox(quickEnd, in: mounted)
                assertStableQuickBox(try stableControlFrame(quickEnd, in: mounted), comparedWith: quickStartFrame)
                let quickEndImage = await screenshot(mounted.window)
                try assertQuickRepeatWords(quickEnd, in: mounted, image: quickEndImage)
                let adjacentEnd = try await node(identifier: "editor-sidebar-text", in: mounted).frame(in: mounted.window)
                XCTAssertFalse(quickEnd.frame(in: mounted.window).insetBy(dx: 1, dy: 1).intersects(adjacentEnd.insetBy(dx: 1, dy: 1)))
                attach(quickEndImage, name: "\(style.rawValue) Quick Actions End Repeat width \(Int(width))")
                try await activate(quickEnd)
                try await wait(mounted) {
                    mounted.binding.wrappedValue.roadmapObjects.contains {
                        $0.type == .repeatSpan && $0.startMeasureID == ids[2] && $0.endMeasureID == ids[3]
                    }
                }
                let quickSaved = mounted.binding.wrappedValue
                let returnedStart = try await node(identifier: "editor-sidebar-repeat", in: mounted)
                XCTAssertEqual(returnedStart.element.accessibilityLabel, "Start Repeat")
                assertStableQuickBox(try stableControlFrame(returnedStart, in: mounted), comparedWith: quickStartFrame)
                try await activate(returnedStart)
                try await activate(try await button(label: "Cancel", in: mounted))
                let cancelledStart = try await node(identifier: "editor-sidebar-repeat", in: mounted)
                XCTAssertEqual(cancelledStart.element.accessibilityLabel, "Start Repeat")
                assertBox(cancelledStart, in: mounted)
                assertStableQuickBox(try stableControlFrame(cancelledStart, in: mounted), comparedWith: quickStartFrame)
                XCTAssertEqual(mounted.binding.wrappedValue, quickSaved, "Sidebar Cancel cannot change saved repeats")
                XCTAssertEqual(mounted.binding.wrappedValue.measures.flatMap(\.chordEvents), originalChords)
                await mounted.close()
            }
        }
    }

    func testTimeFormAndTextToolsExposeSemanticChoicesWithoutPrematureEdits() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [regularWidth, 320] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                let targetID = original.measures[0].id

                // Creation tools stay reachable without a selection, while
                // placement actions must wait for a real measure target.
                XCTAssertNil(mounted.canvas?.selectedMeasureID)
                try await activate(try await node(identifier: "editor-sidebar-time-signature", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .timeSignatureEdit }
                for id in ["editor-time-signature-4-4", "editor-time-signature-6-8", "editor-time-signature-custom"] {
                    let action = try await node(identifier: id, in: mounted)
                    XCTAssertFalse(action.isEnabled); assertBox(action, in: mounted)
                }
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                try await activate(try await button(label: "Select", in: mounted))
                XCTAssertNil(mounted.canvas?.selectedMeasureID)
                try await activate(try await node(identifier: "editor-sidebar-form-markers", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .formMarkerEdit }
                for type in RoadmapType.navigationPointMarkerTypes {
                    let action = try await node(identifier: "form-marker-option-\(type.rawValue)", in: mounted)
                    XCTAssertEqual(action.element.accessibilityLabel, type.editorMenuDisplayText)
                    XCTAssertFalse(action.isEnabled); assertBox(action, in: mounted)
                }
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                try await activate(try await button(label: "Select", in: mounted))
                XCTAssertNil(mounted.canvas?.selectedMeasureID)
                try await activate(try await node(identifier: "editor-sidebar-text", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .textEdit }
                for label in ["Above", "Below"] {
                    let action = try await button(label: label, in: mounted)
                    XCTAssertFalse(action.isEnabled); assertBox(action, in: mounted)
                }
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                try await activate(try await button(label: "Select", in: mounted))

                try await selectMeasure(targetID, in: mounted)
                try await activate(try await node(identifier: "editor-sidebar-time-signature", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .timeSignatureEdit }
                for id in ["editor-time-signature-4-4", "editor-time-signature-6-8", "editor-time-signature-custom"] {
                    let action = try await node(identifier: id, in: mounted)
                    XCTAssertTrue(action.isEnabled); assertBox(action, in: mounted)
                }
                if width == 320 && style == .rhythmSectionSheet {
                    attach(await screenshot(mounted.window), name: "Narrow Rhythm time signature values and custom action")
                }
                try await activate(try await button(label: "Select", in: mounted))
                try await selectMeasure(targetID, in: mounted)
                try await activate(try await node(identifier: "editor-sidebar-form-markers", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .formMarkerEdit }
                for type in RoadmapType.navigationPointMarkerTypes {
                    let action = try await node(identifier: "form-marker-option-\(type.rawValue)", in: mounted)
                    XCTAssertEqual(action.element.accessibilityLabel, type.editorMenuDisplayText)
                    XCTAssertTrue(action.isEnabled); assertBox(action, in: mounted)
                }
                if width == 320 && style == .rhythmSectionSheet {
                    attach(await screenshot(mounted.window), name: "Narrow Rhythm form symbols and musical words")
                }
                try await activate(try await button(label: "Select", in: mounted))
                try await selectMeasure(targetID, in: mounted)
                try await activate(try await node(identifier: "editor-sidebar-text", in: mounted))
                try await wait(mounted) { mounted.canvas?.interactionMode == .textEdit }
                for label in ["Above", "Below"] {
                    let action = try await button(label: label, in: mounted)
                    XCTAssertTrue(action.isEnabled); assertBox(action, in: mounted)
                }
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Opening tool choices cannot add a cue, form marker, or meter change")
                await mounted.close()
            }
        }
    }

    func testSelectedCueActionsAndUnavailableLayoutRetainStateAndData() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [regularWidth, 320] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                try await selectMeasure(original.measures[0].id, in: mounted)
                let join = try await node(identifier: "measure-layout-action-joinRowAbove", in: mounted)
                assertBox(join, in: mounted)
                try assertWordPaint(join, in: mounted, image: await screenshot(mounted.window), textStart: 44)
                XCTAssertFalse(join.isEnabled, "A first-row measure has no row above")
                _ = join.element.accessibilityActivate()
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                let cue = try XCTUnwrap(original.cueTexts.first)
                let canvas = try XCTUnwrap(mounted.canvas)
                let cueLayout = try XCTUnwrap(pageLayout(mounted).systems.flatMap(\.measures)
                    .flatMap(\.cueTextLayouts).first { $0.id == cue.id })
                let cuePoint = CGPoint(x: cueLayout.frame.midX, y: cueLayout.frame.midY)
                canvas.handleRenderedEditTapGesture(PictographicSurfaceTap(point: cuePoint, view: canvas))
                try await wait(mounted) { mounted.canvas?.selectedCueTextID == cue.id }
                await settleDisplay(mounted.window)
                for label in ["Edit", "Delete"] {
                    let action = try await button(label: label, in: mounted)
                    assertBox(action, in: mounted)
                    try assertWordPaint(action, in: mounted, image: await screenshot(mounted.window), textStart: 8)
                }
                let controls = try NativeAccessibilityLookup.nodes(in: mounted.window)
                XCTAssertFalse(controls.contains { $0.isButton && ["Larger", "Smaller"].contains($0.element.accessibilityLabel ?? "") },
                    "Cue sizing uses the canvas handles instead of duplicate toolbar actions")
                XCTAssertFalse(controls.contains { ($0.element.accessibilityLabel ?? "").localizedCaseInsensitiveContains("text preview") },
                    "The selected cue does not add a separate Text Preview surface")
                let currentPage = pageLayout(mounted)
                let staff = currentPage.systems.flatMap(\.measures).map(\.staffFrame)
                let system = try XCTUnwrap(currentPage.systems.first {
                    $0.measures.flatMap(\.cueTextLayouts).contains { $0.id == cue.id }
                })
                let grow = LeadSheetCueTextEditOverlayGeometry.controlFrames(for: cueLayout,
                    within: currentPage.paperFrame(for: system)).grow
                canvas.handleRenderedEditTapGesture(PictographicSurfaceTap(
                    point: CGPoint(x: grow.midX, y: grow.midY), view: canvas))
                try await wait(mounted) { mounted.binding.wrappedValue.cueText(id: cue.id)?.scale != cue.scale }
                XCTAssertEqual(mounted.binding.wrappedValue.cueText(id: cue.id)?.text, cue.text)
                XCTAssertEqual(mounted.binding.wrappedValue.measures.flatMap(\.chordEvents), original.measures.flatMap(\.chordEvents))
                XCTAssertEqual(pageLayout(mounted).systems.flatMap(\.measures).map(\.staffFrame), staff)
                let resized = mounted.binding.wrappedValue
                try await activate(try await button(label: "Edit", in: mounted))
                try await wait(mounted) {
                    self.descendants(mounted.window).contains { $0 is IChartTypedUITextView && $0.window === mounted.window }
                }
                let panelNodes = try NativeAccessibilityLookup.nodes(in: mounted.window)
                XCTAssertFalse(panelNodes.contains { ($0.element.accessibilityLabel ?? "").localizedCaseInsensitiveContains("text preview") },
                    "The editor keeps a single writing field instead of a duplicate Text Preview")
                for label in ["Cancel", "Apply"] {
                    let action = try await button(label: label, in: mounted)
                    assertBox(action, in: mounted)
                    try assertWordPaint(action, in: mounted, image: await screenshot(mounted.window), textStart: 8)
                }
                try await activate(try await button(label: "Cancel", in: mounted))
                try await wait(mounted) {
                    !self.descendants(mounted.window).contains { $0 is IChartTypedUITextView && $0.window === mounted.window }
                }
                XCTAssertEqual(mounted.binding.wrappedValue, resized,
                    "Opening and cancelling the word-labelled editor must retain the canvas resize")
                if width == 320 && style == .rhythmSectionSheet {
                    attach(await screenshot(mounted.window), name: "Narrow selected cue word actions and canvas sizing")
                }
                await mounted.close()
            }
        }
    }

    func testWritingCommandsStayCenteredOverTheCanvasAcrossStylesModesAndWidths() async throws {
        let defaults = IChartStorageNamespace.defaults
        let key = ChordInkWorkflowSettings.manualRenderWithPreviewKey
        let previous = defaults.object(forKey: key)
        defer {
            if let previous { defaults.set(previous, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [regularWidth, 320] {
                for manual in [false, true] {
                    defaults.set(manual, forKey: key)
                    let mounted = try await mountEditor(style: style, width: width, mode: .chordEntry)
                    let original = mounted.binding.wrappedValue
                    let canvas = try XCTUnwrap(mounted.canvas)
                    let viewport = try XCTUnwrap(viewChain(from: canvas)
                        .compactMap { $0 as? LeadSheetDocumentViewport }.first)
                    let viewportFrame = viewport.convert(viewport.bounds, to: mounted.window)
                    let rendering = try await button(label: "Rendering: \(manual ? "Manual" : "Automatic")", in: mounted)
                    XCTAssertEqual(rendering.element.accessibilityLabel, "Rendering: \(manual ? "Manual" : "Automatic")")
                    let write = try await button(label: "Write", in: mounted)
                    let erase = try await button(label: "Erase", in: mounted)
                    let done = try await button(label: "Done", in: mounted)
                    let delete = try await button(label: "Clear Draft Ink", in: mounted)
                    var commands = [write, erase, rendering, delete, done]
                    XCTAssertFalse(delete.isEnabled, "Delete stays visible but unavailable when there is no draft ink")
                    try assertWordPaint(delete, in: mounted, image: await screenshot(mounted.window), textStart: 8)
                    if manual {
                        let render = try await button(label: "Render Chords", in: mounted)
                        commands.append(render)
                        XCTAssertFalse(render.isEnabled)
                        try assertWordPaint(render, in: mounted, image: await screenshot(mounted.window), textStart: 8)
                        let commandBottom = commands.map { $0.frame(in: mounted.window).maxY }.max() ?? 0
                        XCTAssertGreaterThanOrEqual(viewportFrame.minY - commandBottom, 52,
                            "Idle Manual reserves preview height without requiring an empty scroll view to materialize")
                    }
                    for command in commands { assertBox(command, in: mounted) }
                    assertWritingCommandCenter(commands, viewport: viewportFrame, in: mounted,
                        context: "\(style.rawValue) \(manual ? "Manual" : "Automatic") \(Int(width)) idle")
                    let idle = try NativeAccessibilityLookup.nodes(in: mounted.window)
                    XCTAssertFalse(idle.contains { ($0.element.accessibilityLabel ?? "").hasPrefix("Ready for chords") })
                    XCTAssertFalse(idle.contains { $0.isButton && $0.element.accessibilityLabel == "Review & Render" },
                        "The reserved review slot is not an idle action")

                    try await activate(erase)
                    try await wait(mounted) { canvas.inkToolMode == .erase }
                    try await activate(try await button(label: "Write", in: mounted))
                    try await wait(mounted) { canvas.inkToolMode == .write }
                    if !manual {
                        // Exercise the installed feedback callback without fabricating
                        // handwriting or a recognition result. Cadence suites cover
                        // real source/preview transitions in both rendering modes.
                        let activity = try XCTUnwrap(canvas.onChordInkAutomaticActivityChanged)
                        activity(.init(chartID: original.id, sourceRevision: canvas.automaticChordInputRevision,
                            hasSourceInk: true, phase: .waiting, pendingTargetCount: 1,
                            inputAt: Date().addingTimeInterval(-0.5)))
                        let feedback = try await node(identifier: "Chord automatic ink feedback", in: mounted)
                        assertBox(feedback, in: mounted)
                        let current = try await writingCommandNodes(manual: false, in: mounted)
                        assertWritingCommandCenter(current, viewport: viewportFrame, in: mounted,
                            context: "\(style.rawValue) Automatic \(Int(width)) feedback")
                        let currentViewport = viewport.convert(viewport.bounds, to: mounted.window)
                        XCTAssertEqual(currentViewport.minX, viewportFrame.minX, accuracy: 0.5)
                        XCTAssertEqual(currentViewport.minY, viewportFrame.minY, accuracy: 0.5)
                        XCTAssertEqual(currentViewport.width, viewportFrame.width, accuracy: 0.5)
                        XCTAssertEqual(currentViewport.height, viewportFrame.height, accuracy: 0.5,
                            "Status arrival cannot move or resize the writing viewport")
                    }
                    let commandBottom = commands.map { $0.frame(in: mounted.window).maxY }.max() ?? 0
                    XCTAssertLessThanOrEqual(commandBottom, viewportFrame.minY + 1,
                        "The actual writing controls stay above the visible canvas")
                    XCTAssertEqual(mounted.binding.wrappedValue, original)
                    attach(await screenshot(mounted.window),
                        name: "\(style.rawValue) \(manual ? "Manual" : "Automatic") centered writing commands \(Int(width))")
                    try await activate(try await button(label: "Done", in: mounted))
                    try await wait(mounted) { canvas.interactionMode == .browse }
                    XCTAssertEqual(mounted.binding.wrappedValue, original)
                    await mounted.close()
                }
            }
        }
    }

    func testDocumentChoicesKeepChosenDataVisibleAndWritingDisablesUnsafeActions() async throws {
        func setting(_ identifier: String, in mounted: Mounted, isAction: Bool = true) async throws -> NativeAccessibilityLookup.Node {
            var formScans: [ObjectIdentifier: NativeScrollRevealState] = [:]
            for _ in 0..<60 {
                mounted.window.layoutIfNeeded()
                // Resolve the current presented Form after it actually exists.
                // A single reset before presentation can miss its lazy rows.
                let formScrolls = nativeControlScrolls(in: mounted)
                var didResetForm = false
                for scroll in formScrolls where formScans[ObjectIdentifier(scroll)] == nil {
                    didResetForm = true
                    var scan = NativeScrollRevealState()
                    advanceNativeScroll(scroll, state: &scan)
                    formScans[ObjectIdentifier(scroll)] = scan
                }
                mounted.window.layoutIfNeeded()
                if let found = try NativeAccessibilityLookup.nodes(in: mounted.window).first(where: {
                    $0.identifier == identifier && !$0.frame(in: mounted.window).isEmpty
                        && (identifier != "chart-pitch-chart-key" || $0.isButton)
                        && mounted.window.bounds.insetBy(dx: -1, dy: -1).contains($0.frame(in: mounted.window))
                        && nativeControlIsReachable($0, in: mounted)
                }) {
                    if isAction { assertBox(found, in: mounted) }
                    else {
                        let frame = found.frame(in: mounted.window)
                        XCTAssertGreaterThanOrEqual(frame.height, 44)
                        XCTAssertTrue(mounted.window.bounds.insetBy(dx: -1, dy: -1).contains(frame))
                    }
                    return found
                }
                // Give the just-reset lazy Form one existing polling turn at
                // its top before advancing; do not scan past it immediately.
                for scroll in formScrolls where !didResetForm {
                    let key = ObjectIdentifier(scroll)
                    var scan = formScans[key] ?? NativeScrollRevealState()
                    advanceNativeScroll(scroll, state: &scan)
                    formScans[key] = scan
                }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            await attachLookupScopeDiagnostic(in: mounted, description: "settings identifier=\(identifier)",
                targetIdentifier: identifier, targetLabel: nil) { node in
                    node.identifier == identifier && !node.frame(in: mounted.window).isEmpty
                        && (identifier != "chart-pitch-chart-key" || node.isButton)
                        && mounted.window.bounds.insetBy(dx: -1, dy: -1).contains(node.frame(in: mounted.window))
                }
            XCTFail("Missing reachable named settings control \(identifier)")
            throw SurfaceFailure.missingControl
        }
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            for width: CGFloat in [regularWidth, 320] {
                let mounted = try await mountEditor(style: style, width: width)
                let original = mounted.binding.wrappedValue
                try await activate(try await node(identifier: "editor-document-settings", in: mounted))
                let typedHeader = try await setting("document-settings-header-typed", in: mounted)
                try assertWordPaint(typedHeader, in: mounted, image: await screenshot(mounted.window), textStart: 38)
                let handwritten = try await setting("document-settings-header-handwritten", in: mounted)
                try assertWordPaint(handwritten, in: mounted, image: await screenshot(mounted.window), textStart: 38)
                XCTAssertEqual(mounted.binding.wrappedValue, original)
                if width == 320 && style == .simpleChordSheet {
                    attach(await screenshot(mounted.window), name: "Named Chart Settings with readable Header choices")
                }
                try await activate(try await setting("document-settings-key", in: mounted))
                let currentKey = try await setting("chart-pitch-chart-key", in: mounted, isAction: false)
                XCTAssertTrue(currentKey.isButton, "The identifier must belong to the native menu picker, not a static label")
                XCTAssertEqual(currentKey.element.accessibilityValue, original.displayedDocumentKey.titleDisplayText)
                try assertWordPaint(currentKey, in: mounted, image: await screenshot(mounted.window), textStart: 12)
                let instrument = try await setting("chart-pitch-instrument", in: mounted, isAction: false)
                XCTAssertTrue((instrument.element.accessibilityValue ?? "").contains(original.defaultTranspositionView.displayText))
                try assertWordPaint(instrument, in: mounted, image: await screenshot(mounted.window), textStart: 12)
                if width == 320 && style == .simpleChordSheet {
                    attach(await screenshot(mounted.window), name: "Dedicated pitch Form retains readable key and instrument values")
                }
                try await activate(try await find(in: mounted, description: "button identifier=chart-pitch-close") {
                    $0.identifier == "chart-pitch-close" && $0.isButton
                })
                try await wait(mounted) { self.presentedController(in: mounted.host) == nil }
                try await activate(try await node(identifier: "editor-document-settings", in: mounted))
                try await activate(try await setting("document-settings-fonts", in: mounted))
                let font = original.typography.matchedSet.releaseSafeTextFamily
                let fontRow = try await revealFontChoice(identifier: "font-matched-\(font.rawValue)", in: mounted)
                XCTAssertTrue((fontRow.element.accessibilityLabel ?? "").contains(font.displayText))
                assertBox(fontRow, in: mounted)
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Opening named settings and reading the chosen data must not alter the chart")
                await mounted.close()
            }
            let writing = try await mountEditor(style: style, width: 320, mode: .chordEntry)
            let original = writing.binding.wrappedValue
            try await activate(try await node(identifier: "editor-document-settings", in: writing))
            for id in ["document-settings-header-typed", "document-settings-header-handwritten", "document-settings-key", "document-settings-style"] {
                let row = try await setting(id, in: writing)
                XCTAssertFalse(row.isEnabled)
                _ = row.element.accessibilityActivate()
            }
            XCTAssertEqual(writing.binding.wrappedValue, original)
            XCTAssertEqual(writing.canvas?.interactionMode, .chordEntry)
            await writing.close()
        }
    }

    func testPitchMenuRowsFitActualNarrowWidthAtLargestTextWithoutChangingChart() async throws {
        for style in [ChartLayoutStyle.simpleChordSheet, .rhythmSectionSheet] {
            let mounted = try await mountEditor(style: style, width: 320, dynamicTypeSize: .accessibility5)
            // Model the OS category on this disposable window as well as the
            // SwiftUI root, so UIKit-backed modal controls inherit the request.
            let category = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
            mounted.window.traitOverrides.preferredContentSizeCategory = category
            mounted.window.updateTraitsIfNeeded()
            await settleDisplay(mounted.window)
            XCTAssertEqual(mounted.window.traitCollection.preferredContentSizeCategory, category)
            let expectedBodyFont = UIFont.preferredFont(forTextStyle: .body,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
            XCTAssertEqual(mounted.window.bounds.width, 320, accuracy: 0.5,
                "The presented pitch Form must use an actual 320-point test window")
            // Seed one valid synthetic source archive locally so equality below
            // checks retained ink bytes rather than only absent optional data.
            let sourcePath = PKStrokePath(controlPoints: [
                PKStrokePoint(location: CGPoint(x: 8, y: 8), timeOffset: 0,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
                PKStrokePoint(location: CGPoint(x: 20, y: 14), timeOffset: 0.1,
                    size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            ], creationDate: Date(timeIntervalSinceReferenceDate: 1))
            let sourceInk = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
                path: sourcePath, transform: .identity, mask: nil, randomSeed: 7)]).dataRepresentation()
            var seeded = mounted.binding.wrappedValue
            seeded.systems[0].measures[0].chordEvents[0].sourceInkData = sourceInk
            mounted.binding.wrappedValue = seeded
            await settleDisplay(mounted.window)
            let original = mounted.binding.wrappedValue
            XCTAssertFalse(sourceInk.isEmpty)
            XCTAssertEqual(try PKDrawing(data: sourceInk).strokes.count, 1)

            try await activate(try await find(in: mounted, description: "button identifier=editor-document-settings") {
                $0.identifier == "editor-document-settings" && $0.isButton
            })
            try await activate(try await find(in: mounted, description: "button identifier=document-settings-key") {
                $0.identifier == "document-settings-key" && $0.isButton
            })
            // Settings dismisses before Pitch opens through its onDismiss.
            // Admit the actual pitch surface before capturing its controller.
            _ = try await find(in: mounted, description: "button identifier=chart-pitch-chart-key") {
                $0.identifier == "chart-pitch-chart-key" && $0.isButton
            }
            let panel = try XCTUnwrap(presentedController(in: mounted.host))
            let panelView = try XCTUnwrap(panel.viewIfLoaded)
            XCTAssertTrue(panelView.window === mounted.window)
            panelView.updateTraitsIfNeeded()
            await settleDisplay(mounted.window)
            XCTAssertEqual(panel.traitCollection.preferredContentSizeCategory, category)
            XCTAssertEqual(panelView.traitCollection.preferredContentSizeCategory, category)
            let rows = [
                ("chart-pitch-chart-key", "Chart Key", original.displayedDocumentKey.titleDisplayText),
                ("chart-pitch-instrument", "Instrument",
                    "\(original.defaultTranspositionView.displayText) (\(original.defaultTranspositionView.intervalDisplayText))"),
                ("chart-pitch-interval", "Interval to Apply", Chart.intervalDisplayText(forNormalizedSemitones: 1))
            ]
            for (identifier, title, expectedValue) in rows {
                let row = try await find(in: mounted, description: "button identifier=\(identifier)") {
                    $0.identifier == identifier && $0.isButton
                }
                let frame = row.frame(in: mounted.window)
                XCTAssertTrue(row.isButton)
                XCTAssertTrue(row.isEnabled)
                XCTAssertGreaterThanOrEqual(frame.width, 44)
                XCTAssertGreaterThanOrEqual(frame.height, 44)
                XCTAssertTrue(mounted.window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame))
                XCTAssertTrue(nativeControlIsReachable(row, in: mounted),
                    "The complete native pitch action must be inside its actual clipped Form viewport")
                // A fitting Form still owns its rows even without overflow.
                // Discover only this presented panel's attached, visible
                // scrollers, not the overflow-only reveal-helper inventory.
                let formScrolls = descendants(panelView).compactMap { $0 as? UIScrollView }.filter { scroll in
                    guard scroll.window === mounted.window, scroll.isScrollEnabled,
                          !scroll.bounds.isEmpty,
                          viewChain(from: scroll).allSatisfy({ !$0.isHidden && $0.alpha > 0 }) else { return false }
                    if let canvas = mounted.canvas,
                       scroll === canvas || canvas.isDescendant(of: scroll) || scroll.isDescendant(of: canvas) { return false }
                    return belongsToCompactControls(row, scroll: scroll, in: mounted)
                }
                XCTAssertFalse(formScrolls.isEmpty,
                    "This largest-text pitch row must belong to the presented native Form scroller")
                for scroll in formScrolls {
                    XCTAssertTrue(compactControlsViewport(scroll, in: mounted)
                        .insetBy(dx: -0.5, dy: -0.5).contains(frame),
                        "The complete pitch row must fit its verified owning Form viewport")
                }
                assertBox(row, in: mounted)
                XCTAssertEqual(row.element.accessibilityLabel, title)
                XCTAssertEqual(row.element.accessibilityValue, expectedValue)
                // Category metadata alone is insufficient: the rendered
                // native row must also grow to fit at least one AX5 body line.
                XCTAssertGreaterThan(frame.height, 44)
                XCTAssertGreaterThanOrEqual(frame.height, ceil(expectedBodyFont.lineHeight))
                let renderedFontSizes = descendants(panelView).compactMap { $0 as? UILabel }.filter {
                    $0.window === mounted.window && !$0.bounds.isEmpty
                        && !($0.text ?? "").isEmpty
                        && viewChain(from: $0).allSatisfy({ !$0.isHidden && $0.alpha > 0 })
                }.map { $0.font.pointSize }
                let metrics = XCTAttachment(string: "identifier=\(identifier) frame=\(frame) "
                    + "windowCategory=\(mounted.window.traitCollection.preferredContentSizeCategory.rawValue) "
                    + "panelCategory=\(panel.traitCollection.preferredContentSizeCategory.rawValue) "
                    + "expectedAX5BodyPointSize=\(expectedBodyFont.pointSize) "
                    + "expectedAX5BodyLineHeight=\(expectedBodyFont.lineHeight) "
                    + "owningFormScrolls=\(formScrolls.count) "
                    + "visibleUILabelFontSizes=\(Set(renderedFontSizes).sorted())")
                metrics.name = "Genuine largest-text pitch row geometry and public font samples"
                metrics.lifetime = .keepAlways
                add(metrics)
                let image = await screenshot(mounted.window)
                try assertWordPaint(row, in: mounted, image: image, textStart: 12)
                attach(image, name: "\(style.rawValue) 320-point accessibility5 pitch row \(identifier)")
                XCTAssertEqual(mounted.binding.wrappedValue, original,
                    "Reading and scrolling pitch settings cannot change chart content or source ink")
            }
            try await activate(try await find(in: mounted, description: "button identifier=chart-pitch-close") {
                $0.identifier == "chart-pitch-close" && $0.isButton
            })
            try await wait(mounted) { self.presentedController(in: mounted.host) == nil }
            XCTAssertEqual(mounted.binding.wrappedValue, original)
            XCTAssertEqual(mounted.binding.wrappedValue.systems[0].measures[0].chordEvents[0].sourceInkData, sourceInk)
            await mounted.close()
        }
    }

    private var catalogRoles: [(String, EditorActionPictograph)] {
        var roles: [(String, EditorActionPictograph)] = [
            ("Select", .select), ("Write/Render", .writeAndRender), ("Ink", .freeInk), ("Measures", .measures), ("Repeats", .repeats),
            ("Start repeat", .startRepeat), ("End repeat", .endRepeat), ("One repeat", .repeatMeasure), ("Remove repeat", .removeRepeat),
            ("Add ending", .addEnding), ("Edit ending", .editEnding), ("Remove ending", .removeEnding),
            ("1st ending", .firstEnding), ("2nd ending", .secondEnding), ("Custom ending", .customEnding),
            ("Add measure", .addMeasureAfter), ("Inside", .addInsideRepeat), ("After", .addAfterRepeat),
            ("Multiple", .addMultipleMeasures), ("At beginning", .addMeasureAtBeginning), ("Double bar", .addDoubleBarline),
            ("Delete bar", .deleteMeasure), ("Delete range", .deleteMeasureRange), ("Confirm range", .confirmDeleteRange),
            ("New row", .startNewRow), ("Join above", .joinRowAbove), ("Move below", .moveToRowBelow),
            ("Even row", .evenSystemMeasures), ("Fill row", .fillRow), ("Merge bars", .mergeMeasures),
            ("Add text", .addText), ("Above", .textAbove), ("Below", .textBelow), ("Edit text", .editText),
            ("Larger", .larger), ("Smaller", .smaller), ("Reset width", .resetWidth), ("Reset height", .resetPosition),
            ("Form", .formMarkers), ("4/4", .timeSignature(numerator: 4, denominator: 4)),
            ("6/8", .timeSignature(numerator: 6, denominator: 8)), ("12/8", .timeSignature(numerator: 12, denominator: 8)),
            ("Custom time", .customTimeSignature), ("Key", .keySignature), ("Transpose", .transpose),
            ("Fonts", .typography), ("Header", .header), ("Appearance", .appearance),
            ("Automatic", .automaticRender), ("Manual", .manualRender),
            ("Move", .manipulation(.moveHorizontal)), ("Lengthen", .manipulation(.lengthen)), ("Height", .manipulation(.moveVertical))
        ]
        roles += RoadmapType.navigationPointMarkerTypes.map { ($0.editorMenuDisplayText, .formMarker($0)) }
        return roles
    }

    private func raster(_ role: EditorActionPictograph) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 40), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 64, height: 40))
            role.templateImage.withTintColor(.black, renderingMode: .alwaysOriginal)
                .draw(in: CGRect(x: 0, y: 0, width: 64, height: 40))
        }
    }

    private func mountEditor(style: ChartLayoutStyle, width: CGFloat,
        mode: EditorCanvasMode = .browse, dynamicTypeSize: DynamicTypeSize = .large) async throws -> Mounted {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        var chart = Chart.blank(title: "Pictographic editor QA", measureCount: 4, layoutStyle: style)
        chart.hasCompletedInitialSetup = true
        chart.documentKey = .gMajor
        chart.defaultTranspositionView = .bb
        chart.typography.matchedSet = .leland
        let ids = chart.measures.map(\.id)
        for row in chart.systems.indices {
            for index in chart.systems[row].measures.indices {
                chart.systems[row].measures[index].authoringState = .committed
                chart.systems[row].measures[index].barlineAfter = .single
            }
        }
        let rows: [[UUID: ClosedRange<Double>]] = [
            [ids[0]: 0...0.5, ids[1]: 0.5...1], [ids[2]: 0...0.5, ids[3]: 0.5...1]
        ]
        XCTAssertTrue(chart.adoptPaperMeasureLayout(rows))
        for (index, id) in ids.enumerated() {
            let text = ["C7", "Dm7", "G7", "Cmaj7"][index]
            XCTAssertNotNil(chart.appendRecognizedChordEvent(try ChordSymbolParser.parse(text), rawInput: text,
                to: id, atFraction: 0))
        }
        XCTAssertNotNil(chart.addCueText("Strings\nenter softly", anchorMeasureID: ids[0], position: .above, atFraction: 0.5))
        let store = ChartLibraryStore(charts: [chart], selectedChartID: chart.id,
            repository: FileChartRepository(url: directory.appendingPathComponent("library.json")))
        let binding = try XCTUnwrap(store.editorBinding(for: chart.id))
        let view = NavigationStack {
            EditorView(chart: binding,
                chordInkUserCorrectionMemoryStore: .init(url: directory.appendingPathComponent("corrections.json")),
                initialCanvasMode: mode, recognizesChordInk: false)
        }
        .environmentObject(store)
        .environmentObject(IChartPDFLibraryStore(baseDirectory: directory.appendingPathComponent("PDF Library")))
        .environment(\.accessibilityEnabled, true)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        let mounted = try await mount(view, width: width)
        mounted.binding = binding
        mounted.canvas = descendants(mounted.host.view).compactMap { $0 as? LeadSheetCanvasUIKitView }.first
        XCTAssertNotNil(mounted.canvas)
        return mounted
    }

    private func mount<Content: View>(_ root: Content, width: CGFloat) async throws -> Mounted {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive })
        let previous = scene.windows.first(where: \.isKeyWindow)
        let host = PictographicSurfaceHostingController(rootView: root
            .environment(\.accessibilityEnabled, true)
            .frame(width: width)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        let window = UIWindow(windowScene: scene)
        let sceneBounds = scene.coordinateSpace.bounds
        XCTAssertLessThanOrEqual(width, sceneBounds.width,
            "The tested viewport cannot exceed the physical foreground scene")
        window.frame = CGRect(origin: sceneBounds.origin,
            size: CGSize(width: width, height: sceneBounds.height))
        window.rootViewController = host; window.makeKeyAndVisible()
        let mounted = Mounted(window: window, host: host, previous: previous)
        addTeardownBlock { @MainActor in await mounted.close() }
        try await wait(mounted) { host.hasAppeared && window.isKeyWindow }
        XCTAssertEqual(window.bounds.width, width, accuracy: 0.5)
        XCTAssertEqual(host.view.bounds.width, width, accuracy: 0.5,
            "The hosted editor and reachability assertions must use the same viewport")
        return mounted
    }

    private var regularWidth: CGFloat {
        let foreground = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        return min(900, foreground?.coordinateSpace.bounds.width ?? 900)
    }

    private func selectMeasure(_ id: UUID, in mounted: Mounted) async throws {
        let canvas = try XCTUnwrap(mounted.canvas)
        let page = pageLayout(mounted)
        let measure = try XCTUnwrap(page.systems.flatMap(\.measures).first { $0.sourceMeasureID == id })
        let point = CGPoint(x: measure.staffFrame.midX, y: measure.staffFrame.maxY - 4)
        canvas.handleRenderedEditTapGesture(PictographicSurfaceTap(point: point, view: canvas))
        try await wait(mounted) { mounted.canvas?.selectedMeasureID == id }
        await settleDisplay(mounted.window)
    }

    private func pageLayout(_ mounted: Mounted) -> LeadSheetPageLayout {
        LeadSheetPageLayoutEngine.pageLayout(for: mounted.binding.wrappedValue,
            pageSize: mounted.canvas?.bounds.size ?? CGSize(width: 900, height: 1400))
    }

    /// Font samples are in a lazy List. Scroll the presented list like a user
    /// until the saved font's row is materialized; an AX lookup cannot reveal
    /// a row that has not been created yet.
    private func revealFontChoice(identifier: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        for _ in 0..<40 {
            mounted.window.layoutIfNeeded()
            if let row = try NativeAccessibilityLookup.nodes(in: mounted.window).first(where: { $0.identifier == identifier }) {
                reveal(row, in: mounted)
                await settleDisplay(mounted.window)
                return try await node(identifier: identifier, in: mounted)
            }
            if let panel = presentedController(in: mounted.host)?.view,
               let scroll = descendants(panel).compactMap({ $0 as? UIScrollView }).first(where: {
                   $0.contentSize.height > $0.bounds.height + 1
               }) {
                let minimum = -scroll.adjustedContentInset.top
                let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                let next = min(maximum, scroll.contentOffset.y + max(44, scroll.bounds.height * 0.6))
                scroll.setContentOffset(CGPoint(x: 0, y: next), animated: false)
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(await screenshot(mounted.window), name: "Missing font sample \(identifier)")
        XCTFail("Font choice \(identifier) could not be reached by scrolling the presented list")
        throw SurfaceFailure.missingControl
    }

    private func node(identifier: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        try await find(in: mounted, description: "identifier=\(identifier)") { $0.identifier == identifier }
    }

    private func button(label: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        try await find(in: mounted, description: "button label=\(label)") { $0.isButton && $0.element.accessibilityLabel == label }
    }

    private func find(in mounted: Mounted, description: String,
        matching predicate: (NativeAccessibilityLookup.Node) -> Bool) async throws -> NativeAccessibilityLookup.Node {
        var scrollDirection: CGFloat = 1
        var nativeScans: [ObjectIdentifier: NativeScrollRevealState] = [:]
        var preservedCanvas: CompactCanvasState?
        defer {
            if let preservedCanvas { assertCompactCanvasUnchanged(preservedCanvas, in: mounted) }
        }
        for _ in 0..<60 {
            mounted.window.layoutIfNeeded()
            if let scroll = try compactControlsScroll(in: mounted) {
                let scoped = try NativeAccessibilityLookup.nodes(in: scroll)
                if let target = scoped.first(where: predicate) {
                    if preservedCanvas == nil { preservedCanvas = try compactCanvasState(in: mounted) }
                    scroll.scrollRectToVisible(mounted.window.convert(target.frame(in: mounted.window), to: scroll)
                        .insetBy(dx: 0, dy: -2), animated: false)
                    mounted.window.layoutIfNeeded()
                    if let refreshed = try NativeAccessibilityLookup.nodes(in: scroll).first(where: predicate),
                       compactControlsViewport(scroll, in: mounted).insetBy(dx: -0.5, dy: -0.5)
                        .contains(refreshed.frame(in: mounted.window)) { return refreshed }
                } else if let target = try NativeAccessibilityLookup.nodes(in: mounted.window).first(where: predicate),
                          !belongsToCompactControls(target, scroll: scroll, in: mounted),
                          mounted.window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(target.frame(in: mounted.window)),
                          target.frame(in: mounted.window).maxY <= compactControlsViewport(scroll, in: mounted).minY + 0.5 {
                    // Only the fixed primary strip is outside this scroll. Never move a canvas scroll.
                    return target
                } else {
                    if preservedCanvas == nil { preservedCanvas = try compactCanvasState(in: mounted) }
                    let minimum = -scroll.adjustedContentInset.top
                    let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
                    let current = min(maximum, max(minimum, scroll.contentOffset.y))
                    let step = max(44, scroll.bounds.height * 0.55)
                    if scrollDirection > 0 && current >= maximum - 0.5 { scrollDirection = -1 }
                    if scrollDirection < 0 && current <= minimum + 0.5 { scrollDirection = 0 }
                    let next = min(maximum, max(minimum, current + step * scrollDirection))
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: next), animated: false)
                }
            } else if let node = try NativeAccessibilityLookup.nodes(in: mounted.window).first(where: predicate) {
                reveal(node, in: mounted)
                mounted.window.layoutIfNeeded()
                if let refreshed = try NativeAccessibilityLookup.nodes(in: mounted.window).first(where: predicate),
                   nativeControlIsReachable(refreshed, in: mounted) { return refreshed }
            } else {
                // SwiftUI can omit a lazy scroll's AX marker as well as its
                // children. Locate the real native scroll without requiring
                // that missing marker, then re-query the same exact target.
                let scrolls = nativeControlScrolls(in: mounted)
                if !scrolls.isEmpty && presentedController(in: mounted.host) == nil && preservedCanvas == nil {
                    preservedCanvas = try compactCanvasState(in: mounted)
                }
                for scroll in scrolls {
                    let key = ObjectIdentifier(scroll)
                    var scan = nativeScans[key] ?? NativeScrollRevealState()
                    advanceNativeScroll(scroll, state: &scan)
                    nativeScans[key] = scan
                }
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let identifierPrefix = "identifier="
        let labelPrefix = "button label="
        await attachLookupScopeDiagnostic(in: mounted, description: description,
            targetIdentifier: description.hasPrefix(identifierPrefix) ? String(description.dropFirst(identifierPrefix.count)) : nil,
            targetLabel: description.hasPrefix(labelPrefix) ? String(description.dropFirst(labelPrefix.count)) : nil,
            matching: predicate)
        let lifecycle = "host=\(String(reflecting: type(of: mounted.host))) loaded=\(mounted.host.isViewLoaded) hostWindowMatches=\(mounted.host.viewIfLoaded?.window === mounted.window) isKey=\(mounted.window.isKeyWindow) hidden=\(mounted.window.isHidden) rootMatches=\(mounted.window.rootViewController === mounted.host) beingPresented=\(mounted.host.isBeingPresented) beingDismissed=\(mounted.host.isBeingDismissed) presented=\(String(describing: mounted.host.presentedViewController))"
        attach(await screenshot(mounted.window), name: "Missing pictographic surface control \(description)")
        XCTFail("Missing rendered control: \(description); \(lifecycle)")
        throw SurfaceFailure.missingControl
    }

    /// Runs only after a lookup has already failed. Preserve that failure;
    /// compare discovery scopes without returning a substitute control.
    private func attachLookupScopeDiagnostic(in mounted: Mounted, description: String,
        targetIdentifier: String?, targetLabel: String?,
        matching predicate: (NativeAccessibilityLookup.Node) -> Bool) async {
        let window = mounted.window
        let panel = presentedController(in: mounted.host)?.viewIfLoaded
        var scopes: [(String, UIView)] = [("window", window), ("host", mounted.host.view)]
        if let panel { scopes.append(("presented", panel)) }
        let scrolls = descendants(panel ?? mounted.host.view).compactMap { $0 as? UIScrollView }.filter { scroll in
            guard scroll.window === window else { return false }
            guard let canvas = mounted.canvas else { return true }
            return scroll !== canvas && !canvas.isDescendant(of: scroll) && !scroll.isDescendant(of: canvas)
        }
        for (index, scroll) in scrolls.prefix(4).enumerated() {
            scopes.append(("noncanvas-scroll-\(index)", scroll))
        }
        var lines = ["target=\(description)",
            "sceneBounds=\(String(describing: window.windowScene?.coordinateSpace.bounds)) "
                + "windowFrame=\(window.frame) windowBounds=\(window.bounds) hostFrame=\(mounted.host.view.frame) "
                + "hostBounds=\(mounted.host.view.bounds) hostWindowMatches=\(mounted.host.view.window === window) "
                + "key=\(window.isKeyWindow) hidden=\(window.isHidden)"]
        let probe = UIButton(type: .system)
        probe.frame = CGRect(x: 8, y: max(8, window.safeAreaInsets.top + 8), width: 44, height: 44)
        probe.setTitle("Native AX probe", for: .normal)
        probe.accessibilityIdentifier = "diagnostic-native-lookup-probe"
        probe.isAccessibilityElement = true

        @MainActor
        func capture(_ phase: String) -> Int? {
            var windowProbeCount: Int?
            for (name, root) in scopes {
                do {
                    var observation: NativeAccessibilityLookup.RootObservation?
                    let nodes = try NativeAccessibilityLookup.nodes(in: root, observeRoot: { observation = $0 })
                    let targets = nodes.filter { node in
                        if let targetIdentifier { return node.identifier == targetIdentifier }
                        if let targetLabel { return node.element.accessibilityLabel == targetLabel }
                        return false
                    }
                    let probeCount = nodes.filter { $0.element === probe }.count
                    if name == "window" { windowProbeCount = probeCount }
                    lines.append("phase=\(phase) scope=\(name) type=\(String(reflecting: type(of: root))) "
                        + "frame=\(root.convert(root.bounds, to: window)) nodeCount=\(nodes.count) "
                        + "rawTargetCount=\(targets.count) nativeProbeCount=\(probeCount) "
                        + "rootObservation=\(String(describing: observation))")
                    for target in targets.prefix(6) {
                        let frame = target.frame(in: window)
                        lines.append("target phase=\(phase) scope=\(name) "
                            + "type=\(String(reflecting: type(of: target.element))) id=\(target.identifier ?? "nil") "
                            + "label=\(target.element.accessibilityLabel ?? "nil") button=\(target.isButton) "
                            + "enabled=\(target.isEnabled) frame=\(frame) predicateAccepted=\(predicate(target)) "
                            + "insideWindow=\(window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame)) "
                            + "ownerWindowMatches=\(target.owner.window === window)")
                    }
                } catch {
                    lines.append("phase=\(phase) scope=\(name) traversalError=\(error)")
                }
            }
            return windowProbeCount
        }

        attach(await screenshot(window), name: "Lookup scope diagnostic before native probe \(description)")
        _ = capture("before-native-probe")
        window.addSubview(probe)
        defer { probe.removeFromSuperview() }
        let probeCount = capture("with-native-probe")
        let diagnostic = XCTAttachment(string: lines.joined(separator: "\n"))
        diagnostic.name = "Targeted accessibility scopes and scene geometry"
        diagnostic.lifetime = .keepAlways
        add(diagnostic)
        XCTAssertEqual(probeCount, 1, "The native UIKit positive control must be discoverable in its attached window")
    }

    private struct NativeScrollRevealState {
        var hasReset = false
        var horizontalDirection: CGFloat = 1
        var verticalDirection: CGFloat = 1
    }

    /// Only attached, visible native tool/Form scrollers. Exclude the document
    /// viewport, canvas, and every scroll ancestor/descendant of that canvas.
    private func nativeControlScrolls(in mounted: Mounted) -> [UIScrollView] {
        let scope = presentedController(in: mounted.host)?.viewIfLoaded ?? mounted.host.view!
        return descendants(scope).compactMap { $0 as? UIScrollView }.filter { scroll in
            guard scroll.window === mounted.window, scroll.isScrollEnabled,
                  !scroll.isHidden, scroll.alpha > 0, !scroll.bounds.isEmpty else { return false }
            if let canvas = mounted.canvas,
               scroll === canvas || canvas.isDescendant(of: scroll) || scroll.isDescendant(of: canvas) { return false }
            var ancestor = scroll.superview
            while let view = ancestor {
                if view.isHidden || view.alpha == 0 { return false }
                ancestor = view.superview
            }
            let viewport = compactControlsViewport(scroll, in: mounted)
            return !viewport.isEmpty && (scroll.contentSize.height > scroll.bounds.height + 1
                || scroll.contentSize.width > scroll.bounds.width + 1)
        }
    }

    /// One bounded sweep to each end; no retries, gesture substitution, or
    /// provider-policy change. Each next viewport is queried by the caller.
    private func advanceNativeScroll(_ scroll: UIScrollView, state: inout NativeScrollRevealState) {
        let minimum = CGPoint(x: -scroll.adjustedContentInset.left, y: -scroll.adjustedContentInset.top)
        let maximum = CGPoint(
            x: max(minimum.x, scroll.contentSize.width - scroll.bounds.width + scroll.adjustedContentInset.right),
            y: max(minimum.y, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom))
        if !state.hasReset {
            state.hasReset = true
            scroll.setContentOffset(minimum, animated: false)
            return
        }
        func next(_ current: CGFloat, minimum: CGFloat, maximum: CGFloat,
            step: CGFloat, direction: inout CGFloat) -> CGFloat {
            guard maximum > minimum + 1 else { direction = 0; return minimum }
            if direction > 0 && current >= maximum - 0.5 { direction = -1 }
            if direction < 0 && current <= minimum + 0.5 { direction = 0 }
            return min(maximum, max(minimum, current + step * direction))
        }
        let x = next(scroll.contentOffset.x, minimum: minimum.x, maximum: maximum.x,
            step: max(44, scroll.bounds.width * 0.3), direction: &state.horizontalDirection)
        let y = next(scroll.contentOffset.y, minimum: minimum.y, maximum: maximum.y,
            step: max(44, scroll.bounds.height * 0.3), direction: &state.verticalDirection)
        scroll.setContentOffset(CGPoint(x: x, y: y), animated: false)
    }

    private func nativeControlIsReachable(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted) -> Bool {
        let frame = node.frame(in: mounted.window)
        guard !frame.isEmpty, mounted.window.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame) else { return false }
        for scroll in nativeControlScrolls(in: mounted)
            where belongsToCompactControls(node, scroll: scroll, in: mounted) {
            guard compactControlsViewport(scroll, in: mounted).insetBy(dx: -0.5, dy: -0.5).contains(frame) else { return false }
        }
        return true
    }

    /// Resolve the actual bounded controls scroll, never the paper viewport or its PKCanvasView.
    private func compactControlsScroll(in mounted: Mounted) throws -> UIScrollView? {
        guard presentedController(in: mounted.host) == nil else { return nil }
        let markers = try NativeAccessibilityLookup.nodes(in: mounted.window)
            .filter { $0.identifier == "editor-compact-controls-scroll" }
        guard !markers.isEmpty else { return nil }
        var candidates: [ObjectIdentifier: UIScrollView] = [:]
        for marker in markers {
            var roots = [marker.owner]
            if let view = marker.element as? UIView { roots.append(view) }
            if let container = (marker.element as? UIAccessibilityElement)?.accessibilityContainer as? UIView {
                roots.append(container)
            }
            for root in roots {
                var views = [root] + descendants(root)
                var ancestor = root.superview
                while let view = ancestor { views.append(view); ancestor = view.superview }
                for scroll in views.compactMap({ $0 as? UIScrollView }) {
                    guard scroll.window === mounted.window else { continue }
                    if let canvas = mounted.canvas,
                       scroll === canvas || canvas.isDescendant(of: scroll) || scroll.isDescendant(of: canvas) { continue }
                    let frame = scroll.convert(scroll.bounds, to: mounted.window)
                    let expected = marker.frame(in: mounted.window)
                    guard abs(frame.minX - expected.minX) <= 1, abs(frame.minY - expected.minY) <= 1,
                          abs(frame.width - expected.width) <= 1, abs(frame.height - expected.height) <= 1 else { continue }
                    candidates[ObjectIdentifier(scroll)] = scroll
                }
            }
        }
        guard candidates.count == 1, let scroll = candidates.values.first else {
            let details = markers.map { "marker owner=\(type(of: $0.owner)) frame=\($0.frame(in: mounted.window))" }
                + candidates.values.map { "native=\(type(of: $0)) frame=\($0.convert($0.bounds, to: mounted.window)) content=\($0.contentSize)" }
            let attachment = XCTAttachment(string: details.joined(separator: "\n"))
            attachment.name = "Compact controls native scroll resolution"; attachment.lifetime = .keepAlways; add(attachment)
            XCTFail("Exactly one native UIScrollView must match editor-compact-controls-scroll; found \(candidates.count)")
            throw SurfaceFailure.missingControl
        }
        XCTAssertTrue(scroll.isScrollEnabled, "The bounded tool region must support normal scrolling")
        XCTAssertGreaterThan(scroll.bounds.height, 44)
        return scroll
    }

    private func compactControlsViewport(_ scroll: UIScrollView, in mounted: Mounted) -> CGRect {
        var viewport = scroll.convert(scroll.bounds, to: mounted.window).intersection(mounted.window.bounds)
        var ancestor = scroll.superview
        while let view = ancestor {
            if view.clipsToBounds { viewport = viewport.intersection(view.convert(view.bounds, to: mounted.window)) }
            ancestor = view.superview
        }
        return viewport
    }

    private func belongsToCompactControls(_ node: NativeAccessibilityLookup.Node,
        scroll: UIScrollView, in mounted: Mounted) -> Bool {
        if node.owner === scroll || node.owner.isDescendant(of: scroll) { return true }
        return (try? NativeAccessibilityLookup.nodes(in: scroll).contains {
            if $0.element === node.element { return true }
            if let identifier = node.identifier { return $0.identifier == identifier }
            return $0.element.accessibilityLabel == node.element.accessibilityLabel && $0.isButton == node.isButton
                && $0.frame(in: mounted.window) == node.frame(in: mounted.window)
        }) == true
    }

    private func compactPreservationState(in mounted: Mounted) throws -> CompactCanvasState? {
        guard try compactControlsScroll(in: mounted) != nil else { return nil }
        return try compactCanvasState(in: mounted)
    }

    /// Normalize only the user's control-scroll translation; sizes and layout positions remain strict.
    private func stableControlFrame(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted) throws -> CGRect {
        let frame = node.frame(in: mounted.window)
        guard let scroll = try compactControlsScroll(in: mounted),
              belongsToCompactControls(node, scroll: scroll, in: mounted) else { return frame }
        return frame.offsetBy(dx: 0, dy: scroll.contentOffset.y)
    }

    private struct CompactCanvasState {
        let chart: Chart
        let canvas: LeadSheetCanvasUIKitView
        let viewport: LeadSheetDocumentViewport
        let canvasFrame: CGRect
        let viewportFrame: CGRect
        let contentOffset: CGPoint
        let zoomScale: CGFloat
    }

    private func compactCanvasState(in mounted: Mounted) throws -> CompactCanvasState {
        let canvases = descendants(mounted.host.view).compactMap { $0 as? LeadSheetCanvasUIKitView }
        XCTAssertEqual(canvases.count, 1, "The editor must retain one structural canvas")
        let canvas = try XCTUnwrap(canvases.first)
        var view: UIView? = canvas
        var viewport: LeadSheetDocumentViewport?
        while let current = view {
            if let candidate = current as? LeadSheetDocumentViewport { viewport = candidate; break }
            view = current.superview
        }
        let actualViewport = try XCTUnwrap(viewport)
        return .init(chart: mounted.binding.wrappedValue, canvas: canvas, viewport: actualViewport,
            canvasFrame: canvas.convert(canvas.bounds, to: mounted.window),
            viewportFrame: actualViewport.convert(actualViewport.bounds, to: mounted.window),
            contentOffset: actualViewport.contentOffset, zoomScale: actualViewport.zoomScale)
    }

    private func assertCompactCanvasUnchanged(_ original: CompactCanvasState, in mounted: Mounted,
        file: StaticString = #filePath, line: UInt = #line) {
        guard let current = try? compactCanvasState(in: mounted) else {
            XCTFail("The canvas and document viewport must remain mounted", file: file, line: line); return
        }
        XCTAssertTrue(current.canvas === original.canvas, file: file, line: line)
        XCTAssertTrue(current.viewport === original.viewport, file: file, line: line)
        for (actual, expected) in [(current.canvasFrame, original.canvasFrame), (current.viewportFrame, original.viewportFrame)] {
            XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.5, file: file, line: line)
            XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.5, file: file, line: line)
            XCTAssertEqual(actual.width, expected.width, accuracy: 0.5, file: file, line: line)
            XCTAssertEqual(actual.height, expected.height, accuracy: 0.5, file: file, line: line)
        }
        XCTAssertEqual(current.contentOffset.x, original.contentOffset.x, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(current.contentOffset.y, original.contentOffset.y, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(current.zoomScale, original.zoomScale, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(current.chart, original.chart, "Tool scrolling cannot change saved chart content", file: file, line: line)
    }

    private func menuRow(_ identifier: String, in mounted: Mounted) async throws -> NativeAccessibilityLookup.Node {
        let action = try await node(identifier: identifier, in: mounted)
        if let panel = presentedController(in: mounted.host)?.view {
            for scroll in descendants(panel).compactMap({ $0 as? UIScrollView })
                where scroll.contentSize.height > scroll.bounds.height {
                scroll.scrollRectToVisible(mounted.window.convert(action.frame(in: mounted.window), to: scroll)
                    .insetBy(dx: 0, dy: -4), animated: false)
            }
        }
        mounted.window.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 20_000_000)
        let refreshed = try await node(identifier: identifier, in: mounted)
        assertBox(refreshed, in: mounted)
        return refreshed
    }

    private func reveal(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted) {
        let frame = node.frame(in: mounted.window)
        for scroll in nativeControlScrolls(in: mounted).reversed() {
            let viewport = compactControlsViewport(scroll, in: mounted)
            guard !viewport.contains(frame) else { continue }
            let horizontal = scroll.contentSize.width > scroll.bounds.width + 1
            let vertical = scroll.contentSize.height > scroll.bounds.height + 1
            let sameRow = frame.maxY > viewport.minY && frame.minY < viewport.maxY
            let sameColumn = frame.maxX > viewport.minX && frame.minX < viewport.maxX
            if (horizontal && sameRow) || (vertical && sameColumn) {
                scroll.scrollRectToVisible(mounted.window.convert(frame, to: scroll).insetBy(dx: -2, dy: -2), animated: false)
            }
        }
    }

    private func activate(_ node: NativeAccessibilityLookup.Node) async throws {
        XCTAssertTrue(node.isButton); XCTAssertTrue(node.isEnabled)
        if let button = node.element as? UIButton { button.sendActions(for: .touchUpInside) }
        else { XCTAssertTrue(node.element.accessibilityActivate()) }
        if let window = (node.owner as? UIWindow) ?? node.owner.window { await settleDisplay(window) }
    }

    private func assertBox(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(node.isButton, file: file, line: line)
        let frame = node.frame(in: mounted.window)
        XCTAssertGreaterThanOrEqual(frame.width, 43.9, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height, 43.9, file: file, line: line)
        XCTAssertTrue(mounted.window.bounds.insetBy(dx: -1, dy: -1).contains(frame),
            "Action is outside the reachable window: \(node.identifier ?? node.element.accessibilityLabel ?? "unknown") \(frame)", file: file, line: line)
        do {
            if let scroll = try compactControlsScroll(in: mounted), belongsToCompactControls(node, scroll: scroll, in: mounted) {
                let viewport = compactControlsViewport(scroll, in: mounted)
                XCTAssertTrue(viewport.insetBy(dx: -0.5, dy: -0.5).contains(frame),
                    "The complete action must be inside the clipped tools viewport: \(node.element.accessibilityLabel ?? "unknown") frame=\(frame) viewport=\(viewport)", file: file, line: line)
            }
        } catch { XCTFail("The compact controls scroll must resolve uniquely", file: file, line: line) }
        for point in [CGPoint(x: frame.minX + 3, y: frame.minY + 3), CGPoint(x: frame.maxX - 3, y: frame.maxY - 3),
                      CGPoint(x: frame.midX, y: frame.midY)] {
            XCTAssertNotNil(mounted.window.hitTest(point, with: nil), file: file, line: line)
        }
    }

    private func wait(_ mounted: Mounted, until condition: () -> Bool) async throws {
        for _ in 0..<80 {
            mounted.window.layoutIfNeeded()
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        attach(await screenshot(mounted.window), name: "Pictographic surface did not settle")
        throw SurfaceFailure.didNotSettle
    }

    private func descendants(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    private func viewChain(from start: UIView?) -> [UIView] {
        var result: [UIView] = []
        var current = start
        while let view = current, result.count < 12 {
            result.append(view); current = view.superview
        }
        return result
    }

    private func viewDetails(_ views: [UIView], in window: UIWindow) -> String {
        views.map { view in
            "\(String(reflecting: type(of: view))) control=\(view is UIControl) id=\(view.accessibilityIdentifier ?? "nil") frame=\(view.convert(view.bounds, to: window))"
        }.joined(separator: " -> ")
    }

    private func presentedController(in controller: UIViewController?) -> UIViewController? {
        guard let controller else { return nil }
        if let presented = controller.presentedViewController { return presentedController(in: presented) ?? presented }
        return controller.children.compactMap { presentedController(in: $0) }.last
    }

    private func screenshot(_ window: UIWindow) async -> UIImage {
        await settleDisplay(window)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func settleDisplay(_ window: UIWindow) async {
        // Editor mode controls animate for 160ms. Accessibility discovery can
        // precede the presentation-layer paint; wait outside the app's flow.
        await Task.yield()
        window.layoutIfNeeded()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 220_000_000)
        window.layoutIfNeeded()
        window.layer.displayIfNeeded()
    }

    private func crop(_ image: UIImage, to frame: CGRect) throws -> UIImage {
        let bounds = CGRect(origin: .zero, size: image.size)
        let region = frame.integral.intersection(bounds)
        return UIImage(cgImage: try XCTUnwrap(image.cgImage?.cropping(to: region)))
    }

    private func pixels(_ image: UIImage) throws -> [UInt8] {
        let cgImage = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cgImage.width, height: cgImage.height,
                bitsPerComponent: 8, bytesPerRow: cgImage.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
            return true
        }
        XCTAssertTrue(drawn)
        return bytes
    }

    private func darkCount(_ bytes: [UInt8]) -> Int {
        var count = 0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = bytes[index + 3]
            let red = Int(bytes[index])
            let green = Int(bytes[index + 1])
            let blue = Int(bytes[index + 2])
            if alpha > 40 && red + green + blue < 600 { count += 1 }
        }
        return count
    }

    private func captionInkCount(_ bytes: [UInt8]) -> Int {
        var count = 0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let total = Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])
            if bytes[index + 3] > 40 && total < 690 { count += 1 }
        }
        return count
    }

    private func assertBottomCaptionPaint(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted,
        image: UIImage, textSize: DynamicTypeSize, context: String = "",
        file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = node.frame(in: mounted.window)
        let label = node.element.accessibilityLabel ?? "unknown"
        let caption = try XCTUnwrap(EditorActionPictograph.resolve(title: label)?.hybridCaption,
            "A caption proof requires the actual action's caption", file: file, line: line)
        let captionSize = fullCaptionSize(caption, width: frame.width - 16, textSize: textSize)
        // The complete caption is centered 14pt below the face's center:
        // half of the 26pt picture plus half of its 2pt gap. Use its real
        // wrapped height, not a fixed strip that can land between lines.
        let requestedBand = CGRect(x: frame.minX + 8,
            y: frame.midY + 14 - captionSize.height / 2,
            width: frame.width - 16, height: captionSize.height)
        let captionFits = frame.insetBy(dx: 7.5, dy: 3.5).contains(requestedBand)
        let band = requestedBand.intersection(frame)
        let bandImage = try crop(image, to: band)
        let bytes = try pixels(bandImage)
        let selected = node.element.accessibilityTraits.contains(.selected)
        let foregroundCount: Int
        var negativeControl: (image: UIImage, frame: CGRect, foreground: Int)?
        if selected {
            // Small white glyphs can be mostly antialiasing rather than
            // opaque white. Compare their contrast with the actual blue
            // background on each row instead of requiring RGB > 230.
            foregroundCount = selectedCaptionPixelCount(bytes, width: Int(bandImage.size.width))
            // The caption can legitimately reach the leading edge of its
            // content band. Sample wholly inside the button's 8pt horizontal
            // padding, at the same height and away from rounded corners.
            let blankFrame = CGRect(x: frame.minX + 4, y: frame.midY + 6, width: 3, height: 16)
            let blank = try crop(image, to: blankFrame)
            negativeControl = (blank, blankFrame,
                selectedCaptionPixelCount(try pixels(blank), width: Int(blank.size.width)))
        } else {
            foregroundCount = captionInkCount(bytes)
        }
        let negativeFailed = negativeControl.map { $0.foreground != 0 } ?? false
        if !captionFits || foregroundCount <= 20 || negativeFailed {
            attach(image, name: "Caption paint failure \(label)")
            attach(bandImage, name: "Caption band \(label)")
            if let negativeControl {
                attach(negativeControl.image, name: "Blank padding control \(label)")
            }
            let diagnostic = XCTAttachment(string: "\(context)\ncontrol=\(frame) caption=\(caption) textSize=\(textSize) measuredCaption=\(captionSize) requestedCaptionBand=\(requestedBand) visibleCaptionBand=\(band) captionFits=\(captionFits) selected=\(selected) foreground=\(foregroundCount) negativeFrame=\(String(describing: negativeControl?.frame)) negativeForeground=\(String(describing: negativeControl?.foreground))")
            diagnostic.name = "Caption paint geometry \(label)"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
        }
        XCTAssertTrue(captionFits, "The complete caption must fit inside the clipped action face: \(label)",
            file: file, line: line)
        if let negativeControl {
            XCTAssertEqual(negativeControl.foreground, 0,
                "The blank blue padding must not be mistaken for caption strokes", file: file, line: line)
        }
        XCTAssertGreaterThan(foregroundCount, 20,
            "The actual action must paint its caption below the picture: \(node.element.accessibilityLabel ?? "unknown")",
            file: file, line: line)
    }

    private func assertFullEndRepeatCaptionFits(_ node: NativeAccessibilityLookup.Node,
        textSize: DynamicTypeSize, in mounted: Mounted,
        file: StaticString = #filePath, line: UInt = #line) {
        let frame = node.frame(in: mounted.window)
        let fullCaption = fullCaptionSize("End Repeat", width: frame.width - 16, textSize: textSize)
        XCTAssertGreaterThan(fullCaption.height, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height + 0.5, 26 + 2 + fullCaption.height + 8,
            "The complete End Repeat caption must fit within the action's clipped face at \(textSize)",
            file: file, line: line)
    }

    private func fullCaptionSize(_ caption: String, width: CGFloat, textSize: DynamicTypeSize) -> CGSize {
        let captionWidth = max(1, width)
        // Match the actual caption's font and finite width, while measuring
        // all its words independently of a button's clipping or line limit.
        let reference = UIHostingController(rootView:
            Text(caption)
                .font(.caption2.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: captionWidth)
                .environment(\.dynamicTypeSize, textSize))
        return reference.sizeThatFits(in: CGSize(width: captionWidth, height: 10_000))
    }

    private func selectedCaptionPixelCount(_ bytes: [UInt8], width: Int) -> Int {
        guard width > 0 else { return 0 }
        var count = 0
        let rowBytes = width * 4
        for rowStart in stride(from: 0, to: bytes.count, by: rowBytes) {
            let edgeWidth = min(3, width)
            let edgeIndices = (0..<edgeWidth).flatMap { offset in
                [rowStart + offset * 4, rowStart + (width - 1 - offset) * 4]
            }
            let background = (0..<3).map { channel in
                let values = edgeIndices.map { Int(bytes[$0 + channel]) }.sorted()
                return values[values.count / 2]
            }
            for index in stride(from: rowStart, to: rowStart + rowBytes, by: 4) {
                if bytes[index + 3] > 40,
                   Int(bytes[index]) > background[0] + 40,
                   Int(bytes[index + 1]) > background[1] + 40,
                   Int(bytes[index + 2]) >= background[2] - 2 {
                    count += 1
                }
            }
        }
        return count
    }

    private func assertWordPaint(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted,
        image: UIImage, textStart: CGFloat = 72, file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = node.frame(in: mounted.window)
        let region = CGRect(x: frame.minX + textStart, y: frame.minY + 8,
            width: max(1, frame.width - textStart - 24), height: max(1, frame.height - 16))
        XCTAssertGreaterThan(captionInkCount(try pixels(crop(image, to: region))), 12,
            "Words must be visibly painted beyond the small icon, not only supplied to accessibility: \(node.element.accessibilityLabel ?? "unknown")",
            file: file, line: line)
    }

    private func writingCommandNodes(manual: Bool, in mounted: Mounted) async throws -> [NativeAccessibilityLookup.Node] {
        var result: [NativeAccessibilityLookup.Node] = []
        for label in ["Write", "Erase", "Clear Draft Ink", "Done"] {
            result.append(try await button(label: label, in: mounted))
        }
        result.append(try await button(label: "Rendering: \(manual ? "Manual" : "Automatic")", in: mounted))
        if manual { result.append(try await button(label: "Render Chords", in: mounted)) }
        return result
    }

    private func assertWritingCommandCenter(_ commands: [NativeAccessibilityLookup.Node], viewport: CGRect,
        in mounted: Mounted, context: String, file: StaticString = #filePath, line: UInt = #line) {
        let frames = commands.map { $0.frame(in: mounted.window) }
        var union = frames.reduce(CGRect.null) { $0.union($1) }
        // Write/Erase are semantic 44pt buttons inside InkToolModeTab's
        // visible segmented-control face, which has 4pt outer padding.
        // Include that actual chrome in the command group's footprint.
        let inkFrames = commands.filter {
            ["Write", "Erase"].contains($0.element.accessibilityLabel ?? "")
        }.map { $0.frame(in: mounted.window) }
        if !inkFrames.isEmpty {
            let inkChrome = inkFrames.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -4, dy: -4)
            union = union.union(inkChrome)
        }
        if abs(union.midX - viewport.midX) > 1 {
            let details = commands.map {
                "\($0.element.accessibilityLabel ?? $0.identifier ?? "unknown"): \($0.frame(in: mounted.window))"
            }.joined(separator: "\n")
            let diagnostic = XCTAttachment(string: "\(context)\nviewport: \(viewport)\ncommand union: \(union)\n\(details)")
            diagnostic.name = "Writing toolbar exact-centering diagnostic"
            diagnostic.lifetime = .keepAlways
            add(diagnostic)
        }
        XCTAssertEqual(union.midX, viewport.midX, accuracy: 1,
            "The visible command group must be centered over the chart column: \(context)", file: file, line: line)
    }

    private func assertQuickRepeatWords(_ node: NativeAccessibilityLookup.Node, in mounted: Mounted,
        image: UIImage, file: StaticString = #filePath, line: UInt = #line) throws {
        let frame = node.frame(in: mounted.window)
        let wordRegion = CGRect(x: frame.minX + 50, y: frame.minY + 4,
            width: max(1, frame.width - 58), height: frame.height - 8)
        let bytes = try pixels(crop(image, to: wordRegion))
        var foregroundCount = 0
        let selected = node.element.accessibilityTraits.contains(.selected)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            let red = Int(bytes[index]), green = Int(bytes[index + 1]), blue = Int(bytes[index + 2])
            let isForeground = selected ? (red > 230 && green > 230 && blue > 230) : (red + green + blue < 690)
            if bytes[index + 3] > 40 && isForeground { foregroundCount += 1 }
        }
        XCTAssertGreaterThan(foregroundCount, 15,
            "The repeat action name must paint beside the picture, not only be an accessibility label", file: file, line: line)
    }

    private func assertStableQuickBox(_ frame: CGRect, comparedWith initial: CGRect,
        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(frame.minX, initial.minX, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(frame.width, initial.width, accuracy: 0.5, file: file, line: line)
        XCTAssertEqual(frame.height, initial.height, accuracy: 0.5, file: file, line: line)
    }

    private func hasClosedMeasureEnclosure(_ image: UIImage) throws -> Bool {
        let width = 64, height = 40
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        let normalized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        let bytes = try pixels(normalized)
        func isInk(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, x < width, y >= 0, y < height else { return false }
            let index = (y * width + x) * 4
            let total = Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])
            return bytes[index + 3] > 40 && total < 600
        }
        var runs: [(x: Int, first: Int, last: Int)] = []
        for x in 0..<width {
            var y = 0
            while y < height {
                if !isInk(x, y) { y += 1; continue }
                let first = y
                while y < height && isInk(x, y) { y += 1 }
                if y - first >= 7 { runs.append((x, first, y - 1)) }
            }
        }
        func connectedRow(near y: Int, from firstX: Int, to lastX: Int) -> Bool {
            for row in (y - 1)...(y + 1) {
                var painted = 0
                for x in firstX...lastX where isInk(x, row) { painted += 1 }
                if Double(painted) / Double(lastX - firstX + 1) > 0.86 { return true }
            }
            return false
        }
        for (index, left) in runs.enumerated() {
            for right in runs.dropFirst(index + 1) {
                guard right.x - left.x >= 20,
                    abs(right.first - left.first) <= 2, abs(right.last - left.last) <= 2 else { continue }
                let top = (left.first + right.first) / 2
                let bottom = (left.last + right.last) / 2
                if connectedRow(near: top, from: left.x, to: right.x)
                    && connectedRow(near: bottom, from: left.x, to: right.x) { return true }
            }
        }
        return false
    }

    private func attach(_ image: UIImage, name: String) {
        let attachment = XCTAttachment(image: image); attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }

    private enum SurfaceFailure: Error { case missingControl, didNotSettle }

    @MainActor
    private final class Mounted {
        let window: UIWindow
        let host: UIViewController
        let previous: UIWindow?
        var binding: Binding<Chart> = .constant(.draft(title: "Unused"))
        var canvas: LeadSheetCanvasUIKitView?
        private var isClosed = false
        init(window: UIWindow, host: UIViewController, previous: UIWindow?) {
            self.window = window; self.host = host; self.previous = previous
        }
        func close() async {
            guard !isClosed else { return }
            isClosed = true
            if host.presentedViewController != nil {
                await withCheckedContinuation { continuation in
                    host.dismiss(animated: false) { continuation.resume() }
                }
            }
            window.endEditing(true)
            await Task.yield()
            window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible()
        }
    }
}

@MainActor
private final class PictographicSurfaceHostingController<Content: View>: UIHostingController<Content> {
    private(set) var hasAppeared = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); hasAppeared = true }
}

@MainActor
private struct ValueReferenceSurface: View {
    let values: [String]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                HStack(spacing: 0) {
                    EditorPictographLabel(title: value, preservesValue: true)
                        .frame(width: 200, height: 44)
                        .accessibilityIdentifier("pictograph-data-\(index)")
                    Text(value).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .frame(width: 200, height: 44)
                        .accessibilityIdentifier("pictograph-reference-\(index)")
                }
            }
        }
        .font(.system(size: 14)).foregroundStyle(Color.black).background(Color.white)
        .frame(width: 400)
    }
}

@MainActor
private struct HybridCaptionReferenceSurface: View {
    static let entries: [(String, EditorActionPictograph)] = [
        ("Add bar after", .addMeasureAfter), ("Add Inside Repeat", .addInsideRepeat),
        ("Add After Repeat", .addAfterRepeat), ("Add bar stack", .addMultipleMeasures),
        ("Add opening bar", .addMeasureAtBeginning), ("Add double bar", .addDoubleBarline),
        ("Delete Measure", .deleteMeasure)
    ]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.entries.indices, id: \.self) { index in
                HStack(spacing: 0) {
                    EditorPictographLabel(title: Self.entries[index].0, pictograph: Self.entries[index].1,
                        showsCaption: true, caption: Self.entries[index].0)
                        .frame(width: 200, height: 64, alignment: .top)
                        .accessibilityIdentifier("hybrid-caption-\(index)")
                    EditorPictographLabel(title: Self.entries[index].0, pictograph: Self.entries[index].1)
                        .frame(width: 200, height: 64, alignment: .top)
                        .accessibilityIdentifier("hybrid-icon-\(index)")
                }
            }
        }
        .environment(\.dynamicTypeSize, .large)
        .foregroundStyle(Color.black).background(Color.white).frame(width: 400)
    }
}

@MainActor
private final class PictographicSurfaceTap: UITapGestureRecognizer {
    let point: CGPoint
    let coordinateView: UIView
    init(point: CGPoint, view: UIView) { self.point = point; coordinateView = view; super.init(target: nil, action: nil) }
    override var state: UIGestureRecognizer.State { get { .ended } set {} }
    override func location(in view: UIView?) -> CGPoint { coordinateView.convert(point, to: view) }
}
#endif
