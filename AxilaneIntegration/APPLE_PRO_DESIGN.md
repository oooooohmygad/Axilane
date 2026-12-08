# Axilane Apple Pro — approved design direction

Owner selected the hybrid: Apple-native layout and SF Symbols, titanium sage light appearance, graphite / ice blue dark appearance. This is a staged migration, not a new navigation or device protocol.

## Source of truth
- Axilane/Customizations/Design/AppleProPalette.swift: numeric semantic colours; portable contrast contracts.
- Axilane/Customizations/Design/AppleProColors.swift: adaptive SwiftUI colours, shared explicitly with widget extension.
- Axilane/Customizations/Design/AppleProSurfaces.swift: solid data card treatment.
- Existing Bento and Theme APIs remain compatibility bridges; native phone chrome is adapted at build time via AxilaneIntegration/apple_pro_design.py.
- Never change upstream vehicle/dashboard render assets, telemetry, transport, MFi, signing, or version configuration for visual work.

## Stage 1 (this change)
Shared colours, adaptive typography, card/metric surfaces, vehicle power action treatment, native/fallback glass tabs, widget palette, charge activity accent and generated native instrument phone chrome.
Retain existing SF Symbols catalog, commands, data bindings, navigation destinations and sheet routes. Previous controller/diagnostics/charging fixes from PR #30 remain in the stack.

## Remaining visual acceptance
Audit and redesign individual page compositions (vehicle, device and every device detail, instrument, CarPlay, account, login, auxiliary sheets, widget sizes, Live Activity), icon consistency, accessibility at larger text sizes, contrast in real materials and custom states, layout screenshots on supported devices, dark appearance and reduced motion. Review app icon and launch artwork separately; no change to licensed dashboard themes. Validate true hardware, charging and CarPlay state before release. Avoid claiming full UI migration merely from shared tokens.

## Stage 2 (this change)
Actual page composition: vehicle control/information grouping and labelled side actions; device list section header and 44pt header actions; Mine native grouped rows with seat binding and diagnostic order; login solid form surface and selected-state semantics; CarPlay header and primary action. All existing routes, scanning, projection and authentication logic retained. Still requires per-page detail and accessibility screenshots; no new release.
