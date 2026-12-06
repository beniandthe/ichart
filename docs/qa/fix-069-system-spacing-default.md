# FIX-069 — Compact default and direct System Spacing

Date: December 6, 2026. Owner: iChart Fix Docket.
Base: accepted Build 239, `c11c1683f5c53a1356d48cb03a390e940310f5db`.
Branch: `codex/system-spacing-default-20261206`. Candidate: 2.0.2 (240).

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

## Verification state

Implementation and focused gates are in progress. Required checks cover default
and explicit-value resolution, missing/null Codable data, unchanged raw storage,
legacy staff-geometry recovery and ambiguity refusal, source ink preservation,
manual breaks, PDF parity, direct real-app entry, no-op opening, Cancel/Apply and
save/reopen in both chart styles. Narrow and large-text preview controls remain
part of the native checks. There is no physical Build 240 acceptance claim yet.

The menu hint, preview title/helper and How To use System Spacing consistently.
The accepted 239 worktree and its source bundle, signed artifact, failed-attempt
history, private QA evidence and iPad backups remain unchanged. API recognition,
Study, billing/backend and submitted Build 238 are outside this follow-up.
