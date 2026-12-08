# Maintenance foundation (Phase 1.2)
Run from repository root with Python 3.11+ and Git:
```sh
python3 -m unittest discover -s Sync -p 'test_*.py'
python3 Sync/maintenance.py check_upstream ninebot
python3 Sync/maintenance.py check_upstream jihe
python3 Sync/maintenance.py list_reports ninebot
python3 Sync/maintenance.py get_report REPORT_ID
python3 Sync/maintenance.py list_candidates REPORT_ID
python3 Sync/maintenance.py plan_integration REPORT_ID CANDIDATE_ID
```
Default SQLite file: ~/.axilane/observations.sqlite3. Back up using SQLite's backup API. Keep it private, outside the checkout. A local DB persists across CLI invocations, but Actions runners are ephemeral; their current JSON artifacts expire after 30 days. Remote-to-local artifact import, durable remote ledger, decision history and feature supersession are not implemented. IDs identify exact report contents and grouped change candidates, not verified features or permissions. A digest detects corruption, not adversarial modification of the whole database. The service must own the DB and access permissions.
```sh
python3 Sync/protection.py --repo . --baseline REVIEWED_FULL_COMMIT --candidate CANDIDATE_FULL_COMMIT
```
Run protection from independently trusted code, with a reviewed baseline SHA provided by the orchestrator, never by an untrusted candidate or model. It reads Git objects and baseline rules, detects protected path adds/deletes/content/mode changes, does not approve exceptions, and does not validate runtime behavior. It is not yet an enforced merge gate. Changes to policy require separate review before pinning a new baseline.
MCP adapter: exposes only the five read-only/observation operations declared in mcp-tools.json. The JSON contract is transport-neutral; an MCP server must wrap non-object outputs in an object for structuredContent and validate requests. No raw shell, arbitrary URL, source write, approval, merge, credential or publish operations. The local stdio adapter is implemented. It has no remote HTTP listener and must be installed by the trusted local operator.

## Local MCP setup (v0.2.0)
From a reviewed private checkout:
```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r Sync/requirements-mcp.txt
.venv/bin/python Sync/mcp_wire_test.py
```
For any stdio-compatible MCP host, configure command as the absolute path to .venv/bin/python and args as the absolute path to Sync/mcp_server.py. Optional host env AXILANE_LEDGER_PATH selects the private SQLite location. Only an operator with authorized upstream access may configure JIHE_UPSTREAM_READ_TOKEN; never place tokens in prompts, tracked config or logs. No automatic activation in a client's settings.
The SDK and jsonschema direct dependency versions are pinned; transitive dependency locking/audit is still required before production. The protocol CI runs without repository secrets and uses fixture data. Public releases and actual remote observations are not exercised by this wire test.

