#!/usr/bin/env python3
"""Build-only migration of the entire pinned NinebotDash iOS runtime.
No upstream scripts, credentials, original App entry or publication.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from apply_transport_overlay import apply as apply_transport_overlay

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
LOCK = json.loads((HERE / "FullRuntimeLock.json").read_text())

def git_blob(data):
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()

def replace_once(text, before, after):
    if text.count(before) != 1:
        raise ValueError("Host anchor changed: " + before[:100])
    return text.replace(before, after, 1)

def adapt_content(text):
    text = replace_once(text, "struct ContentView: View {", """struct ContentView: View {
    let onCarPlay: () -> Void
    init(onCarPlay: @escaping () -> Void, hostBattery: AxilaneHostBatteryFeed, hostProjection: AxilaneProjectionHooks) {
        self.onCarPlay = onCarPlay
        _controller = StateObject(wrappedValue: DashboardController(hostBattery: hostBattery, hostProjection: hostProjection))
    }
""")
    text = replace_once(text, "    @StateObject private var controller = DashboardController()", "    @StateObject private var controller: DashboardController")
    text = replace_once(text, "                liveTelemetrySection\n", "                // No standalone telemetry panel in Axilane reference layout.\n")
    text = replace_once(text, "                    navigationRow\n", """                    navigationRow
                    RowDivider()
                    ListRow(title: "CarPlay", subtitle: "本机 CarPlay · 原有投屏功能",
                            icon: "airplayvideo", tint: DS.purple, action: onCarPlay)
""")
    text = replace_once(text, "                    if controller.externalControllerConfig.enabled {\n                        RowDivider()\n                        externalControllerRow\n                    }", "                    RowDivider()\n                    externalControllerRow")
    text = replace_once(text, "        .background(PanelWindowAppearance(style: panelAppearance.interfaceStyle).frame(width: 0, height: 0))\n", "        // Axilane owns global window appearance.\n")
    a = text.index('                Section("面板外观") {')
    b = text.index('                Section("功能") {', a)
    text = text[:a] + text[b:]
    a = text.index('                    SettingsNavRow(title: "GitHub 发布页"')
    b = text.index("                    SettingsNavRow(\n", a)
    text = text[:a] + '                    LabeledContent("GitHub 发布页", value: "独立发布源待配置")\n' + text[b:]
    text = replace_once(text, 'Text("NinebotDash v', 'Text("Axilane v')
    colors = {
        "0xF3F5FA, dark: 0x0B0E14": "0xE8E8E6, dark: 0x121214",
        "0xFFFFFF, dark: 0x151A23": "0xFFFFFF, dark: 0x242426",
        "0xE9EDF7, dark: 0x1D2330": "0xDCDCD8, dark: 0x303032",
        "0xD3DAE7, dark: 0x292E37": "0xDCDCD8, dark: 0x363638",
        "0xE0E5EF, dark: 0x252A32": "0xE8E8E6, dark: 0x363638",
        "0x22D3EE": "0xD8EE2E",
        "0x874EFE, dark: nightAccent": "0xD8EE2E, dark: nightAccent",
        "0x713BD8, dark: nightAccent": "0x51438B, dark: 0xA79CF4",
        "0x192634, dark: 0xF1F5F9": "0x121214, dark: 0xF5F5F2",
        "0x435469, dark: 0xA1B0C3": "0x686866, dark: 0xB6B6B2",
        "0x536275, dark: 0x8B9BB0": "0x686866, dark: 0xB6B6B2",
        "0xFFFFFF, dark: 0x04141A": "0x121214, dark: 0x121214",
        "cardRadius: CGFloat = 20": "cardRadius: CGFloat = 24",
        "innerRadius: CGFloat = 14": "innerRadius: CGFloat = 15",
    }
    for before, after in colors.items():
        text = replace_once(text, before, after)
    return text

def adapt_controller(text):
    # Module-boundary fix: initialize from the very same upstream streamer.
    text = replace_once(text, "    @Published var streamStats = NinebotStreamStats()", "    @Published var streamStats: NinebotStreamStats")
    text = replace_once(text, "    private let streamer = NinebotStreamer()", "    private let streamer: NinebotStreamer\n    private let hostBattery: AxilaneHostBatteryFeed\n    private let hostProjection: AxilaneProjectionHooks\n    private var releaseHostProjection: (() -> Void)?\n    @Published private(set) var hostProjectionDraining = false")
    text = replace_once(text, "    init() {\n        UIDevice.current.isBatteryMonitoringEnabled = true", """    init(hostBattery: AxilaneHostBatteryFeed, hostProjection: AxilaneProjectionHooks) {
        let streamer = NinebotStreamer()
        self.streamer = streamer
        self.streamStats = streamer.stats
        self.hostBattery = hostBattery
        self.hostProjection = hostProjection
        UIDevice.current.isBatteryMonitoringEnabled = true""")
    text = replace_once(text, "    private let batteryResolver = BatteryTelemetryResolver()", "    private let batteryResolver = BatteryTelemetryResolver()\n    private let hostBattery: AxilaneHostBatteryFeed")
    text = replace_once(text, "        tileProcessor: DarkMapTileProcessor\n    ) {", "        tileProcessor: DarkMapTileProcessor,\n        hostBattery: AxilaneHostBatteryFeed\n    ) {")
    text = replace_once(text, "        self.tileProcessor = tileProcessor", "        self.tileProcessor = tileProcessor\n        self.hostBattery = hostBattery")
    text = replace_once(text, "        tileProcessor: tileProcessor\n    )", "        tileProcessor: tileProcessor,\n        hostBattery: hostBattery\n    )")
    # Both the live and gallery paths go through the existing arbiter and resolver.
    # Base BMS/meter takes precedence when present; no new BLE poller.
    before = """            let bmsConnected = bmsStateSnapshot.isConnected
            let bmsTel = smartBMSClient.telemetry
            let bmsPowerFallback: Double? = (curBmsCfg.enabled && curBmsCfg.usePowerFallbackWhenNoVehicleOrController && bmsConnected)"""
    after = """            let hostSample = hostBattery.read(now: Date(), uptime: now)
            let bmsConnected = hostSample != nil || bmsStateSnapshot.isConnected
            let bmsTel = hostSample?.telemetry ?? smartBMSClient.telemetry
            let bmsEnabled = hostSample != nil || curBmsCfg.enabled
            let bmsPowerFallback: Double? = (bmsEnabled && curBmsCfg.usePowerFallbackWhenNoVehicleOrController && bmsConnected)"""
    if text.count(before) != 2:
        raise ValueError("Original BMS input points changed")
    text = text.replace(before, after)
    before = "                bmsEnabled: curBmsCfg.enabled,"
    if text.count(before) != 2:
        raise ValueError("Original resolver input points changed")
    text = text.replace(before, "                bmsEnabled: bmsEnabled,")
    before = "                if case .connected(let name) = bmsStateSnapshot { return name }"
    if text.count(before) != 2:
        raise ValueError("Original battery source label changed")
    text = text.replace(before, "                if let hostSample { return hostSample.source }\n" + before)
    # Guard all original manual and automatic starts at the common entry point.
    text = replace_once(text, "    func startNinebotStreaming() {\n        refreshLocalIP()", """    func startNinebotStreaming() {
        guard !isStreamingToNinebot, !hostProjectionDraining, releaseHostProjection == nil else { return }
        refreshLocalIP()""")
    text = replace_once(text, "        userManuallyStoppedForWiFiKey = nil\n        stoppedByDashboardExitForWiFiKey = nil\n        confirmedPowerOffSinceDashboardExit = false", """        guard let release = hostProjection.acquire() else {
            appendLog("其他投屏会话尚未释放，请先停止 CarPlay 或诊断连接", category: "NINEBOT")
            return
        }
        releaseHostProjection = release
        userManuallyStoppedForWiFiKey = nil
        stoppedByDashboardExitForWiFiKey = nil
        confirmedPowerOffSinceDashboardExit = false""")
    text = replace_once(text, "        streamer.stop()\n        keepAlive.stop()", """        if let release = releaseHostProjection {
            releaseHostProjection = nil
            hostProjectionDraining = true
            streamer.axilaneStopAllAndDrain { [weak self] in
                Task { @MainActor in
                    release()
                    self?.hostProjectionDraining = false
                }
            }
        } else if !hostProjectionDraining {
            streamer.stop()
        }
        keepAlive.stop()""")
    a = text.index("    func checkForUpdates(manual: Bool = false) {")
    b = text.index("    func toggleNinebotStreaming()", a)
    return text[:a] + """    func checkForUpdates(manual: Bool = false) {
        hasTriggeredInitialUpdateCheck = true
        isCheckingForUpdates = false
        isUpdateAvailable = false
        latestReleaseInfo = nil
        updateStatusText = "Axilane 独立更新源尚未配置"
    }

""" + text[b:]

def stage_runtime(upstream, destination):
    upstream = Path(upstream).resolve()
    destination = Path(destination).resolve()
    if destination.exists() or upstream == destination or upstream in destination.parents:
        raise ValueError("Use a separate new disposable destination")
    def git(*args):
        return subprocess.check_output(["git", "-C", str(upstream), *args], text=True).strip()
    if git("rev-parse", "HEAD") != LOCK["commit"] or git("status", "--porcelain", "--untracked-files=all"):
        raise ValueError("Full runtime requires a pristine pinned checkout")
    actual = {p.name for p in (upstream / "iOSApp").glob("*.swift")}
    if actual != set(LOCK["files"]) | {LOCK["excluded_entry"]}:
        raise ValueError("Runtime file closure changed")
    for name, expected in {**LOCK["files"], LOCK["excluded_entry"]: LOCK["excluded_entry_blob"]}.items():
        if git_blob((upstream / "iOSApp" / name).read_bytes()) != expected:
            raise ValueError("Runtime source blob mismatch: " + name)
    sources = destination / "Sources" / "AxilaneInstrumentRuntime"
    sources.mkdir(parents=True)
    for name in LOCK["license_files"]:
        shutil.copyfile(upstream / name, destination / name)
    for name in LOCK["files"]:
        data = (upstream / "iOSApp" / name).read_bytes()
        if name in ("ContentView.swift", "DashboardController.swift"):
            body = data.decode("utf-8")
            body = adapt_content(body) if name == "ContentView.swift" else adapt_controller(body)
            data = ("// Modified 2026-12-07 for unofficial Axilane integration.\n" + body).encode("utf-8")
        (sources / name).write_bytes(data)
    (sources / "AxilaneInstrumentRoot.swift").write_text("""// Axilane integration adapter, 2026-12-07.
#if os(iOS)
import SwiftUI
public struct AxilaneInstrumentRoot: View {
    private let onCarPlay: () -> Void
    private let hostBattery: AxilaneHostBatteryFeed
    private let hostProjection: AxilaneProjectionHooks
    public init(hostBattery: AxilaneHostBatteryFeed, hostProjection: AxilaneProjectionHooks, onCarPlay: @escaping () -> Void) {
        self.hostBattery = hostBattery
        self.hostProjection = hostProjection
        self.onCarPlay = onCarPlay
    }
    public var body: some View { ContentView(onCarPlay: onCarPlay, hostBattery: hostBattery, hostProjection: hostProjection) }
}
#endif
""", encoding="utf-8")
    shutil.copyfile(HERE / "AxilaneHostBatteryFeed.swift", sources / "AxilaneHostBatteryFeed.swift")
    shutil.copyfile(HERE / "AxilaneProjectionHooks.swift", sources / "AxilaneProjectionHooks.swift")
    (destination / "Package.swift").write_text("""// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "AxilaneInstrumentRuntime",
    platforms: [.iOS(.v17)],
    products: [.library(name: "AxilaneInstrumentRuntime", targets: ["AxilaneInstrumentRuntime"])],
    dependencies: [.package(name: "NinebotDash", path: """ + json.dumps(str(upstream)) + """)],
    targets: [.target(name: "AxilaneInstrumentRuntime",
        dependencies: [.product(name: "NinebotDashCore", package: "NinebotDash")],
        swiftSettings: [.swiftLanguageMode(.v5)])]
)
""", encoding="utf-8")
    print("Staged all", len(LOCK["files"]), "original runtime files, with host/UI and update adaptations only.")
    return destination

def generate(upstream, acknowledged):
    if not acknowledged:
        raise ValueError("Explicit private evaluation acknowledgment required")
    upstream = Path(upstream).resolve()
    if upstream == ROOT or ROOT in upstream.parents:
        raise ValueError("Separate upstream checkout required")
    stage = Path(tempfile.mkdtemp(prefix="axilane-full-runtime-", dir=upstream.parent)) / "Runtime"
    stage_runtime(upstream, stage)
    # Apply the already reviewed local worker/queue drain overlay on the
    # disposable core checkout, then add the full-runtime all-transport barrier.
    apply_transport_overlay(upstream, True)
    streamer_path = upstream / "Sources/NinebotDashCore/NinebotStreamer.swift"
    streamer_source = streamer_path.read_text(encoding="utf-8")
    streamer_source = replace_once(streamer_source,
        "    /// Submits a rendered BGRA pixel buffer using a latest-frame-wins policy.",
        """    /// Host lease barrier. The MainActor controller must not restart until
    /// completion. Wait for both local transport queues, including PXC workers
    /// left by an earlier model switch. Not a remote or BLE exit acknowledgement.
    public func axilaneStopAllAndDrain(completion: @escaping () -> Void) {
        stop()
        let drains = DispatchGroup()
        drains.enter()
        queue.async { [self] in
            _ = self.stats
            drains.leave()
        }
        drains.enter()
        zeehoStreamer.axilaneStopAndDrain {
            drains.leave()
        }
        drains.notify(queue: .global(qos: .userInitiated), execute: completion)
    }

    /// Submits a rendered BGRA pixel buffer using a latest-frame-wins policy.""")
    streamer_path.write_text(streamer_source, encoding="utf-8")
    spec = (ROOT / "project.yml").read_text()
    anchor = "targets:\n  Axilane:"
    dep = "    dependencies:\n      - target: AxilaneWidget"
    if "\npackages:" in spec:
        raise ValueError("Review base package configuration")
    spec = replace_once(spec, anchor, "packages:\n  NinebotDash:\n    path: " + json.dumps(str(upstream)) +
        "\n  AxilaneInstrumentRuntime:\n    path: " + json.dumps(str(stage)) + "\n\n" + anchor)
    spec = replace_once(spec, dep, "    dependencies:\n      - package: AxilaneInstrumentRuntime\n        product: AxilaneInstrumentRuntime\n      - package: NinebotDash\n        product: NinebotDashCore\n      - target: AxilaneWidget")
    setting = "        PRODUCT_BUNDLE_IDENTIFIER: com.hanlin.axilane\n"
    spec = replace_once(spec, setting, setting + '        SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) AXILANE_FULL_RUNTIME"\n')
    with tempfile.NamedTemporaryFile(mode="w", suffix=".yml", prefix=".axilane-full-", dir=ROOT) as f:
        f.write(spec)
        f.flush()
        subprocess.run(["xcodegen", "generate", "--spec", f.name], cwd=ROOT, check=True)
    print("Full runtime linked for private compilation only; no runtime activation, signing or distribution.")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", required=True, type=Path)
    parser.add_argument("--acknowledge-private-evaluation", action="store_true")
    args = parser.parse_args()
    generate(args.upstream, args.acknowledge_private_evaluation)
