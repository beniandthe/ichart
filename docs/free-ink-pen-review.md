# How a pen should feel in iChart

This review predates Build 257. The current pen controls apply only to Free Ink. See [Pen Settings](free-ink-pen-controls.md) for current behavior and historical comparisons.

Free Ink · December 12, 2026 · Build 256 behavior and local follow-up

**Fix how the filters work together before raising their strength.** A perfectly acceptable result from one slider can be undone by the next. The clearest example came from a line with one misplaced point. Maximum Motion Filtering removed most of that point and drew two smaller bumps where the line had been perfectly straight.

Three reviews covered path control, Pencil response and taper, and brush design and touch. The reference is Procreate for iPad 5.4. Its handbook establishes behavior and intent. The measurements below come exclusively from iChart's own stroke code on synthetic PencilKit samples. There was no instrumented Procreate session, no direct Pencil comparison and no use of personal handwriting. A matching percentage between apps has no established meaning.

## What the example pen is doing

In the supplied Alpine screenshots, StreamLine Amount and Pressure are both 30%, Stabilization is 4%, and Motion Filtering and Expression are off. The visible brush pressure curve is straight. Pressure changes size at 64% and adds no opacity response. Both tips have taper, with Size 60%, Pressure 80%, Tip 23%, no extra opacity taper, unlinked handles and animation enabled. Spacing is 13% with the visible jitter and fade controls off.

**Interpretation.** The example favors controllable width, tidy ends and light assistance with the path. A hand-drawn slur can look more deliberate because its ends narrow, even if its centerline hardly moves. High Stabilization alone would miss that. The screenshots leave global preferences, other brush settings, physical force and stroke speed unknown.

## How to tell the five path and pressure controls apart

