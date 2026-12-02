# iChart 2.0.1 — Editor UI refinements

This patch carries the chart editor UI refinements tested in development builds 228 and 229 onto GitHub main `0744c1dd339d11747a58db21175bea20922bb24f`. The user requested publication on December 2, 2026 as version **2.0.1**. The release build number is **230**.

The Header controls use standard system text, familiar pencil/eraser icons, and a shared Typed/Handwritten selector. Text entry uses Aa, written formatting actions, a distinct panel surface, and the existing attached size controls. Custom time signatures use the word Custom. Repeat actions combine their pictures with short labels. Check/X symbols use a consistent compact scale. Automatic and Manual Write & Render controls are centered with stable feedback/preview space and written Render/Delete actions. Helpers, Guides and How To match the reachable controls in both chart styles.

The application delta includes the final installed-229 UI patch, the user’s later instruction to name the closing action End Repeat consistently, and release identity. No recognition, source-ink consumption, persistence model, backend, billing policy or parked API change is included. Private handwriting samples, datasets, device backups and full local test artifacts are excluded.

## Evidence and qualifications

Installed application source: `0928804ab2676030d588ccf9ca5d66d95a9eb80d`. Installed-source delivery: `3b8b83afb177672d72706d97840b03b717448712`. The latter adds documentation only. The previous UI gate passed 188 distinct native checks; the final Header gate passed 44 checks including both styles, narrow layouts and maximum text size. These are historical exact-source results, not certification of the new version/build metadata.

Fresh stopped backups and two prelaunch/two post-launch readbacks for development build 229 preserved all saved chart, original-ink, PDF, project and setlist content. The app was left running normally. This patch requires no further iPad restart or installation.

Four extended landscape Review tests require a full software keyboard that this local headless Simulator host has not supplied. They remain unverified locally; retained original failed prerequisite receipts are not represented as passes. The optional private B-flat handwriting fixture was not provided to these gates. Hosted native CI must execute and pass before App Store submission; a zero-test or runner-capacity cancellation is not a successful gate.

## Release sequence

The first hosted full native run on `aa285253` exposed three stale test expectations: two still named the visible Render action “Render Chords,” and the empty-draft test expected Delete to disappear. The accepted UI keeps Delete discoverable and disabled without pending ink. The repair requires that visible disabled control, preserves the retained-ink/preview enabled controls, and aligns the two obsolete guidance phrases. Source-ink handling, routing and telemetry are unchanged.

The user then requested that the closing action always say End Repeat. Its visible caption, pending-range helper, Guides, How To and symbol reference now use End Repeat consistently in Repeats and Quick Actions. The existing mounted workflow checks top/sidebar actions and hiding/reopening Quick Actions in both chart styles, at regular and narrow widths and larger text; its range, cancellation, control geometry and saved-content assertions remain intact. No repeat action, handwritten-ingestion scope or saved notation changes.

That hosted run also reached the 55-minute native-step budget while tests were still progressing. Simulator preparation, package resolution, build and launch consumed about 17 minutes before the first test suite. The native step now has a bounded 70-minute budget within an 85-minute job, retaining 15 minutes for surrounding setup, validation, cleanup and failure artifacts. Serial execution, the full test inventory, per-test timing limits and executed-result checks remain unchanged. All four extended landscape keyboard cases passed in that incomplete run; its partial result is not a completed suite pass. The combined repair still requires fresh exact-head validation and a separately pinned distribution artifact.

The first focused repair run completed 295 methods: 292 passed, one repeat workflow failed and two optional private replays skipped. Its two negative pixel-control failures occurred at regular width. Independent inspection also found the full End Repeat caption clipped at 320 points with larger text. The caption stack now reserves its complete intrinsic height, including both wrapped lines, before the button's minimum target and rounded clipping shape are applied. This adaptive layout change requires fresh runtime and screenshot verification; the earlier passing methods do not certify it.

The expanded follow-up completed 303 methods: 300 passed, the repeat workflow failed and two optional replays skipped. The narrow face still retained its earlier height; the fixed caption sampling strip also landed between wrapped lines. The revised layout measures the current and hidden alternate labels at the same offered width before reserving their maximum height. Captions can use all required lines. The test checks the complete caption region, its containment within the button, strict blank-padding and foreground controls, stable Start/End sizing, and 12 style/width/text configurations including the maximum text size. This successor still requires its own actual passing run and image review.

Run exact-candidate native, SwiftPM and hosted CI/security checks, then archive/export the exact reviewed source through the release owner. Refresh Apple version status before submitting 2.0.1. Keep manual public release and free Pro enabled until the coordinated rollout's actual readiness requirements pass. Existing release/provider authorizations remain separate from unrelated backend deployment.

App Store notes: “This update improves chart editor controls with clearer labels, a simpler Header mode switch, consistent button icons and better alignment while writing and rendering.”
