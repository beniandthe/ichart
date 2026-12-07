# Personal RecognitionStudy capture

This flow belongs to the separate `com.ichart.recognitionstudy` development app. It does not add research capture to shipping `com.ichart.app`, read charts or Free Ink, convert historical engineering sessions, or enable API recognition.

## Participant flow

1. Open **Recognition Study → Contribute** and sign in with an existing iChart email/password account. Credentials are kept in memory; signing in is not consent.
2. Read the complete versioned study information. The authorization checkbox starts off. Choose **Accept & Enable Study** only if you agree.
3. Choose **Start writing pass**. The app verifies a server-signed grant against its actual bundle and build and the current consent record.
4. Write the displayed chord with Apple Pencil. Check the result yourself, then select the confirmation and **Send Sample & Continue**. Clear and rewrite a wrong or ambiguous sample. Any ink change resets the confirmation.
5. The app saves exact upload bytes into an account-scoped protected queue before clearing the pad or advancing. **Received this visit** counts bound server receipts. **Pending** counts queued items; it is not a success count. Use **Retry pending uploads** after a connection failure.
6. Use **Withdraw & Delete Study Data** to stop this installation, purge its pending raw upload data and submit the durable server withdrawal. Offline withdrawal blocks capture and is retried through **Refresh**. Separately exported copies and trained models require the handling described in the consent text.

The **Local engineering** tab remains the earlier local-only workflow. Its captures are not enrolled into this study or automatically eligible for a corpus.

## Identity and consent contract

The public `RecognitionStudyCollection.plist` pins the HTTPS project host, publishable client key, Ed25519 public trust key and exact UTF-8 consent presentation/hash. It contains no signing private key or account tokens. The complete [consent text](personal-capture-consent-v1.txt) is displayed locally and must match the server policy ID and SHA256 before acceptance. The private signing key is installed separately as a study-only backend setting.

The existing `coverage-pilot-v2` grant contains 17 signed tickets. This single-chord surface offers the ten isolated-chord cards and preserves their original signed ordinals. It leaves four row and three negative tickets unused. Finishing ten displayed cards is not completion of the entire server grant. A grant expires after one hour; a new pass requests new authority. Expired or uncertain queued uploads are preserved until an explicit pending-data deletion or withdrawal; they are never rebound to a fresh grant.

A checked prompt confirmation is a participant assertion, not independent reader adjudication or a server-certified label. Intake must preserve stable writer linkage, consent and exact artifact hashes and keep unreviewed data out of evaluation or automatic model promotion. The [PC intake protocol](PC-INTAKE.md) defines the safe staging boundary.

## Validation and preservation

Generate with `xcodegen generate` and run `xcodebuild test -project iChart.xcodeproj -scheme RecognitionStudy` using an explicit Simulator destination, result bundle and local Derived Data outside iCloud. SwiftPM excludes the study UI and is not its native test receipt.

Before an in-place study update, verify that the study process is stopped and take two matching private app-container copies. Preserve the existing `RecognitionStudy` engineering store and outcomes byte for byte after installation and relaunch; classify ordinary startup metadata separately. Do not replace or restart shipping iChart for this workflow. Actual capture activation requires participant sign-in, explicit in-app consent, a real Pencil sample and a matching receipt/aggregate backend readback.
