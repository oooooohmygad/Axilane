import SwiftUI

/// 设备页的四个弹层：单独成 Modifier，避免整条 sheet 链一起参与 body 的类型推导
struct PolarisDeviceSheets: ViewModifier {
    @Binding var showScan: Bool
    let scanFilter: DeviceKind?
    let scanAutoConnectName: String?
    let scanMeterGroupOnly: Bool
    let scanControllerOnly: Bool
    let onOpenCompatibleBattery: (() -> Void)?
    @State private var openCompatibleBatteryAfterScan = false
    let onOpenController: (() -> Void)?
    @State private var openControllerAfterScan = false
    let onConnectedKind: (DeviceKind) -> Void
    @Binding var showBLELogs: Bool
    let bleLogSheet: () -> AnyView
    @Binding var showDeviceSettings: Bool
    let deviceSettingsSheet: () -> AnyView
    @Binding var showClearAllConfirm: Bool
    let onClearAll: () -> Void

    init(
        showScan: Binding<Bool>,
        scanFilter: DeviceKind?,
        scanAutoConnectName: String?,
        scanMeterGroupOnly: Bool,
        scanControllerOnly: Bool,
        onOpenCompatibleBattery: (() -> Void)?,
        onOpenController: (() -> Void)?,
        onConnectedKind: @escaping (DeviceKind) -> Void,
        showBLELogs: Binding<Bool>,
        bleLogSheet: @escaping () -> AnyView,
        showDeviceSettings: Binding<Bool>,
        deviceSettingsSheet: @escaping () -> AnyView,
        showClearAllConfirm: Binding<Bool>,
        onClearAll: @escaping () -> Void
    ) {
        _showScan = showScan
        self.scanFilter = scanFilter
        self.scanAutoConnectName = scanAutoConnectName
        self.scanMeterGroupOnly = scanMeterGroupOnly
        self.scanControllerOnly = scanControllerOnly
        self.onOpenCompatibleBattery = onOpenCompatibleBattery
        self.onOpenController = onOpenController
        self.onConnectedKind = onConnectedKind
        _showBLELogs = showBLELogs
        self.bleLogSheet = bleLogSheet
        _showDeviceSettings = showDeviceSettings
        self.deviceSettingsSheet = deviceSettingsSheet
        _showClearAllConfirm = showClearAllConfirm
        self.onClearAll = onClearAll
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showScan, onDismiss: {
                if openControllerAfterScan {
                    openControllerAfterScan = false
                    onOpenController?()
                } else if openCompatibleBatteryAfterScan {
                    openCompatibleBatteryAfterScan = false
                    onOpenCompatibleBattery?()
                }
            }) {
                DeviceScanSheet(
                    filter: scanFilter,
                    onConnected: { device in
                        // 先收 sheet，等退场动画结束后再 push 详情页。
                        // 连接成功回调发生在 sheet 还在屏上时，此刻 path.append
                        // 会在 iOS 17.0-17.2 把 NavigationStack 的推送机制卡死：
                        // 之后整页（行/工具栏图标/二级页）点了没反应，底栏因为
                        // 在栈外不受影响，切 app 场景重激活偶尔恢复——正是
                        // 「设备页点不进去、重复切 app 才行」的根因。
                        showScan = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            onConnectedKind(device.kind)
                        }
                    },
                    autoConnectName: scanAutoConnectName,
                    meterGroupOnly: scanMeterGroupOnly,
                    controllerOnly: scanControllerOnly,
                    onOpenCompatibleBattery: onOpenCompatibleBattery == nil ? nil : {
                        openCompatibleBatteryAfterScan = true
                        showScan = false
                    },
                    onOpenController: onOpenController == nil ? nil : {
                        openControllerAfterScan = true
                        showScan = false
                    }
                )
            }
            .sheet(isPresented: $showBLELogs) { bleLogSheet() }
            .sheet(isPresented: $showDeviceSettings) { deviceSettingsSheet() }
            .confirmationDialog(
                "清除全部蓝牙缓存并断开？",
                isPresented: $showClearAllConfirm,
                titleVisibility: .visible
            ) {
                Button("清除缓存并断开", role: .destructive) { onClearAll() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将断开全部已连接设备、忘记连接记忆，并清空扫描列表与通信日志，下次启动不再自动回连。")
            }
    }
}
