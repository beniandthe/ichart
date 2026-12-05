# Standalone donor app delivery

> For the prepared build 56 delivery inputs, see [STANDALONE-DELIVERY-CANDIDATE.md](STANDALONE-DELIVERY-CANDIDATE.md). Current owner-only enrollment uses [SINGLE-REVIEWER-ENROLLMENT.md](SINGLE-REVIEWER-ENROLLMENT.md); the earlier broader reader-access draft is not required for that route.

Status: **reviewable delivery plan; no app delivery or enrollment is authorized by this file.**

The donor uses their own iPad and does not currently have Recognition Study installed. Keep the owner's iPad session untouched. Installing the main iChart app does not install the separate study app.

## Verified starting point

The reviewed source base is `1a9349a92e890554ef1b8ea30066e94516e3beba`. `project.yml` defines the `RecognitionStudy` target as:

| Field | Source value |
| --- | --- |
| Bundle identifier | `com.ichart.recognitionstudy` |
| App version / build | `1.2.2` / `55` |
| Minimum system | iPadOS 17.0 |
| Device family | iPad |
| Debug signing | Inherited automatic Apple Development signing |

The owner's installed development copy was observed separately during the Mac preflight. That does not establish provisioning for the donor's iPad or availability through TestFlight. This package does not reuse the main app's `com.ichart.app` profile for the study target.

Read-only Apple API checks at **2026-12-05 17:43:45 UTC (09:43 Pacific)** returned:

| Exact lookup | Result |
| --- | --- |
| `GET /v1/apps?filter[bundleId]=com.ichart.recognitionstudy` | HTTP 200, zero records, no next page |
| `GET /v1/bundleIds?filter[identifier]=com.ichart.recognitionstudy` | HTTP 200, zero records, no next page |

No exact standalone app or explicit bundle-ID record was visible through the approved team API connection. There is therefore no verified existing Study TestFlight installation route to give the donor. Build and beta-group lookup was not attempted without a Study app record. These results do not classify a possible wildcard development profile or establish donor-device registration.

The metadata-only [Apple read receipt](onboarding-package/delivery-read-receipt.json) preserves the observation, including the first refused query. That first query's JWT omitted its filter from the token scope; the corrected exact filtered GET scope passed. Apple documents that a scoped token must match the attempted path and query. No credential configuration or Apple record was changed. [Apple JWT scope documentation](https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests.md)

## Recommended route: private external TestFlight

Prepare the standalone study app for an invite-only external TestFlight group. This provides a remote installation route without adding the participant as an App Store Connect team user or relying on the owner's development installation. External testing requires an uploaded build, the appropriate groups and TestFlight review; the first submitted build receives a full review. Use an individual invitation rather than enabling a public recruitment link for this bounded study. [Apple external testing workflow](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)

The route is selected as the planned delivery method; it is **not yet provisioned or available**. The following are pending stages, not instructions to execute during this source-package review:

1. The release owner refreshes the exact Apple team and the empty exact-ID lookups. After separate authorization, register the explicit study App ID and create the standalone App Store Connect app record. Keep the study identifier and product separate from the main iChart app. [Apple app-record workflow](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)
2. Prepare a study-specific App Store provisioning/export configuration. Validate Release signing, the exact profile's identifier, app icon and required bundle assets, privacy/export-compliance metadata, and the study target's archive. The source currently has no dedicated Study Release profile or app-icon setting; archive and Apple validation remain open. The main app's profile is not a substitute. [Apple App Store profile requirements](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)
3. Bind the archive/IPA to the reviewed source, version/build, policy ID/hash and signing receipt. Use a distinct reviewed build number for a changed artifact; do not relabel the old owner development copy or treat build 55's earlier tests as tests of a changed package.
4. After authorized upload, wait for actual Apple processing and complete beta test information and review. Establish an internal group before the external group, keep automatic tester notification off, and record the external build's actual approval and group association. Upload success is not TestFlight availability. [Apple external testing workflow](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
5. Only after the app, research terms, private writer/split workflow and provenance gates are reviewed, authorize a private tester invitation and installation. Verify the donor's actual iPad model/iPadOS and the installed standalone bundle/version/build. Installing TestFlight or the study app is not study consent.
6. Keep sign-in, explicit study acceptance, private identity/role reservation and the first capture as separate, later verification steps. The installed app must show the exact approved study terms. Do not accept consent, issue a capture pass or collect a bootstrap card merely to test installation.

The release owner remains the sole operator for any future Apple registration, signing/provisioning change, upload, review submission or invitation. No such operation occurred in this package.

## Registered-device fallback

If the user later selects a bounded local development/ad hoc route, first verify the donor's actual compatible device, its registration and inclusion in an exact matching development/ad hoc profile. Apple requires registered devices for these profiles; an app installed on the owner's iPad does not prove that the same artifact can run on another iPad. A donor device ID must remain in private operational storage, never Git or mesh. This fallback is not currently provisioned or authorized. [Apple development-device distribution](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices), [Apple device registration](https://developer.apple.com/help/account/devices/register-a-single-device)

## Review gates and completion evidence

| Gate | Current state | Evidence needed later |
| --- | --- | --- |
| Exact Study App ID and app record | Not visible in successful exact API lookups | Fresh registered exact-ID/app records |
| Study distribution profile / validated archive | Unverified | Matching signed artifact and source-bound validation receipt |
| Processed build and private external group | Unavailable without app record | Actual processed/approved build and group association |
| Donor device compatibility and installation | Not verified; app reported absent | Private device metadata plus installed exact app identity |
| Own research account and explicit consent | Unverified; not performed | Donor-operated sign-in and exact accepted presentation binding |
| Private permanent writer role | Unverified | Authoritative identity and private alias/split reservation before capture |
| Independent readers and strict eligibility | Zero readers; `strict_eligibility=false` | Separate authorized blind review and corpus gates |

Keep tester contact information, device identifiers, Apple configuration, private keys, JWTs and authorization headers outside this repository. The existing `scripts/apple_operations.py verify-api` helper checks the main iChart app only; its successful output must never be presented as a standalone Study app lookup. No executable upload, enrollment, consent-acceptance or collection command is added here.

API recognition remains parked. TestFlight availability does not admit captures to a corpus, authorize model training, or qualify a sealed-evaluation candidate.
