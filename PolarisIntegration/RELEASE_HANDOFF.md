# Polaris v1.0.0 — unsigned self-signing release

Owner confirmed the app is their own development and explicitly requested the original self-signing distribution method on 2026-12-07. Main now has a proposed publication pipeline: compile, validate, retain the unsigned IPA, publish via GitHub Release. The published IPA requires user signing; actual MFi accessory acceptance is not established by CI. MFi secrets are not bundled. The existing native on-device identity import path remains available. Historic credential remediation remains recommended separately, not a gate for a credential-free unsigned package.

- Version 1.0.0, build 370, tag v1.0.0, asset Polaris-1.0.0.ipa.
- Main push or manual unsigned IPA release workflow; other branches validate only.
- Existing releases are not overwritten. Increase the three-part version and internal build together for subsequent releases.
- NinebotDash license and NOTICE are retained with the release; source provenance and asset restrictions remain applicable.
- Latest validated Main before this change: 4ed8af6cd68082fdd6c99dd93404c5bb5b6a839b, Actions 47755120800.
- First live publication must be verified in GitHub Releases before enabling the application updater. No claim of successful publication yet.


## Polaris 1.0.1 (build 371)

Identity import uses Files > On My iPhone > Polaris > IdentityImport. Donation and partner content is removed. Application and Widget source directories now use Polaris names. Updates and version history use only the Polaris GitHub Releases repository. The first release v1.0.0 is published; this patch will be released after cloud validation. Existing storage/protocol compatibility is preserved where required. No accessory private keys in the IPA.

## Polaris 1.0.4 (build 374)

Release candidate for the customization isolation and projection optimization merged in PR #28 at `2f757eaf5be330829c31b50704d72a4d50fa7583`. The reviewed source passed all six PR checks. The app and widget use 1.0.4 / 374; release tag and filename are v1.0.4 and Polaris-1.0.4.ipa. The previous public v1.0.3 is immutable. This is a metadata-only version advancement; preserve existing Main cloud build, publication prerequisites, identity handling, and upstream pins. New IPA publication and hardware acceptance are not yet verified.

## Polaris 1.0.5 (build 375)

Apple Pro UI and PR #30 functional fixes; reviewed UI head `6d1b0a1984159c04f215677afd65ef7d2fa14242` passed all five PR checks, including generated opaque 1024px AX brand resources, palette contrast, single-flight and 33-to-37 SOC parser fixtures, complete simulator compile and bundle resource verification. This commit changes release metadata only. App and Widget are 1.0.5 / 375, tag v1.0.5, asset Polaris-1.0.5.ipa. Existing v1.0.4 remains immutable. Main device build and publication checks, real iPhone visual acceptance and hardware charging/CarPlay tests remain pending. No change to identity packaging, signing or upstream pins.

## Polaris 1.0.6 (build 376)

Controller protocol entry correction in PR #32. Reviewed functional head `5036efe0f1a6e1d3e537d932802f4e56a5221c52` passed both PR checks, including the complete simulator compile, portable contracts and resource verification. This commit only advances release metadata. App and Widget use 1.0.6 / 376, tag v1.0.6, asset Polaris-1.0.6.ipa. Existing v1.0.5 remains immutable. Main device build, publication gates, physical controller scan and connection tests remain pending. Preserve existing protocol, identity packaging, signing and upstream pins.