## Phase 1.4 additions
Local operator preference history:
```sh
python3 Sync/decisions.py record REPORT_ID CANDIDATE_ID deferred --reason "Review after device tests"
python3 Sync/decisions.py history REPORT_ID CANDIDATE_ID
```
These are preferences, not signed approvals. They remain outside MCP write tools and never permit code integration. History is scoped to exact report/candidate; cross-head feature reconciliation is not implemented.
The trusted upstream protection workflow is defined for integration/* PRs after the reviewed base contains it. It checks out only base code, fetches candidate Git objects without executing them, and verifies the exact observed SHA. No branch ruleset or required status is configured by this change; do not treat it as enforced yet. Do not use it for general bootstrap PRs that intentionally alter protected paths.
Long-term cloud report persistence and artifact ingestion remain pending. Local SQLite history is independent of the current 30-day Actions artifacts.

## jihe-drive-ios synchronization paused by owner
The private source is not currently authorized. The source configuration has sync_enabled=false; both source and release observations return paused without network requests or reading JIHE_UPSTREAM_READ_TOKEN. Existing history stays readable, but new integration plans from that source are blocked. The jihe workflow has no schedule and runs local policy/tests only. NinebotDash remains enabled at its existing six-hour schedule (scheduled execution needs the workflow on the default branch). When the owner obtains authorization, explicitly verify read-only source access and pin an approved source baseline, then enable jihe in the configuration, restore the saved cron and the reviewed discovery workflow, and update pause-specific tests. Do not infer access from release metadata, automatically resume or acquire credentials from unofficial sources. No automatic merge or release.

Resume workflow preserved verbatim as an inactive template at Sync/templates/jihe-sync-resume.yml. It must be reviewed before restoration; it is not an active Actions workflow. Identity scan reports all matching source paths without printing their contents.

## Repository cutover
The private product repository is now oooooohmygad/Axilane. All MCP integration targets and future code changes must be in that repository. `base.repo` remains original source provenance, not a write destination; `identity.project_repository` identifies the product target. Preserve `jihe-baseline` as an immutable reference, use `axilane/bootstrap` for integration, and leave main unchanged until validation and reviewed promotion. Both upstream identifiers and the jihe pause remain unchanged. No GitHub Secrets migrate with a Git push. Scheduled workflows remain inactive until their reviewed definitions reach the default branch. Release and update endpoints stay disabled.

## Local customization preservation (device/UI refinement)
The protected path set now includes the shared controller scan UI, device names and glyphs, Huangjin parser, owner WeChat reward view and image catalog, and CarPlay overlay/settings. Discovery classification consults the reviewed local path rules before general risk heuristics; candidate renames check both paths. The product-path regression tests exercise the actual policy and Git-tree overwrite rejection. Keep local changes on reviewed Axilane branches; import upstream changes into the pinned runtime/adapter boundary rather than replacing host files wholesale. A protected-file difference is a review blocker for upstream imports, not an automatic resolution or permission to overwrite. Existing six-hour Ninebot checks, private Jihe pause and owner-managed build rules are unchanged. The trusted protection workflow is still scoped to integration/* PRs; branch protection must be configured separately if enforcement is desired.

## Physical isolation of projection customizations
The reviewed projection replacements are tracked separately at `Axilane/Customizations/Projection/`. The original four inherited files remain at their pre-optimization Main contents, and XcodeGen excludes exactly those originals. `AxilaneIntegration/CustomizationOverlay.json` pins the reviewed original blobs; the identity check fails on drift. An upstream candidate affecting a replaced file must be reviewed and ported before the pin is updated. Do not blindly overwrite the local implementation or silently mask an upstream fix. This is the first isolation migration, not a claim that all historical Jihe modifications are isolated. Existing Ninebot pinned generation and Jihe pause remain unchanged.

The performance contracts and native battery relay now live in separately registered local-owned Swift files. The manifest validator checks unique mappings, exact Swift exclusions, original blob drift, path protection, and that every local Swift file is registered and included. The portable suite runs eight synthetic boundary regression tests before compiling Swift. The current replacements remain full-file integration seams; reduce them to narrow adapters when the authorized clean upstream is available, rather than discarding newer upstream behavior.

The Core Image and Core Video resource implementation is extracted into `Axilane/Customizations/Projection/ProjectionRenderResources.swift` (no CarPlay or Ninebot transport dependency). Both project generators call the same manifest validator before staging or generating, so direct generator use cannot silently bypass the isolation check. Four file-level replacement seams remain; the clean Jihe source is still unavailable.

The HUD view is now separate from `BMSOverlayBurnIn.swift`; canvas geometry and immutable placement caching are independent of both transport implementations. Portable tests cover the unchanged four-corner and custom-point placement math. This extraction does not remove the four existing full-file replacement seams or certify visual/device acceptance.

Device isolation begins with the Foundation-only Golden lithium protocol decoder. The existing file is preserved and pinned as a historical product baseline, while the byte-identical local copy is the active compiled source and captured-frame test input. The legacy path is not a verified pristine upstream file. The geometry contract uses explicit scalar equality for Foundation-only macOS tests.

Golden lithium discovery and captured GATT compatibility policy now live in `HuangjinDiscovery.swift`, and the existing reading conversion in `HuangjinTelemetryAdapter.swift`. The host retains only dispatch at these extracted points. The existing BMS brand enum and BLE lifecycle are still historical integration seams, not pristine upstream. Ten portable discovery regression assertions are added. No new device writes or changes to the captured decoder.

Controller card, native scanner presentation and shared-style scan entry have been extracted into `ControllerDeviceViews.swift`. Host page seams retain routing and the mutually exclusive scanner handoff; the original native controller client and its calibration/connection behavior remain unchanged. This is a presentation extraction, not a claim of clean Jihe source separation.

Native battery presentation (status, disconnect, fresh summary and source settings) and the compatible battery scan entry are extracted into `BatteryDeviceViews.swift`. The host keeps navigation and scan handoff, and the native runtime keeps connection ownership. The existing card metrics, settings labels and one-second presentation cadence are retained.

## Dual-upstream conflict regression

Offline fixtures exercise the actual registered replacement and local-module paths against real Git commits for both source labels. They check protected overwrites, deletion/rename, newly added local files, executable-mode changes, candidate policy tampering, and an unrelated feature that passes the path-only gate. Discovery classifies known legacy Jihe product-directory aliases without changing the original reported paths. The build manifest gate also rejects directory/glob exclusions, unquoted exclusions, duplicate app source roots, and missing replacement files. These fixtures do not demonstrate compatibility with the inaccessible current Jihe source or approve a Ninebot pin change. The trusted integration/* workflow is not a required branch status unless separately configured.
