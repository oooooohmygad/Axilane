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
