---
name: axilane-instrument-integration
description: Use for an explicitly requested NinebotDash instrument update or stable-release verification in Axilane, from source analysis through validated PR and separately authorized promotion.
---

# Axilane instrument integration

Read the repository's `AGENTS.md` and [instrument workflow](../../../tools/integration/README.md). Use the standard `code-composition` MCP tools or the same workflow task contract through the CLI. The task can be resumed from its identifier and verified remote state.

1. Fetch Axilane `main` and run `python3 tools/integration/prepare_instrument_task.py`. Use the resolved stable release, exact upstream and host commits, and emitted task specification.
2. Delegate independent research to the `upstream_analyst` and `host_analyst` subagents. Wait for both before recording analysis and planning. Give the main implementation agent ownership of the integration worktree.
3. For changed upstream code, review the upstream diff, dependency and rights boundaries, existing runtime closure and patch anchors. Plan against existing owners of instrument data and lifecycle. Preview conflicting text when useful. For an already installed stable release, verify the runtime without repinning or creating an empty source PR.
4. Validate the candidate checkout using the repository commands in the workflow guide. Delegate independent candidate review to `integration_reviewer`. Record evidence for the exact candidate and track the existing PR by its recorded identifier.
5. Owner-requested promotion uses a reviewed PR and existing GitHub rules. Wait for the trusted upstream protection result and all applicable checks. Report a required approval or repository policy block on the task. Confirm the PR's merge and its commit's presence on remote `main` before recording completion.
