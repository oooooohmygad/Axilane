#!/usr/bin/env bash
# Pure Swift host-boundary checks; works on Linux/macOS, no upstream fetch,
# Apple frameworks, credentials, signing, hardware or release.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sources=(
  JiheDrive/Features/Dashboard/DashboardTelemetry.swift
  JiheDrive/Features/Dashboard/ProjectionSessionGate.swift
  JiheDrive/Features/Dashboard/InstrumentPeripheralOwnership.swift
  AxilaneIntegration/Tests/DashboardContractsTests.swift
)
swiftc --version
for source in "${sources[@]}"; do
  printf '%s %s\n' "$(git hash-object "$source")" "$source"
done
swiftc -swift-version 5 "${sources[@]}" -o "$WORK/contracts"
"$WORK/contracts"
