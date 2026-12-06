# Phase 0 — isolated integration
The app remains unchanged until native integration has been reviewed and built.
## Integration sequence
1. Capture clean source commits and authorized branding assets.
2. Introduce an adapter around the existing BMS and meter Stores; source, timestamp, freshness and units travel with each reading.
3. Integrate authorized NinebotDashCore renderer, registry, themes and screen profiles. Keep the upstream module boundary; never reimplement themes with placeholders.
4. Host the two dashboard pages inside the existing .mirror tab while keeping the raw tab identity for existing lifecycle observers. CarPlay opens the original MirrorView. Coordinate resource ownership and back/foreground lifecycle.
5. Apply Color Bento phone tokens without changing original vehicle, device or profile layout. Preserve vehicle backgrounds and 3D interactions.
6. Verify native pixel output, negotiated PXC resolution and encoder dimensions. Ninebot models require manual selection when detection is not reliable. Verify 1024x480, 1024x484, 2048x968, 1600x770, 480x272, 848x480, 1024x600 as supported by actual upstream protocol and hardware; experimental support remains experimental.
7. Build and test against both pinned upstream baselines, including real hardware before release.
No source code or theme assets are imported in this phase. The original app is still the baseline.

## Phase 2 status — native shell
- Original Axilane AppIcon and BrandMark activated from the hash-verified staging copy. Native launch overlay runs once per process, after a real UIWindowScene is attached. Display name changed; internal targets, bundle IDs and signing remain unchanged.
- Phone chrome: existing semantic Theme uses Bento surfaces; the four-tab capsule uses the original cached host approach on all supported iOS versions. Verify iOS 26 safe areas, device-detail navigation, hidden CALayer handling, accessibility and CarPlay lifecycle on real devices.
- DashboardEntryView is an intentionally incomplete host, with two segments (仪表 / 主题) and the existing CarPlay under 车辆与导航. MirrorView stays mounted, with visibility and hit testing controlled by the host. There is no NinebotDash renderer, theme gallery, auto-resolution, full dashboard settings, or new casting session yet. No generic fake preview. Do not claim native NinebotDash fusion.
- The old product updater is disabled until an independently authorized private distribution configuration exists. Its source-monitoring counterpart in Sync is unchanged. Do not simply enable the inherited GitHub/Gitee download configuration.
- Next: verify native compilation and device lifecycle, obtain compatible source/asset permissions, then integrate the actual NinebotDash package and telemetry/session contracts. All changes remain on private staging; do not merge or distribute before gates are satisfied.

## Phase 3.1 — telemetry and source contract
The dashboard now reads existing BMS and three meter stores (BlueBabe, ZX, DL) without creating a BLE session or additional polling. BMS published timestamps are invalidated on attach, deactivate and clear. Fresh connected BMS wins; otherwise the newest fresh connected meter. No cross-device field merging; missing optional meter values stay nil, BMS fields still depend on the original parser's defaults. Meter timestamps follow existing store semantics. Current/power sign convention needs per-protocol hardware verification. The phone page exposes actual battery percentage and voltage; it does not yet drive a native theme.
ProjectionSessionGate provides exclusive leases and rejects stale releases. It is deliberately not connected to transport start/stop until cleanup and session ownership are verified; do not claim active casting mutual exclusion. Swift contract tests are added to the iOS validation workflow.
NinebotDashContract.json pins the source interfaces. No third-party module or theme asset has been copied or linked in this phase. Review GPL obligations, NOTICE attribution, third-party theme rights and base source permission before combined distribution. Keep original author attribution and theme credits. Private development is not evidence of distribution rights.
