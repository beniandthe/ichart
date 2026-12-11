# FIX-069 — Compact default and direct System Spacing

Date: December 6, 2026. Owner: iChart Fix Docket.
Base: accepted Build 239, `c11c1683f5c53a1356d48cb03a390e940310f5db`.
Branch: `codex/system-spacing-default-20261206`. Historical candidate: 2.0.2 (240).

## Behavior

The chart-title menu's System Spacing action opens the page preview directly.
There is no intermediate preset or Custom submenu. The screen is titled System
Spacing. It retains the Compact–Spacious slider, Cancel and Apply.

The compact endpoint (0.55) is the default in both chart styles, including saved
charts that have no explicit slider choice. An explicitly saved slider value is
preserved. Default resolution does not rewrite source charts, musical content,
raw drawings or stored legacy density metadata merely by opening a document.
Those older values remain necessary when reconstructing historical ink geometry.

The preview, editor and PDF export share spacing resolution. Vertical row/staff
height and gaps change together; text retains the Build 239 readability floors.
Manual page starts remain deliberate. Annotation movement does not determine
staff spacing. Cancel discards the preview; Apply saves only this chart's setting.

## Historical ink compatibility

The pre-Build 105 writer captured all page anchors from one layout and retained
that canonical source space. Build 105 (`34fe2b90`) introduced the source engraving
preset and staff rectangles together. Custom spacing was introduced later in
Build 239, whose five-line page writer supplies both fields.

The historical layout (`e5d49d59`, also present before `a2cd865`) could increase a
Rhythm row's chord band and staff origin to make room for an ending. Staff line
spacing stayed fixed. A legacy row's writing height can therefore vary while
its source engraving remains the same. Current measure widths, row joins and
page arrangement cannot be used as the only evidence of that older source.

The compatibility path must preserve raw drawings and persisted ledgers. Its
bounded fallback requires the old metadata shape, a complete unique measure
ledger, one provable source profile, valid source geometry, and supporting
ending ranges for extra reserved rows. Ambiguous, partial or malformed sources
remain unchanged. Synthetic source-space and actual private replay results are
recorded separately; a preservation count does not prove visible registration.

## Verification state

The compact-default/direct-slider follow-up was implemented and installed as
Build 240. Initial Custom spacing was accepted on 239; no separate explicit
physical acceptance of the full 240 default/slider matrix is recorded. The old
implementation-in-progress state is superseded. Final integrated 2.1 evidence
remains pending under the [checklist](2.1-final-verification-checklist-20261209.md).
Required checks cover default
and explicit-value resolution, missing/null Codable data, unchanged raw storage,
legacy staff-geometry recovery and ambiguity refusal, source ink preservation,
manual breaks, PDF parity, direct real-app entry, no-op opening, Cancel/Apply and
save/reopen in both chart styles. Narrow and large-text preview controls remain
part of the native checks. There is no physical Build 240 acceptance claim yet.

The menu hint, preview title/helper and How To use System Spacing consistently.
The accepted 239 worktree and its source bundle, signed artifact, failed-attempt
history, private QA evidence and iPad backups remain unchanged. API recognition,
Study, billing/backend and submitted Build 238 are outside this follow-up.
