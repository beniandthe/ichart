# Pen Settings

From the library, open **Settings → Pen Settings**. **Free Ink → Pen Settings** opens the same controls. **Done** saves the pen on this device for Simple Chord Sheet and Rhythm Section Sheet. **Cancel** discards the changes. Practice marks never enter the chart.

| Where you write | What changes |
| --- | --- |
| Free Ink | The pen, width and effects apply to new strokes in both chart styles. Earlier ink keeps its saved appearance. |
| Handwritten Header | Use the standard header pen. Saved handwriting stays intact. |
| Write & Render, Automatic or Manual | Write and erase on the original PencilKit drawing. Free Ink preferences do not affect how chords look, how the reader interprets them or what ink is archived. |
| Scribble in text fields | The iPad handles handwriting in supported fields. Existing keyboard-only fields stay keyboard-only. |

## Choose a starting point

Draw a plus sign on the practice staff. Switch pens without changing width. **Monoline** keeps an even line, **Chart Pen** has a round stroke that gets finer with speed, and **Fountain Pen** makes a broad vertical stroke and a fine cross stroke. Width sets the starting size. Direction, speed and pressure can change the thickness as you write.

Write a short phrase and a long curve on the practice staff. Open **Line presets** and compare the same marks with **Natural** (no path correction), **Small writing** (35% StreamLine) and **Long lines** (65% Stabilization). These replace line correction settings and leave the pen, width, pressure and taper alone. Adjust any path slider to fine-tune the result. **Custom** appears if your combination differs from the presets.

## What to try on iPad

Start with Monoline and set the effects to Off. Rest your hand alongside the panel and try a downward swipe. The panel should stay open until you choose Done or Cancel. Draw directly on the practice staff. Change one slider, then tap **Show Original** and **Show Preview** to compare the same strokes. Drawing resumes in the preview. Clear Pad removes practice strokes only. Try writing a small chord and crossing a sharp at your usual pace. The suggested percentages below are starting points for iChart.

| Control | Try | What to look for |
| --- | --- | --- |
| Stabilization | Trace the same long curved cue slowly and quickly at 0%, 50% and 100%. | Moving right should straighten broad bends without adding ripples. Check an arch and an S curve. Check that the tip stays under the Pencil at lift. |
| StreamLine | Write small words and loops slowly at 30%, then 80%. | Smaller shakes soften without relying on speed. |
| Motion Filtering | Draw a slow hairpin with one sudden sideways bump. Try 60%. | The bump should shrink even during slow movement. |
| Expression | Repeat with Motion Filtering on and compare minimum to maximum Expression. | More of your curves come through. Filtering must be active. Stronger filtering limits this effect. |
| Smoothing | With the other controls off, draw a wavy slur at 30% and 100%. | Watch the line settle while drawing, including slow bends. On a fast pass with full Stabilization, there may be little left to smooth. |
| Pressure Sensitivity | Choose Chart Pen or Fountain Pen. Alternate light and firm strokes. | Higher amounts increase the contrast in thickness on pressure-sensitive devices. At Off the pen keeps its usual pressure response. A light stroke should stay visible at minimum width. |
| Pressure Smoothing | Use Chart Pen or Fountain Pen and vary pressure abruptly, then gradually. | Abrupt thickness changes soften while writing and in the finished ink. Monoline has no pressure adjustment. |
| Start Taper and End Taper | Draw a sustained line, a dot and a short tick. Increase one end, then the other. | Only the chosen ends of the long stroke narrow while you draw. Tiny marks keep their weight. |

