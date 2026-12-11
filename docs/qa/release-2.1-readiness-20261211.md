# iChart 2.1 release readiness

The customer candidate is **2.1 (253)**. Build 252 remains the private accepted device baseline; it was not an Apple distribution reservation. The fresh customer build includes the subsequent accessibility-layout repair and release-validation fixes. Select the actual signed artifact only after its own source-bound gates pass.

## Source and behavior

The complete accepted 40-commit range from `24e80d41e7a1288d7ad4671025d34997692ac879` through `28598867c740dd8b643e6b88af4b099877c7348c` remains in ancestry. The original [Build 252 handoff](2.1-build252-release-handoff-20261210.md) retains its historical evidence and qualifications.

Readiness source through `39ea5e6a87651c01be6d3172d86811b464c03c87` additionally:

- Uses the existing bounded tools scroll at every accessibility text size, with the main tool picker above and a stable paper area below. Quick Actions uses that tools area instead of a competing left rail. Fonts, full captions, labels, action routing and disabled-state rules remain intact.
- Updates the Layout Guide and How To to describe the same scrolling behavior.
- Makes the UI fixture restore the paper top through ordinary blank-margin navigation before coordinate-based measure taps. A native regression exercises retained camera offset after toolbar resizing, actual touch admission, routing and chart/ink preservation.
- Makes native fixtures reveal existing sidebar controls and the notation footer using their legal inset-aware scroll ranges. Exact visibility, target-size, disabled-state, canvas-stability and saved-content checks remain.
- Preserves the earlier real chord-tap fixture correction and bounded observation of completed PDF keyboard deletion. Neither inserts selection nor bypasses real editing or save/reopen assertions.

The PDF review tests observe Review Done through one accessibility query covering keyboards and the exact active measure field. Before the tap, positive controls prove that the query includes the field and, when required, the keyboard. After one Done tap, the same query must contain neither within the original four-second bound. This avoids two serial accessibility lookups consuming the observation budget; it does not extend the deadline, change app dismissal behavior or replace typing, style, save/reopen or source-PDF checks. The earlier hosted failure remains recorded as a failure.

Two later native cadence failures require further observation. Their tests now capture technical state only after an original bounded wait has already failed and before XCTest reports that failure. The snapshots preserve absolute deadlines, recognition/census/maturity state and source counts without recording raw ink or customer payload. Passing waits, application code, time limits, input actions and musical/source-preservation assertions are unchanged. These diagnostics do not establish a repair or replace the required passing validation; earlier failed and interrupted results remain recorded.

## Qualification boundaries

These source changes and a successful compile are preparation, not distribution qualification. Fresh hosted native, SwiftPM, CodeQL, dependency, telemetry and exact PDF interaction gates must pass on the final candidate. The full original 30-method actual-app gate remains required; partial or failed runs and their passing methods are diagnostic evidence, not a rewritten whole-suite pass. Run the source-bound paid/free validation separately and verify the normal signed archive and export from the same qualified source.

Earlier failures, skips, warnings and physical-testing qualifications remain recorded. This preparation does not claim a new physical iPad retest, saved-data readback, unseen-writer recognition accuracy or blanket resolution of earlier qualified ink behavior.

## Release boundaries

[PR #131](https://github.com/beniandthe/ichart/pull/131) is the integration lane. Merge only after the actual gates pass, preserving the exact checked source tree under the repository's linear-history protection. Submit the verified customer build to App Review with manual public release selected.

Preserve current paid Pro and Chloe's account-specific QA access. Refresh those readbacks and verify automatic production deployment is OFF before merge and delivery. Source integration does not authorize a backend deployment, billing change, new QA grant or public manual release.

API recognition and handwriting neatness remain parked. Preserve typed and handwritten headers, saved content, private backups and original ink. Do not publish private device containers, charts, PDFs, handwriting, credentials or private debug payloads. No iPad interruption or installation is part of this release preparation.


## Local native phase/state diagnosis after the 174 hosted result

The 174 hosted native run executed 4,626 tests: 4,488 passed, two failed and 136 skipped. The two previously instrumented methods passed. The new failures are the Rhythm Section iteration of the younger-third-barline maturity case and a 500.952959 ms whole-input sample in the stub-provider eight-chord Manual workflow. Simple Manual had a 407 ms sample at the same fourth-boundary insertion. These are failed gates, not a release qualification; the first failure activity predates XCTest reporting by about 6.5 seconds.

This local diagnostic change captures the younger-third case's existing technical state only after an original wait fails and before XCTest reports it. It also buffers monotonic phase durations for the same existing whole-input path: resident drawing read/concatenation, begin, drawing construction/normalization, setter, change callback and end callback. The original whole-input 500 ms guard, 800 ms fake-provider delay, 220 ms input cadence, structural maturity/completion bounds and every content/source/reopen assertion remain unchanged. No preconstruction or warmup is added outside the measured interval. The additional clocks are diagnostic overhead, not a claimed fix or zero-cost observation.

The planned local repeated two-method probe is diagnostic evidence only, with all iteration outcomes retained. No new GitHub rerun, product change, release artifact, Apple delivery, backend/billing change, device operation or API recognition work is established by this patch.


The first local repeated diagnostic executed ten younger-third cases successfully and ten Online cases unsuccessfully. The Online cases stopped during Simple Manual because the native accessibility lookup could not find the normal Render action, before either Rhythm configuration. Those outcomes and the two earlier zero-test command/setup failures remain retained. They do not reproduce or resolve the hosted Rhythm timing failure. Per-phase metadata shows no matching fourth-boundary spike in the covered Simple configurations.

The next native fixture control explicitly enables SwiftUI accessibility in its disposable Online editor root, matching the existing Natural fixture, and records the filtered action hierarchy and fixture-window image only after an original five-second lookup fails. Exact enabled labels, normal activation, timing limits and content assertions remain unchanged. It is a fixture-control candidate until actual execution proves the missing configuration coverage.


## Evidence-based callback guard scope correction

The clean hosted repeated diagnostic used application and test sources identical to e538; only its separate, never-merge workflow differed. It completed 20 executions: all ten Natural cases passed, and nine Online cases passed while one failed the historical whole-input 500 ms guard. That failed Rhythm Manual input measured 647.127 ms overall, of which 645.608 ms was the fixture's explicit full-drawing construction/normalization. Begin, drawing delivery, change and end services together measured 1.478 ms. Across all 640 inputs, the largest combined app-facing service duration was 30.194 ms. These calculations explain the observed test operand mismatch; the original diagnostic remains failed and is not converted to a pass. They do not explain every earlier structural failure or claim physical iPad latency.

The prospective test correction retains the original helper actions and order, whole-input timings, phase records, 220 ms cadence, 800 ms asynchronous provider and every rendering/source/save-reopen check. Its strict 500 ms guard now measures the combined begin, drawing setter, drawing-change and end service intervals. Any production normalization, reprojection or other work invoked inside those calls remains measured. Only synthetic drawing construction/normalization performed explicitly by this test between calls is excluded from that callback-service operand; its whole latency stays recorded separately. No fixture prewarming, timeout increase, application change or API recognition activation is introduced. This current correction supersedes the earlier historical statement that the whole-input operand remains the admission guard. Actual current-head validation remains required.
