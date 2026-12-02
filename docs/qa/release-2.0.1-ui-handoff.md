# iChart 2.0.1 — Editor UI refinements

This patch carries the chart editor UI refinements tested in development builds 228 and 229 onto GitHub main `0744c1dd339d11747a58db21175bea20922bb24f`. The user requested publication on December 2, 2026 as version **2.0.1**. The release build number is **230**.

The Header controls use standard system text, familiar pencil/eraser icons, and a shared Typed/Handwritten selector. Text entry uses Aa, written formatting actions, a distinct panel surface, and the existing attached size controls. Custom time signatures use the word Custom. Repeat actions combine their pictures with short labels. Check/X symbols use a consistent compact scale. Automatic and Manual Write & Render controls are centered with stable feedback/preview space and written Render/Delete actions. Helpers, Guides and How To match the reachable controls in both chart styles.

The application delta is the exact final installed-229 UI patch, plus release identity. No recognition, source-ink consumption, persistence model, backend, billing policy or parked API change is included. Private handwriting samples, datasets, device backups and full local test artifacts are excluded.

## Evidence and qualifications

Installed application source: `0928804ab2676030d588ccf9ca5d66d95a9eb80d`. Installed-source delivery: `3b8b83afb177672d72706d97840b03b717448712`. The latter adds documentation only. The previous UI gate passed 188 distinct native checks; the final Header gate passed 44 checks including both styles, narrow layouts and maximum text size. These are historical exact-source results, not certification of the new version/build metadata.

Fresh stopped backups and two prelaunch/two post-launch readbacks for development build 229 preserved all saved chart, original-ink, PDF, project and setlist content. The app was left running normally. This patch requires no further iPad restart or installation.

Four extended landscape Review tests require a full software keyboard that this local headless Simulator host has not supplied. They remain unverified locally; retained original failed prerequisite receipts are not represented as passes. The optional private B-flat handwriting fixture was not provided to these gates. Hosted native CI must execute and pass before App Store submission; a zero-test or runner-capacity cancellation is not a successful gate.

## Release sequence

Run exact-candidate native, SwiftPM and hosted CI/security checks, then archive/export the exact reviewed source through the release owner. Refresh Apple version status before creating/submitting 2.0.1, and record any dependency on the current 2.0 review. Keep manual public release, free Pro enabled and paid activation held. Existing release/provider authorizations remain separate from backend deployment and paid cutover.

App Store notes: “This update improves chart editor controls with clearer labels, a simpler Header mode switch, consistent button icons and better alignment while writing and rendering.”
