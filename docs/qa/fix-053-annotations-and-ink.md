# Build 221 annotation and ink follow-up

Scope: fixed staff geometry for decorative Form Markers and text, whole-cue formatting, and the remaining Write & Render late-source return path. API recognition stays parked; recognition uses the existing offline reader. No backend, billing or release activation changes.

## Behavior and guidance

- Adding, resizing, editing or moving a text cue or a Form Markers item cannot change system/staff/chord/note frames or page ownership. Decorations are placed against frozen musical geometry and kept on their owning paper. Explicit System Spacing continues to work. True ending brackets retain their musical reserve policy. Deliberately moved decoration may overlap other content; the user can move it without causing a page reflow.
- The existing Add Text/Edit panel has whole-cue size, Bold, Italic and left/center/right alignment plus a live preview. Text and appearance Apply atomically; Cancel discards the draft. The resident native Keyboard/Scribble field keeps its identity, mode and caret while formatting. Existing cues with no optional formatting retain their prior appearance. Older chart readers can open the text and existing layout fields, although an older reader re-saving can drop the new optional appearance.
- Successful rendering records the exact source strokes it consumed. A delayed SDK drawing update cannot reintroduce those exact strokes into the same unchanged chart/scope/contact. Unknown, pressure-modified, masked or new handwriting is retained. A revision-bound rendering acknowledgement reconciles actual resident source; cached zero is never authority to serialize a nonempty canvas as an empty draft. The repair does not add a recognition wait, modal or extra tap.
- Text/Form tool guidance, Select/Write & Render guides and How To are updated with the behavior. Endings remain distinct from freely positioned decorative markers.

## Evidence and limits

Fresh Build 220 device readback found all 35 existing charts and all 843 previous source archives retained, plus 13 new source-backed chords (856 total). The selected Untitled chart had 53 chords with 53 source archives, saved Free Ink and no saved Write & Render draft. Bad On The Weekend had 52/52 and no saved draft. Native decode of 105 chord archives and both Free Ink archives found no matching source/Free Ink copies in 5,376 stroke comparisons. This excludes exact copies in the current saved Free Ink, not every possible live-layer or GPU issue.

Before the Host repair, a native test that actually repopulated PKDrawing after consumption reproduced two failures; its changed-pressure/mask safety control passed. Sources remained frozen through the run. Layout tests reproduced five failing methods and one passing explicit-spacing positive control; a separate readability test also failed. These regressions were measured before the respective production repairs.

Simulator/portable/native checks, signed build and physical installation are separate evidence lanes. Their final execution counts, immutable source pins and receipts are recorded privately under `.build/fix053-annotations-and-ink-20261130` and the Build 221 preservation packet. A synthetic late-PencilKit event does not prove that every prior physical screenshot has the same cause. The physical iPad should be retested at normal writing pace after installation.

Native follow-up also exposed a singular inherited UIFont descriptor matrix when synthesizing italic for a single-face chart font. Normalize nonfinite/singular inherited transforms before the same-family shear; strict positive-paint checks cover the preview, individual styles and PDFs. Legacy vertical nudges now start from their displayed automatic cue baseline so they cannot travel in the opposite direction.

The older cross-row decorative-clearance and header-clearance expectations conflict with fixed musical geometry and deliberately movable cues. Their replacements compare full musical frames and real measure page ownership while retaining paper containment and text/source checks. Generated continuation-layout IDs are not saved measure ownership. The marker PDF check uses actual glyph paint, because PDF text-selection bounds include extra empty font space; do not enlarge the visual marker solely to fit that selection rectangle.
