# FIX-067 — Review the populated chart beside its PDF

The PDF review table felt mechanical and boxy. Review now engraves a temporary
chart in the selected Simple or Rhythm style, using production page layout and
notation rendering. Measures are transparent tap targets rather than visible
form cells. Only the selected measure has a small blue outline; unread or
invalid measures have an orange mark and a direct Next Check action. Every
measure remains editable because passing chord validation does not establish
that the read matches the PDF.

The source PDF stays beside the chart in wide windows. Selecting a measure
requests its source page; no exact source-region highlight is claimed. Narrow
windows retain a Chart / Original PDF switch and keep the current correction
when switching. Full chart-style names remain visible in a compact choice.

A deterministic in-memory projection preserves source measure ownership,
valid chord text, cues and explicit repeat ranges. Unresolved measures are
blank in engraving only; the original raw text remains in the correction
field. Correction does not save or silently remove unread material. Save still
validates and converts the original complete draft. Cancel keeps the original
PDF unchanged. There is no preview repository or automatic chart creation.

The existing Keyboard/Scribble input implementation remains in use. Guidance,
How To and accessibility instructions describe the chart, orange marks,
selection and source comparison together. Write & Render and its offline
recognition flow are outside this patch.

Build 235 requires exact-source native model and rendering checks, actual app
interaction at regular/narrow widths, correction and cancellation coverage,
visual inspection of both styles and marked measures, and unchanged private
PDF fidelity comparisons. A physical update requires fresh saved-work
confirmation and stopped-app backups. No verification is claimed by this
implementation note alone.

Build 234's user-accepted Simple/Rhythm conversion and saved 22-measure,
36-chord readbacks remain separate evidence. The user also reported the
previous correction works in both styles. These do not certify this redesigned
review or physical Scribble in the new layout. Broader unsupported PDF inputs,
source notes/rhythm, inferred navigation and native ending reconstruction stay
outside this UI change.

December 4 device feedback: the user reports the populated chart review looks
much cleaner. That accepts the presentation direction; the separately
reported source-measure errors are tracked in FIX-068 and remain independent
of UI acceptance.
