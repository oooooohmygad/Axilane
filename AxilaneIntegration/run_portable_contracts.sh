#!/usr/bin/env bash
# Pure Swift host-boundary checks; works on Linux/macOS, no upstream fetch,
# Apple frameworks, credentials, signing, hardware or release.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
sources=(
  Axilane/Features/Dashboard/DashboardTelemetry.swift
  Axilane/Customizations/Projection/ProjectionPerformanceContracts.swift
  Axilane/Customizations/Dashboard/BatteryRelay.swift
  Axilane/Features/Dashboard/ProjectionSessionGate.swift
  Axilane/Features/Dashboard/InstrumentPeripheralOwnership.swift
  AxilaneIntegration/Tests/DashboardContractsTests.swift
)
python3 AxilaneIntegration/test_customization_overlay.py
swiftc --version
for source in "${sources[@]}"; do
  printf '%s %s\n' "$(git hash-object "$source")" "$source"
done
swiftc -swift-version 5 "${sources[@]}" -o "$WORK/contracts"
"$WORK/contracts"

# Golden lithium captured-frame regression; no CoreBluetooth or hardware required.
swiftc -swift-version 5 Axilane/Customizations/Device/HuangjinProtocol.swift Axilane/Customizations/Device/HuangjinDiscovery.swift AxilaneIntegration/Tests/HuangjinProtocolTests.swift -o "$WORK/huangjin"
"$WORK/huangjin"

# Exercise the actual host device coordinator against deterministic store/transport stand-ins.
swiftc -swift-version 5 Axilane/Customizations/Device/DeviceIconCatalog.swift Axilane/Customizations/Device/DeviceConnectionLifecycle.swift AxilaneIntegration/Tests/DeviceConnectionLifecycleTests.swift -o "$WORK/device_lifecycle"
"$WORK/device_lifecycle"

# Phone navigation symbol identities remain stable across design refactors.
swiftc -swift-version 5 Axilane/Customizations/Design/MainTabIconCatalog.swift AxilaneIntegration/Tests/MainTabIconCatalogTests.swift -o "$WORK/tab_icons"
"$WORK/tab_icons"

# Foreground charging request single-flight and vehicle-switch cancellation.
swiftc -swift-version 5 Axilane/Customizations/Charging/ChargeRefreshCoordinator.swift AxilaneIntegration/Tests/ChargeRefreshTests.swift -o "$WORK/charge_refresh"
"$WORK/charge_refresh"

# Real battery parser and live-SOC source precedence (no cloud credentials).
swiftc -swift-version 5 Axilane/Core/BatteryInfo.swift Axilane/Customizations/Charging/ChargeBatteryFusion.swift AxilaneIntegration/Tests/ChargeBatteryFusionTests.swift -o "$WORK/charge_battery"
"$WORK/charge_battery"

# Apple Pro shared design palette contrast, independent of iOS framework rendering.
swiftc -swift-version 5 Axilane/Customizations/Design/AppleProPalette.swift AxilaneIntegration/Tests/AppleProPaletteTests.swift -o "$WORK/apple_pro_palette"
"$WORK/apple_pro_palette"

# Non-destructive one-time axilane.* -> polaris.* UserDefaults migration.
swiftc -swift-version 5 Axilane/Branding/PolarisStorageMigration.swift AxilaneIntegration/Tests/PolarisStorageMigrationTests.swift -o "$WORK/polaris_migration"
"$WORK/polaris_migration"

# Reject invalid or truncated GLB downloads and prevent chase windows crossing ride breaks.
swiftc -swift-version 5 Axilane/Features/Vehicle/GLBContainer.swift Axilane/Features/Ride/ReplayRouteWindow.swift Axilane/Features/Ride/ReplayProgressPrediction.swift AxilaneIntegration/Tests/ReplayRenderingContractsTests.swift -o "$WORK/replay-rendering"
"$WORK/replay-rendering"
