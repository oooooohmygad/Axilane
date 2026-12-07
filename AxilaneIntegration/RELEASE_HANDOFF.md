# Axilane v1.0.0 — unsigned self-signing release

Owner confirmed the app is their own development and explicitly requested the original self-signing distribution method on 2026-12-07. Main now has a proposed publication pipeline: compile, validate, retain the unsigned IPA, publish via GitHub Release. The published IPA requires user signing; actual MFi accessory acceptance is not established by CI. MFi secrets are not bundled. The existing native on-device identity import path remains available. Historic credential remediation remains recommended separately, not a gate for a credential-free unsigned package.

- Version 1.0.0, build 370, tag v1.0.0, asset Axilane-1.0.0.ipa.
- Main push or manual unsigned IPA release workflow; other branches validate only.
- Existing releases are not overwritten. Increase the three-part version and internal build together for subsequent releases.
- NinebotDash license and NOTICE are retained with the release; source provenance and asset restrictions remain applicable.
- Latest validated Main before this change: 4ed8af6cd68082fdd6c99dd93404c5bb5b6a839b, Actions 47755120800.
- First live publication must be verified in GitHub Releases before enabling the application updater. No claim of successful publication yet.
