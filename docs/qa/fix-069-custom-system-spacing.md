# FIX-069 — Custom System Spacing

Date: December 6, 2026. Owner: iChart Fix Docket.
Base: merged canonical `24e80d41e7a1288d7ad4671025d34997692ac879`.
Branch: `codex/custom-system-spacing-20261206`.

## Build 239 behavior and guidance (accepted history)

The chart-title menu's System Spacing section retains Standard, Closer and
Dense, and adds Custom. Custom opens a full-screen page-only preview with a
native Compact–Spacious slider above the pages and Cancel/Apply actions.
The preview starts at the exact saved layout. Its slider uses bounded live
updates while moving and finishes the latest value when lifted.

Custom spacing changes vertical measure/system height, staff height, chord
band height and the gap between systems together. Horizontal widths, chord
text size and stored musical positions stay unchanged. Readability floors
protect fixed-size chord text, clefs and meters at the compact end. Existing
presets remain byte/behavior compatible when no custom value is saved.

The preview shares export normalization, fixed-paper layout and page painting,
including saved header, page and measure ink. It creates no PDF or library
item. A private draft isolates slider changes; Apply changes only this chart's
spacing setting against the current document, while Cancel discards the draft.
Explicit page starts remain intentional. Existing annotations never feed their
moved bounds back into staff spacing.

A finite optional numeric scale preserves older chart decoding and avoids a
new density-enum value that older readers cannot decode. Selecting any preset
clears the custom override, including the previously selected fallback preset.
Ink remapping recognizes actual matched staff-height changes independently of
an engraving-preset change, preserving handwritten staff pitch and attachment.
Source drawing archives are not rewritten by the setting.

The menu note, preview helper, native slider accessibility and How To describe
Custom, Compact/Spacious, Cancel and Apply consistently. Write & Render,
recognizer routing, API work, billing and the submitted Build 238 are outside
this feature.

## Verification state

The user accepted Build 239 on December 6, 2026. Its local targeted checks and
physical installation/preservation receipts are retained privately. The requested
[compact-default follow-up](fix-069-system-spacing-default.md) supersedes the
preset/Custom interface above. The original focused gates cover legacy decoding,
custom roundtrip, finite/clamped values, preset reset, increased compact row
capacity, monotonic layout, explicit page starts, annotation invariance, saved
ink pitch/attachment, source archives, draft Cancel/Apply, normal menu entry,
shared preview/PDF geometry and native controls at narrow/larger text sizes.

Build 239 was installed with fresh stopped backups and strict pre/post-launch
preservation checks. No public push, backend change or release was performed
for that device retest. The follow-up candidate has its own checks and fresh
installation prerequisites.
