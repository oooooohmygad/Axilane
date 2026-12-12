# NinebotDash instrument integration in Polaris

The Polaris adapter can run with a model client that supports the `code-composition` stdio MCP or with the same portable workflow through its JSON CLI. The client supplies the model, Git worktree, GitHub access and test execution. The standard MCP server owns plan analysis and task state.

## Resolve the candidate

Fetch `origin/main`, then run `python3 tools/integration/prepare_instrument_task.py` from the checkout. The adapter reads the Polaris sync, contract and complete runtime pins from the fetched commit, resolves the official non-preview release and returns `status`, `release` and a portable task `spec`.

- For `already_current`, verify the runtime at the existing pin. If no changes are necessary, record `verified_no_change` after checking the remote commit and evidence.
- For `integration_review_required`, compare the pinned baseline with the resolved target. Review the source and asset terms, preserve the upstream license and notice, and adapt the full runtime via the existing Polaris integration. Maintain the action boundaries and construction rules in `AGENTS.md`.

In a model client, call `get_workflow_definition`, then `start_workflow_task` with the returned `spec` and persist the task ID. Use `get_workflow_task` to resume and `record_workflow_event` to attach actual evidence. In Codex, the project skill and subagent profiles in this repository provide the same execution instructions. Other clients can use the MCP definition or the `definition`, `start`, `get` and `record` CLI commands and map the roles onto their own agents.

## Evidence and promotion

- `stable_source`: official release and commit, with matching runtime/sync/contract pins at the final candidate.
- `portable_contracts`: `bash PolarisIntegration/run_portable_contracts.sh`.
- `full_runtime_compile`: `bash PolarisIntegration/validate_full_runtime.sh --acknowledge-private-evaluation`, or the successful **Polaris full upstream runtime compile** GitHub workflow for the exact candidate. For an onboarding-only change outside its PR path filters, dispatch the existing workflow explicitly on the integration branch if local tooling cannot compile it.
- `protected_upstream`: trusted GitHub upstream protection result for the integration PR. For an unchanged verification, compare the pinned commit to the same confirmed remote commit using the existing protection script.
- `independent_review`: an independent reviewer’s verdict on the exact candidate, including the scope, source provenance and any release or policy impact.

For changes, keep the work in a reviewed PR and retain the repository's existing merge rules. Promote only with explicit authorization for the run. Confirm the PR and merge commit via GitHub. Device, visual and distribution validation have distinct evidence when required. This workflow does not enable automatic merges of scheduled upstream candidates or issue releases.

The trusted upstream check treats `Sync/` and `PolarisIntegration/` as protected for `integration/` branches. A future genuine repin may need the repository's separately authorized reviewed promotion. Keep a protection failure recorded on the task and retain the PR for review.