The [iPad brush settings](https://help.procreate.com/procreate/handbook/5.4/brushes/brush-studio-settings) and [accessibility guide](https://help.procreate.com/procreate/handbook/interface-gestures/accessibility) describe the following controls. Each row assumes other influences are held steady. The ends describe intended changes, without promising a perfectly straight stroke at 100%.

| Problem to solve | Control and method | Low or off | High | One useful comparison |
|---|---|---|---|---|
| Small hand shakes spoil lettering | StreamLine Amount steadies the path | Preserves hand movement | Evens out the line | Write “rit.” in the same space. Look at the joins and turns. |
| Changes in force make a stroke look lumpy | StreamLine Pressure spreads a force change over time | Weight responds sooner | Longer transition to a new weight | Press, release and press on a straight line with pressure-sensitive ink. |
| Fast sweeps wander | Stabilization averages nearby motion, with stronger help at speed | Less correction | Straighter sweeps, potentially softer turns | Draw a shallow slur slowly and quickly. Check its crest. |
| A sudden involuntary twitch spoils a line | Motion Filtering suppresses excursions at different speeds | Leaves more motion intact | Rejects more deviations, potentially losing detail | Draw a long hairpin with one inadvertent nudge. Check both sides of it. |
| Filtering has taken character out of the curve | Expression lets more motion through the filter | Full chosen filtering | Some character returns | Keep filtering fixed at moderate strength, then high. Turn Expression up each time. |

**Two dependencies matter.** With filtering off, Expression has no job. Heavy filtering limits what Expression can restore. It does not undo the other controls. Procreate [supports using filtering and stabilization together](https://procreate.com/insight/2021/procreate-52). Its public descriptions do not establish the internal order, blend formula, latency, or a particular relationship between StreamLine and speed.

[Global Pressure & Smoothing](https://help.procreate.com/procreate/handbook/actions/actions-preferences) can affect every brush even when a brush's own control reads zero. [Tip Attachment](https://help.procreate.com/procreate/handbook/interface-gestures/accessibility) controls the start with filtering. On favors the contact point. Off estimates the start across initial samples. A precise dot or accent needs a different tradeoff from a long sweep. Record these settings before comparing pens. Avoid Reset All on a user's accessibility preferences.

## What Build 256 actually does

Changing the order of slider adjustments does not program an order of operations. For the same final values and the same supplied points, the path follows this sequence.

1. **While writing**, [FreeInkLivePath.swift](../iChart/Features/Editor/Components/FreeInkLivePath.swift) combines Stabilization and StreamLine into **one average**. The distance it can look along the line is the speed-dependent contribution, up to 34 points, plus up to 6 points from StreamLine. Two 30% settings produce a 51% blend with that average. Either at 100% saturates the blend. The other can still change the distance. On slow lettering the two can feel nearly identical.
2. **Motion Filtering** compares the result to a line between two nearby points on the original stroke. Raising strength increases the sampling distance from just over 3 to 12 points and reduces the allowed deviation. A bad point can become a reference for its neighbors. A repeated shake can put both references on the opposite side of the center. This explains why more filtering can recreate wobble. Expression relaxes only this correction. At full filtering, maximum Expression gives back 35% of that correction.
3. **On lift**, [FreeInkStabilization.swift](../iChart/Features/Editor/Components/FreeInkStabilization.swift) recomputes the guided path from PencilKit's points. Smoothing then averages the result again. Its reach grows especially above 40%. The old Build 255 slider value lives here. Setting live Stabilization to Off can leave this finishing pass enabled.
4. **Thickness and tips** come last. [FreeInkNib.swift](../iChart/Features/Editor/Components/FreeInkNib.swift) softens each interior width using its two neighbors, then narrows both tips. This can reduce a size spike. iChart applies this adjustment after lift. The temporary guide estimates width, and PencilKit provides the real pen footprint on lift.
5. **Preferences** carry across pens and both chart styles. Monoline bypasses Pressure Smoothing, but the value returns on a compatible pen. Expression can also retain a value while dormant. Practice marks in this version keep the settings used to draw them. Turning a slider changes the next stroke.

## Identical-stroke comparisons

The table gives the remaining movement. For each repeated wave it is the root mean square distance from the centerline in canvas points, measured over the same interior samples. For the single bump and width cases it is the indicated point measurement. Smaller movement is useful for shake, but harmful when the wave is a deliberate musical curve.

| iChart exercise | Off | 25% | 50% | 75% | 100% |
|---|---:|---:|---:|---:|---:|
| Stabilization, broad slow curve | 2.108 | 2.105 | 2.086 | 2.037 | 1.944 |
| Stabilization, same curve fast | 2.108 | 2.025 | 1.565 | 0.778 | 0.110 |
| StreamLine, broad curve at either speed | 2.108 | 2.104 | 2.084 | 2.032 | 1.934 |
| StreamLine, fine shake | 0.707 | 0.668 | 0.508 | 0.250 | 0.007 |
| Motion Filtering, fine shake | 0.707 | 0.707 | 0.707 | **0.177** | **0.304** |
| Motion Filtering after full Stabilization, fast fine shake | 0.008 | 0.008 | 0.036 | **0.004** | **0.307** |
| Motion Filtering, center of a single bump | 5.000 | 5.000 | 2.860 | 1.565 | 0.120 |
| Same bump, largest new offset away from center | 0 | 0.433 | 1.043 | 1.694 | **2.661** |
| Expression with full filtering, center of that bump | 0.120 | 0.547 | 0.974 | 1.401 | 1.828 |
| Smoothing after full Stabilization, fast broad curve | 0.110 | 0.086 | **0.071** | 0.096 | **0.213** |
| Pressure Smoothing, peak width between 1.5 pt neighbors | 5.000 | 4.563 | 4.125 | 3.688 | 3.250 |
| Taper, initial width of a long line | 1.500 | 1.200 | 0.900 | 0.600 | 0.300 |

At full filtering the broad curve's 3-point peak at sample 50 became **−0.5**. It crossed the center. Expression initially brings that inverted piece closer to zero, so increasing “expression” can actually look flatter before the bend returns. On the 8-point tick, taper had no effect by design.

**Method.** The Simulator probe ran 550 cases through the same native iChart finishing function across five mark shapes, two rates, eleven configurations and five strengths. Positions ran from 0 through 120 at one-point horizontal intervals, with time in seconds equal to the index divided by 80 or 800. The broad curve used a 3-point sine with period 40, the fine shake a 1-point sine with period 6, and the single excursion was 5 points at index 60. Wave measurements span indices 20–100. The short tick ended at 8. These are control points before final rasterization. They establish specific failure cases, not the frequency or visibility of failures in a user's handwriting.

## Weight, ends and the remaining Brush Studio controls

A musician choosing a pen needs to know which part of a mark will change. The following covers the remaining groups in the [iPad Brush Studio](https://help.procreate.com/procreate/handbook/brushes/brush-studio) and the [control reference](https://help.procreate.com/procreate/handbook/5.4/brushes/brush-studio-settings). The final column is an iChart design judgment.

| Area | Problem and range | Interaction and relevance for music |
|---|---|---|
| Apple Pencil | A light hand may struggle to produce weight. Raising a pressure curve gives more response to a light press. Size, opacity, flow and bleed affect width, transparency, deposition and edge spread. | A pressure curve changes how much. Response speed changes how soon. A width-only response can leave a soft note readable. |
| Taper | For a blunt end, bring one or both handles inward to lengthen the taper. Link mirrors the ends. More Size narrows them more, Opacity fades them, Tip changes fine to blunt. | Pencil pressure can speed thinning on lift. Tip Animation controls the visible transition. Touch taper supplies ends for finger marks. iChart links width at both ends and protects short marks. Separate start and finish are useful for a slur. |
| Stroke Path | Tight spacing looks continuous. Wide spacing separates stamps. Spacing jitter varies gaps even at minimum spacing. Lateral and linear jitter scatter across or along the path. Fall Off ranges from no fade to rapid disappearance. | A gap can change the meaning of a short accent. Avoid random spacing, overrun and fading by default. |
| Shape | A nib can stay aligned or rotate and scatter. | Tilt direction and barrel rotation affect asymmetric shapes. Compare opposing diagonal strokes. |
| Grain | Texture can disappear or show prominently. | Check if a narrow line breaks up at print size. |
| Rendering | Glaze and blending change how overlaps accumulate. Thresholds can remove faint pixels. | A repeated stroke across a staff line needs consistent contrast. |
| Wet Mix | Pigment supply and dilution simulate paint. A limited charge can run dry until lift. | If a slur fades, check charge as well as pressure and Fall Off. Low priority for charts. |
| Color Dynamics | Hue and saturation can change within or between strokes. | Keep simple cues legible on a monochrome print. |
| Dynamics | Negative speed response thins or fades slow marks, zero neutralizes that response and positive does so on fast ones. Speed can also open spacing. | Hold pressure constant to distinguish a quick flick from a light touch. Random variation complicates testing. |
| Properties | Minima and maxima bound the size and opacity controls. | Compare the same nominal width across pens and zoom levels before assuming the same visible weight. |
| Materials | Metallic and roughness settings describe surfaces. | Little value on paper. |
| Preview | Tunes the example users see in the brush list. | Check the result at actual staff size. |
| About this brush | Identity and a saved reset point let a user return to a chosen version. | A reversible comparison would be useful for quick experiments. |

**Pressure is layered.** In Procreate, [app preferences](https://help.procreate.com/procreate/handbook/5.4/actions/actions-preferences) affect all brushes. The [brush curve](https://help.procreate.com/articles/yof8vX-customizing-brushes-to-suit-you) operates within them. Individual properties can have their own response. A pressure-sensitive Pencil matters for this test. [Apple's model comparison](https://www.apple.com/apple-pencil/) shows the USB-C model lacks pressure sensitivity. Tilt and barrel roll are separate inputs. Hold the angle fixed for the pressure comparison.

**Practice and recall.** Procreate's [Drawing Pad](https://help.procreate.com/procreate/handbook/brushes/brush-studio) updates existing practice marks while adjusting a brush. Its [brush library](https://help.procreate.com/procreate/handbook/5.4/brushes/brush-library) allows a duplicate for experimentation. [Size and opacity memories](https://help.procreate.com/procreate/handbook/5.4/brushes/paint-smudge-erase) let users recall favorite settings. For iChart the most useful idea is to let a writer compare the same marks while tuning a pen. Only the practice staff should change. Previously saved ink should stay untouched.

**Resting a hand.** [Procreate's touch preferences](https://help.procreate.com/procreate/handbook/actions/actions-preferences) separate finger drawing from gesture shortcuts. In iChart the practice staff already requires Pencil. An outside tap dismissed its enclosing sheet before the local fix. The local [Pen Settings view](../iChart/Features/Editor/Components/FreeInkPenSettingsView.swift) now uses [SwiftUI's interactive dismissal control](https://developer.apple.com/documentation/swiftui/view/interactivedismissdisabled(_:)). Done saves and Cancel discards. The control labels, the extra effects indicator and the shared guide explain live and after-lift results. Sliders and explicit buttons still accept fingers. A palm landing directly on a button is a separate case.

## Recommended work in order

1. **Stop correction from creating new bumps.** Estimate the local direction from a robust neighborhood of the guided stroke. Limit adjustments to genuine excursions. Compare increasing strengths against the full line, including both sides of the original bump. Preserve accents, note dots, hooks, tight loops, crossing count and start and end locations. A filter should leave a steady line alone.
2. **Separate intent in the panel.** Offer plain descriptions with the technical names. “Steady quick sweeps” is Stabilization. “Even out small letters” is StreamLine. “Reduce sudden bumps” is Motion Filtering. Put “Keep more detail” immediately under that filter and make its dependency explicit. Keep finishing effects separate. Evaluate keeping Smoothing under advanced controls until its second pass consistently helps.
3. **Make comparison effortless.** Keep a temporary copy of original practice strokes for the life of the sheet. Recompute from that pristine copy for each adjustment. Compare with effects off, then restore the draft. Never reprocess rendered chart ink or repeatedly filter the previous preview. A change in nib or true Pencil pressure may still require a fresh stroke.
4. **Test before adding further options.** Try pressure response and separate tip lengths only after path behavior is predictable. Defer texture, paint mixing and random effects. Keep Free Ink independent of Write & Render, headers and recognition.

## Device comparison protocol

- Duplicate a simple pressure-sensitive brush and record global values. Avoid changing the owner's accessibility setup. Keep canvas scale and width fixed. Lift promptly to avoid [QuickShape](https://help.procreate.com/procreate/handbook/guides/quickshape).
- Draw a pair of dots, a tick, a hairpin, a shallow slur, a tight loop, a pressure ramp and a short word. Compare one slider at a time at minimum, middle and maximum. Sweep the same control back down. Repeat the slur at two speeds and compare before and after lift.
- Compare Stabilization alone, filtering alone and both. Sweep Expression with filtering off, medium and high. Try global only, brush only, both and neither. Hold settings fixed and reverse the adjustment order. Compare timing, geometry, tip lag, thickness and misplaced marks separately.
- In both iChart layouts, rest a hand outside the panel and on the practice area. Check that pending values and marks survive. Confirm Cancel, Done, one compatible pen and Monoline, save and reopen, and compare PDF size and position. Physical palm behavior and Pencil feel remain device checks.

The local follow-up changes the settings interface and guide only. The proposed stroke changes and same-mark practice replay above remain recommendations.
