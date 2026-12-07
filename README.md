# Axilane

Axilane is a private iOS integration project combining the original vehicle/device/profile and CarPlay functionality with a native instrument and theme engine.

- Phone visual style: Color Bento.
- Application structure: original jihe-drive-ios reference pages.
- Instrument tab: NinebotDash reference pages; CarPlay entry under 车辆与导航.
- Xcode project/scheme: Axilane; extension target: AxilaneWidget.
- Development branch: axilane/bootstrap. Builds are for private evaluation only.
- Product update and publication are disabled until an independent release source, signing/MFi requirements and distribution authorization are verified.

See [integration notes](AxilaneIntegration/README.md), [maintenance instructions](Sync/README.md), and [design and safety rules](AGENTS.md). The upstream names remain accurate in provenance and sync configurations. See [disclaimer](DISCLAIMER.md).

## Independent repository
Development now takes place exclusively in [oooooohmygad/Axilane](https://github.com/oooooohmygad/Axilane), a private repository. The original source main is preserved as `jihe-baseline` at `5b882896156e21ae61b8ac403faae420bd3bf78d`; the original 91 fusion commits were imported at `77e53fc84b15b4178ff545cadffb3ebb3cfa127b`. Existing target main is preserved. The source repository and its original branches are not release targets. Release and automatic update endpoints remain disabled pending independent distribution authorization and signing/MFi configuration; private GitHub releases cannot be assumed anonymously downloadable.

## Existing build secrets
The repository owner confirms the three `AXILANE_MFI_*` and three `AXILANE_ANDROID_*` Secrets already exist in Axilane and were not deleted. Exact names are recorded in `Sync/upstreams.json`. The manual MFi secret preflight checks presence only, without checkout, decoding, printing or artifact upload. The workflow must be available on the default branch before normal workflow_dispatch use. Actual MFi identity/signing and distribution validation remain pending; no unsigned or public release is enabled. Android credentials are not accessed by iOS CI.

## Native MFi identity self-test
The manual MFi preflight now compiles the real CPAccessoryIdentity and KeychainStore application sources on macOS without secrets, then supplies the three existing AXILANE_MFI_* variables only to the isolated self-test executable. It decodes Base64 strictly, uses the existing Security.framework initializer and challenge signature verification, never reads the tracked identity resources or Keychain, and produces no credential files or artifacts. This supersedes the presence-only check above. It is not certificate-chain trust validation, actual CarPlay negotiation, Apple signing or IPA packaging. The workflow is not yet on the default branch; no runner result is available. The latest full runtime (47738562065) and MCP (47738561920) jobs both failed before any recorded steps; underlying CI failure remains unconfirmed. Android secrets are not accessed. Release stays disabled.

## Public visibility preparation (not yet approved for publication)
The owner requested a public Axilane repository. The three legacy accessory identity resources have been removed from the development branch tip and the directory is ignored; the identity verifier rejects tracked resources in that directory. This does not remove historical objects, including the imported baseline and other reachable commits. Keep the repository private until a complete history/refs/PR and credential review is completed and redistribution rights for the original private source and third-party assets are confirmed. The original source repository is untouched, all six existing Secrets are preserved, and no IPA or release is enabled. Do not treat a clean current tree as a safe public history.

## Canonical integrated build
The complete runtime is the only Axilane integration build. On macOS, run `bash AxilaneIntegration/validate_full_runtime.sh --acknowledge-private-evaluation`; the full-runtime PR workflow uses exactly the same path. Plain XcodeGen generation without the runtime is intentionally rejected by MainTabView's compile-time guard. The previous host-only and native-preview workflows are manual regression lanes with explicit AXILANE_REGRESSION_BUILD, not deliverable applications. No original feature algorithms or credentials changed. Private evaluation only; full compile, physical acceptance and publication remain pending.

## GitHub-only build and release preparation
The owner prefers GitHub Actions rather than local macOS compilation. The cloud iOS release candidate workflow triggers on trusted `axilane/bootstrap` pushes (private repository only). It runs the original MFi credential pairing self-test with the existing three named Secrets, then generates the complete pinned runtime and builds the Release configuration for a physical iOS target, verifying app and widget identity and bundled theme resources. It never embeds or uploads MFi credentials. Device compilation is not a signed IPA or an actual Release. Publication is blocked pending runner recovery, distribution permission, and independent app signing/authorized accessory credential provisioning. Current CI logs for full runtime 47741564814 and MCP 47741564913 were unavailable (jobs have no recorded steps; log requests return BlobNotFound). No local compilation required of the owner; check repository Actions and account runner/billing availability.

## Public repository transition
The repository owner changed Axilane to public. The cloud device compile now supports trusted pushes to the integration branch regardless of visibility. Public CI does not consume MFi credentials; the credential self-test is restricted to private evaluation with explicit remediation confirmation. The historical credential files were not purged before the visibility change: treat the historical private key as exposed, arrange revocation/replacement through the authorized issuer, review any related credentials and purge historical refs/PR objects. Do not publish an IPA or enable Release until credential remediation, distribution rights and app signing are verified. The six existing Secret names are unchanged; no secret values have been read or modified. Public device compilation is not MFi validation or a release.

## Independent history candidate
The `axilane/independent-history` branch is based on the original Axilane main, with an integration snapshot identical to the tree compiled successfully in GitHub Actions run 47743294573. The independent history preserves existing upstream provenance, copyright and notices; the new commit describes the integration import, not authorship of upstream code. Cloud device validation now targets this branch and main, with no public credential access. Old imported branches and PRs remain, so historical credential purge and contributor-cache cleanup have not been achieved. Publication remains disabled pending rights, credential remediation, signing and review.

## Independent first release version preparation
Main was promoted at 28dd61f55e27 after all six candidate CI checks passed. The first planned Axilane version is 1.0.0, internal build 370 (incremented from imported 369 to preserve monotonic build ordering), tag v1.0.0, Release title Axilane v1.0.0, asset Axilane-1.0.0.ipa. The disabled updater parser now expects the three-segment tag, matching asset name, and positive build number inside the existing Axilane build metadata comment. This prepares metadata only; no tag, IPA or publication is enabled. The independent candidate must compile again after the version change. Credential exposure remediation, distribution rights, signing, and physical validation remain pending.


## Current release handoff

See [Axilane v1.0.0 release handoff](AxilaneIntegration/RELEASE_HANDOFF.md) for current verified CI evidence and remaining owner-controlled prerequisites. Older build notes above are historical.


## Current unsigned self-signing release policy (2026-12-07)

The owner explicitly requested restoring unsigned IPA distribution with user self-signing. Main builds publish verified unsigned IPA, SHA256SUMS and upstream license/notice after validation; existing release versions are never overwritten. MFi private keys are not bundled. This supersedes older publication-disabled notes. See [release handoff](AxilaneIntegration/RELEASE_HANDOFF.md). The app updater remains isolated until the live release is verified.


## Axilane 1.0.1 (build 371)

Identity import uses Files > On My iPhone > Axilane > IdentityImport. Donation and partner content is removed. Application and Widget source directories now use Axilane names. Updates and version history use only the Axilane GitHub Releases repository. The first release v1.0.0 is published; this patch will be released after cloud validation. Existing storage/protocol compatibility is preserved where required. No accessory private keys in the IPA.