In each chart style, check repeated fast strokes, an accent, a fermata and existing writing while starting a new stroke. Check erasing, undo, switching tools, scrolling, saving, reopening and exporting to PDF. Compare pen width and position. The temporary guide estimates line weight from the selected pen, width and [available pressure](https://developer.apple.com/documentation/uikit/uitouch/force). Look for a change of weight or flicker when the visible tip becomes the saved stroke.

## What belongs on a chart

The [Procreate Brush Studio handbook](https://help.procreate.com/procreate/handbook/5.4/brushes/brush-studio-settings) describes the controls below. The iChart implementation is independent. No brush files, textures or proprietary numerical curves are used.

| Brush Studio area | Purpose and iChart decision |
| --- | --- |
| Stroke Path | Spacing controls gaps between brush stamps. Jitter scatters them and falloff fades a mark. Keep the chart line continuous and the input sample rate independent. |
| Stabilization | Separate small-scale steadiness, broad curve straightening and sudden bump reduction. Give the writer control of how much personality survives filtering. |
| Taper | Shape the start and finish of longer marks. Use independent width reductions. Keep tip length automatic and preserve short marks. |
| Shape and Grain | Textured stamps, rotation, scatter and simulated paper can break the outline of a small note. Keep the stroke edges solid. |
| Rendering and Wet Mix | Pigment buildup and blending are useful for painting. Keep overlapping writing legible with the existing black ink and eraser. |
| Color Dynamics and Dynamics | Color drift, speed-based fading and random widths compete with consistent musical cues. Let Chart Pen narrow slightly on fast strokes while keeping the ink opaque. |
| Apple Pencil | Keep the native pen's pressure, tilt and supported attributes. Adjust pressure response and smooth abrupt width changes independently from position. Custom pressure curves, tilt mapping and barrel-roll controls would require separate calibration. |
| Properties | Keep the selected pen and shared width range. Changing pen preserves the selected width. |
| Materials | Surface and lighting properties serve 3D painting. They have no counterpart in a flat score. |
| Preview and About this Brush | Let the user test on an actual staff. Brush authoring, attribution and distribution are outside the chart workflow. |

The [brush libraries](https://help.procreate.com/procreate/handbook/brushes/brush-library) range from textured graphite to precise pens and expressive ink. Chart Pen, Monoline and Fountain Pen already cover the most useful writing behaviors. [Paint, Smudge and Erase](https://help.procreate.com/procreate/handbook/brushes/paint-smudge-erase) also describes per-brush size memories. Keep the existing single width and eraser for now. Revisit presets if users regularly alternate between two sizes.

[Global pressure and smoothing](https://help.procreate.com/procreate/handbook/actions/actions-preferences) can support writers across brushes. iChart keeps these preferences in Free Ink and its practice staff. [Draw and hold](https://help.procreate.com/procreate/handbook/interface-gestures/gestures) can turn handwriting into geometry, so this update leaves existing articulation gestures alone.

## Check Build 262 on iPad

1. Draw a plus sign, several small letters and one long sweep. Compare all three pens at the same width on the practice staff, then in Free Ink. Check the same marks after saving, reopening and exporting a PDF in each chart style.
2. Draw a smooth S and an arch with Natural. Move Stabilization from Off to 50%, 75% and 100% on the same practice ink. Look for flatter bends without new waves. Repeat at different speeds, including a slow loop.
3. In both chart styles, write alternating chords and short barlines in Automatic. Begin the next chord while the previous one is ready to render. Verify that its first stroke stays visible, old ink clears, and the row finishes without a touch-up. Try Manual Render with Preview and confirm only rendered source clears.

## Build 261 checks

1. Set Fountain Pen to the minimum line width. Try very light strokes and small dots with Pressure Sensitivity off and then at full strength. Check the practice staff and Free Ink in both chart styles. The strokes should remain visible after you lift, start a new mark, save, reopen and export.
2. With other effects off, draw one slightly shaky line on the practice staff. Compare the same line at 0%, 50%, 75% and 100% Stabilization. Check a small loop and a sharp corner too.
3. Leave the Free Ink settings at an obvious extreme. Switch to Handwritten Header and then Write & Render. Both should use their standard pens. Write a line of chords and short barlines at normal speed in Automatic, then try Manual. Check for a clean handoff to notation with no leftover outline. Verify that unrendered ink remains and that switching back to Free Ink restores the chosen pen.

## Historical comparisons

The earlier builds below used different pen scopes. The table above describes current behavior.

### Build 257 compared with Build 256

The [earlier review](free-ink-pen-review.md) explains the original problems. The same 550 synthetic PencilKit cases ran on both versions. Each case uses one of five marks, two time scales, eleven control combinations and five strengths. The measurements below use finished control points. They tell us how the path changed, without measuring real Pencil latency or pressure feel.

| Test | Build 256 | Build 257 |
| --- | --- | --- |
| Largest extra peak beside a 5 pt spike at full Motion Filtering | 2.661 pt | 0.000 pt |
| Fine shake with full Stabilization as Motion Filtering goes from 75% to 100% | 0.004 to 0.307 pt | 0.006 to 0.006 pt |
| Long fast wave with full Stabilization as finishing Smoothing goes from Off to 100% | 0.110 to 0.213 pt | 0.110 to 0.110 pt |
| Fine shake at full Motion Filtering alone | 0.304 pt | 0.558 pt |
| Fine shake at half StreamLine alone | 0.508 pt | 0.357 pt |

Shake and wave rows use root mean square distance from the centerline across the middle 81 of 121 samples. Motion Filtering now preserves more continuous movement. Use StreamLine to reduce repeated fine shake and Motion Filtering to catch a stray bump.

### Build 259 verification

1. On the practice staff, try a short chord with a sharp, a small loop, a slash and a dot. Compare Natural and Small writing using the same marks, then write again at normal speed. For a long fast barline try Long lines. Choose Done.
2. Repeat in Automatic and Manual Write & Render on each sheet style. Check that the line follows the tip, has no second outline on lift, and clears only the strokes that were rendered. Erase shows the original capture.
3. Try Free Ink and a handwritten header with the same pen. Draw slowly and quickly, change zoom, save, reopen and export. Existing strokes must keep their appearance.
4. A successful read always wins. If an eligible chord still has no candidate, the offline reader may check a copy with line correction. A result from that copy needs review. Width, pressure and taper alone do not change recognition. Check that a failed retry leaves the usual correction flow and source ink available.

The live guide holds the Pencil samples while the matching stroke arrives. A match uses the same path and widths for its finished appearance. If the native stroke cannot be matched safely, the normal PencilKit path supplies the input instead. The practice staff and Write & Render both capture with the reference pen. Only the draft overlay is styled in Write & Render. Recognition consumes the original visible fragments and archives the original drawing.

On one repeatable fine-shake line, Small writing reduced the root mean square deviation from 0.705 to 0.312 points. Replay tests compared the same contact in practice and Write & Render for all three pens. Separate checks compared live and final stroke samples at two zoom levels.

The offline reader chose the correct first answer on 13 of 21 synthetic root letters both before and after line correction. In a separate comparison using Small writing on 18 regression chords with four shake levels each, replacing original strokes with corrected ones would have fixed two first answers and spoiled one (64 of 72 correct before, 65 after). All 93 original inputs had candidates, so the actual retry did not run in this comparison. Separate tests exercise the review restriction. These samples cannot establish an accuracy gain for users. Actual writing comfort, lag and recognition accuracy need a physical Pencil comparison.

### Build 260 continuous writing check

Use a disposable chart in each style. Compare Natural and Small writing at the same zoom.

1. In Automatic, write a row of chords and short barlines at normal speed. Start each next mark immediately. Watch the previous mark at Pencil lift and at the next touch. It should stay visible until replaced by notation. Check the last mark after a brief pause.
2. Leave one unread mark near the start. Continue across another row. Earlier completed chords should appear between strokes. The newer strokes and the unread mark should stay put. Compare the first and last row for any growing delay.
3. Add an accidental or extension close to a root. Check that iChart leaves enough time for the rest of the chord. Erase a stroke and redraw it. Check for an extra outline, missing dots, or erased strokes returning.
4. Switch to Manual Render with Preview. Verify that new ink waits for the render action. Save, reopen and check the retained drafts and original ink of rendered chords.

The Simulator can exercise the real editor with injected strokes, including callbacks before or after lift. Only a physical Apple Pencil test can establish how fast the ink feels or whether a display frame goes blank on the iPad.

### Local evidence for Build 260

- The final iPad Air Simulator run on iPadOS 27.2 passed 432 of 443 selected cases. Seven optional local fixtures were unavailable. Four landscape review cases received only the keyboard accessory strip. Those four passed unchanged on the iPad Pro Simulator with iPadOS 26.5 alongside 79 additional checks. Across both runs, 515 distinct tests passed and seven were skipped.
- Both chart styles passed the three immediate next-contact cases. The first stroke reached iChart before lift, at lift without the drawing-change callback, or just after lift. The tests check that recognition starts, the active stroke stays intact, the correct chords finish and the original ink survives a chart coding round trip.
- On the same Simulator, 128 synthetic 48-point strokes were added one at a time. For strokes 97–128, the median time spent finishing and refreshing the draft preview was 0.46 ms in Build 259 and 0.15 ms in the final 260 run. This excludes the display, Pencil delivery, reading, layout and saving. It cannot establish end-to-end latency or recognition accuracy.
