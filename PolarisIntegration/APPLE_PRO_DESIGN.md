# Polaris Apple Pro — approved design direction

Owner selected the hybrid: Apple-native layout and SF Symbols, titanium sage light appearance, graphite / ice blue dark appearance. This is a staged migration, not a new navigation or device protocol.

## Source of truth
- Polaris/Customizations/Design/AppleProPalette.swift: numeric semantic colours; portable contrast contracts.
- Polaris/Customizations/Design/AppleProColors.swift: adaptive SwiftUI colours, shared explicitly with widget extension.
- Polaris/Customizations/Design/AppleProSurfaces.swift: solid data card treatment.
- Existing Bento and Theme APIs remain compatibility bridges; native phone chrome is adapted at build time via PolarisIntegration/apple_pro_design.py.
- Never change upstream vehicle/dashboard render assets, telemetry, transport, MFi, signing, or version configuration for visual work.

## Stage 1 (this change)
Shared colours, adaptive typography, card/metric surfaces, vehicle power action treatment, native/fallback glass tabs, widget palette, charge activity accent and generated native instrument phone chrome.
Retain existing SF Symbols catalog, commands, data bindings, navigation destinations and sheet routes. Previous controller/diagnostics/charging fixes from PR #30 remain in the stack.

## Remaining visual acceptance
Audit and redesign individual page compositions (vehicle, device and every device detail, instrument, CarPlay, account, login, auxiliary sheets, widget sizes, Live Activity), icon consistency, accessibility at larger text sizes, contrast in real materials and custom states, layout screenshots on supported devices, dark appearance and reduced motion. Review app icon and launch artwork separately; no change to licensed dashboard themes. Validate true hardware, charging and CarPlay state before release. Avoid claiming full UI migration merely from shared tokens.

## Stage 2 (this change)
Actual page composition: vehicle control/information grouping and labelled side actions; device list section header and 44pt header actions; Mine native grouped rows with seat binding and diagnostic order; login solid form surface and selected-state semantics; CarPlay header and primary action. All existing routes, scanning, projection and authentication logic retained. Still requires per-page detail and accessibility screenshots; no new release.

## Stage 3 (this change)
Common device detail stack and section hierarchy in protection-board/shared meter, individual ZX/BlueBabe/DL meter screens, charger, Dianjing instrument, headlight, daytime lamp, controller and dashcam. Existing store bindings, commands, polling lifecycle, previews and diagnostic/settings routes are unchanged. Fallback dashboard selector uses Apple Pro colours. Native instrument page chrome was already adapted in Stage 1; native theme gallery layouts and real-device verification remain pending. Host view seams added to upstream protection policy. Main's reviewed functional fix is integrated by ancestry with no content changes from Main beyond the UI branch.

## Stage 4
Theme filter styling and gallery spacing, native instrument settings cards, CarPlay settings groups, dashcam file filters and configuration groups, disclaimer typography, graphite launch background and Apple Pro contour animation. Existing logo asset and AX geometry retained pending visual review; no change to actual renderer or device commands. Verify complete runtime and screenshots before release.

## Stage 5
Widget-only shared status colours, adaptive layout of vehicle image columns and more legible control surfaces, Polaris header branding. Charge Live Activity now visibly distinguishes stale data across compact, expanded and lock screens; previous SOC is explicitly labelled, old current/power/range and active progress hidden. Static progress bar replaces decorative periodic pulse; ActivityKit ETA remains system timer driven. Cast activity uses matching graphite/ice blue and stops showing elapsed timer when stale. Global sheet header uses scalable title and larger close target. No provider, AppIntent, ActivityKit sync or protocol change. Existing logo bitmap remains unchanged.

## Stage 6
Vehicle battery detail uses adaptive solid card and semantic progress color instead of old saturated blue gradient and decorative repeating pulse. Tire history filters, vehicle picker, message inbox, settings and sign-in typography adopt Apple Pro. Device card icons now use the existing SF Symbol catalog uniformly, including the dashcam. No data, permissions, account actions, polling or device commands changed. App icon bitmap remains unchanged pending binary visual verification.

## Stage 7
Recolor the original AX polygons using canvasDark, accentDark and chargeDark from AppleProPalette. Generate identical opaque 1024px RGB icon and active BrandMark, retain exact original contour coordinates, and verify raster, vector and launch background consistency via the portable identity audit. Historical imported artwork is not modified. Real-device appearance and all-page visual acceptance remain unverified.

## Controller scan correction (post 1.0.5)
The controller category shares the host scan status and empty card, with a refresh token and a 15-second native scan window; no simultaneous host and controller discovery. The single controller brand protocol card opens the entire original controller settings form directly after scan dismissal, including original controls, brand selection, device name, connection, speed calibration and guide. Native results retain protocol matching and selection; the separate settings row is removed from discovery. The connected-device overview remains available from Devices. No protocol or MFi changes. Physical controller and scan lifecycle acceptance pending.
