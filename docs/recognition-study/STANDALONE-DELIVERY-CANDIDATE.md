# Standalone Recognition Study delivery candidate

This source package prepares the separate `com.ichart.recognitionstudy` app for a reviewed distribution build. It does not register an Apple app or device, create a signing profile, upload a build, invite a tester, install an app or enroll a participant. Keep the owner's current iPad session untouched.

## Prepared inputs

| Input | Concrete source |
| --- | --- |
| Product / bundle | `RecognitionStudy` / `com.ichart.recognitionstudy` |
| Candidate version / build | `1.2.2` / `56` |
| Device / minimum OS | iPad only / iPadOS 17.0 |
| Distribution scheme | `RecognitionStudy`, archive configuration `Release` |
| Release signing | Manual `Apple Distribution`, team `N6G8X4K46U`, proposed dedicated profile name `Recognition Study App Store` |
| Study icon | `iChart/Features/RecognitionStudy/Resources/RecognitionStudyAssets.xcassets/RecognitionStudyAppIcon.appiconset` |
| Study privacy manifest | `iChart/Features/RecognitionStudy/Resources/PrivacyInfo.xcprivacy` |
| Export settings | `config/RecognitionStudy/ExportOptions-AppStore.plist` |

The icon reuses the project's existing iChart artwork: ten iPad and marketing PNGs are copied byte-for-byte into a study-only catalog. It does not import any customer content. The installed display name remains **Recognition Study**, distinct from the main iChart app. A new visual design is not a dependency of this distribution candidate.

The Release profile name is a planned input, **not a claim that such a profile exists**. Do not substitute the main app's `iChart App Store` profile: its `com.ichart.app` application identifier does not match the standalone study product. Debug keeps its inherited development-signing path. The source candidate is build 56; the final source/artifact owner must bind that version/build to the complete reviewed app changes rather than relabeling the old owner build 55 artifact.

The export file uses `method=app-store-connect`, `destination=export`, manual signing and an exact study bundle-to-profile mapping. It disables automatic version/build renumbering. It prepares a local IPA and does not instruct Xcode to upload. These keys were checked against the installed `xcodebuild -help` output. Neither the archive nor export command should add `-allowProvisioningUpdates` as an incidental fix: that flag can change Apple signing resources and belongs only to separately authorized provisioning work.

## Privacy declarations to review with the final app

The study-specific manifest declares no tracking or tracking domains. It declares linked email/account identifiers for authentication and study integrity, user content for optional handwriting research, and diagnostic context for integrity/research. Research use is recorded under Apple's `Other` purpose; this is not a claim that raw handwriting is ordinary diagnostic telemetry.

Required-reason entries cover `UserDefaults` for local app preferences (`CA92.1`) and app-container file metadata (`C617.1`). The study target does not inherit the main app's purchase, device-identifier, support-content or marketing declarations merely because both products share a repository. The final archive's privacy report and the actual App Store Connect privacy answers must still be reviewed against the complete app behavior and dependencies before distribution. [Apple data-use manifest guidance](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests), [Apple required-reason API guidance](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api), [Apple permitted collection purposes](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacycollecteddatatypes/nsprivacycollecteddatatypepurposes)

## Remaining delivery gates

1. Refresh the exact Apple team/app/bundle lookup. The earlier [read-only delivery receipt](onboarding-package/delivery-read-receipt.json) found no visible exact Study app or explicit bundle-ID record at its recorded time; that is historical evidence, not a new live lookup in this patch.
2. After the concrete app/terms package is reviewed and the operation is authorized, register the exact standalone App ID and App Store Connect app, then obtain a matching Study distribution profile. Retain the existing distribution certificate/private key in Keychain; do not export or replace it just for onboarding.
3. Archive the exact reviewed source in Release with an explicit local archive/Derived Data destination outside iCloud. Verify the signed app identifier, distribution profile, entitlements, icon, privacy manifest, version/build and displayed consent ID/hash. An unsigned build can verify resource packaging but cannot certify signing or distribution readiness.
4. Export locally using the dedicated export file, then bind the IPA and archive hashes to the source and signing receipt. Upload, Apple processing, export-compliance answers, beta information/review and external-group association are distinct later steps. [Apple private external testing workflow](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
5. Authorize the individual private TestFlight invitations after the actual build is available. The intended route does not require participants to become App Store Connect team users or register their iPads for development. A registered-device/ad hoc route is a separate fallback requiring exact device/profile verification; do not reuse an owner-only development install as evidence for another iPad. [Apple development-device distribution](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices)
6. Verify each actual iPad's model/OS and installed standalone app identity. Account creation/sign-in and each participant's explicit in-app study choice remain separate from installation. The coordinator cannot accept on a participant's behalf. Keep account details, tester contact information and device identifiers in private operational storage.

Two participants need distinct authenticated research identities and private writer mappings, even if they eventually share an iPad. The parent onboarding workflow establishes account and canvas/pending-upload isolation before any shared-device switch. This signing package performs no switch or device operation.

Single-reviewer development preparation does not make a sealed benchmark or promote a model into the app. Record the actual review count and use; API recognition remains parked.

## Source validation performed

XcodeGen parsed the specification and generated the project successfully. The generated Study Debug/Release settings both contain version `1.2.2`, build `56`; Release has the exact Study bundle/profile mapping and the archive action uses Release. Generated resource membership includes the Study asset catalog and privacy manifest. Comparing resolved project specifications confirmed the global settings, main app and all non-Study targets/schemes were unchanged. All ten copied icons match their original bytes and declared dimensions and have no alpha channel; both property lists parse. This is source/resource packaging evidence, not a signed archive, Apple validation or TestFlight availability result.
