# Phase 0 — isolated integration
The app remains unchanged until native integration has been reviewed and built.
## Integration sequence
1. Capture clean source commits and authorized branding assets.
2. Introduce an adapter around the existing BMS and meter Stores; source, timestamp, freshness and units travel with each reading.
3. Integrate authorized NinebotDashCore renderer, registry, themes and screen profiles. Keep the upstream module boundary; never reimplement themes with placeholders.
4. Host the two dashboard pages inside the existing .mirror tab while keeping the raw tab identity for existing lifecycle observers. CarPlay opens the original MirrorView. Coordinate resource ownership and back/foreground lifecycle.
5. Apply Color Bento phone tokens without changing original vehicle, device or profile layout. Preserve vehicle backgrounds and 3D interactions.
6. Verify native pixel output, negotiated PXC resolution and encoder dimensions. Ninebot models require manual selection when detection is not reliable. Verify the five upstream registered profiles: 1024x480, 1600x770, 480x272, 848x480, 1024x600; experimental support remains experimental.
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

## Phase 3.2 — opt-in native preview
The default project.yml remains unlinked. For an operator-authorized private evaluation, use a separate clean checkout of NinebotDash at the pinned commit and run:

```sh
python3 AxilaneIntegration/prepare_native_preview.py --upstream /absolute/path/NinebotDash --acknowledge-private-evaluation
```
This generates a local Xcode project with a local NinebotDashCore package; ordinary xcodegen generate restores the default dependency-free configuration. The conditional NativeDashboardPreview uses actual upstream renderer and DemoRideSimulator with three selected built-in themes and five manually selected upstream models. It is not live vehicle telemetry or casting. The whole upstream package may contain other theme assets even when not exposed in this UI. Do not archive, sign, distribute or use this evaluation project as a product build. The acknowledgement is an operator confirmation, not a license grant. Authorization for combined distribution remains unresolved.
An isolated macOS CI job builds only the public engine with our small smoke harness (not the combined private app). It checks 3 themes x 5 registered model profiles (15 cases), without starting network projection or publishing artifacts. A passed smoke test would not establish visual quality or real hardware compatibility. Conditional iOS app compilation still requires an approved local preview build.

## Model catalog correction
The two previously listed extra hardware entries are withdrawn per operator correction. The model picker, QA matrix and maintenance contract must use only the five actual upstream registered models. A dimension mentioned in protocol code does not establish a hardware model or supported product. Preserve upstream resolution negotiation; new catalog entries require explicit evidence and review, never inference from a resolution. No hardware support claim follows solely from a pixel-buffer test.

## Phase 3.3 — shared theme selection
The opt-in private preview now reads the full upstream theme registry metadata directly. Favorites, source categories and style filters reuse upstream metadata/codec. The instrument host owns one theme store; inspecting a gallery item does not change the applied theme until the explicit apply action succeeds. Only cyber, daylight and track are renderable at this stage; other entries are metadata-only pending review. No placeholder thumbnails are generated. Rendering stops when the scene is inactive or the user switches tabs, and uses a serial actor to avoid simultaneous renderer access. Local model, applied theme and favorites persist across launches. The instrument preview always uses the applied theme. No live speed, casting or full settings yet. The smoke workflow tests the actual selection policy against the pinned public engine; it does not compile the conditional combined iOS views. The MCP dashboard-contract resource exposes the five-model catalog, preview limits and validation state. Do not infer authorization from catalog membership.
