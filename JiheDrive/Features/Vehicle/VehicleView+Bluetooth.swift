import SwiftUI

/// 车辆页右上角第二行的「蓝牙钥匙」连车图标（不放内容卡，避免加一栏）：
/// - 已连外设：实心蓝牙圆 + 品牌蓝，多台时右上角带台数角标；
/// - 连接中：呼吸动画；
/// - 蓝牙关闭：斜杠灰色。
/// 点击 = 一键回连记忆设备；已连时跳设备页，没连上也引导去设备页。
extension VehicleView {

    // MARK: - 蓝牙钥匙图标

    func bluetoothKeyButton() -> some View {
        let connectedCount = ble.connectedDevices.count
        let isConnecting = ble.connectionStates.values.contains {
            $0 == .connecting || $0 == .discovering
        }
        let bluetoothOn = ble.powerState == .poweredOn

        return Button {
            handleBluetoothKeyTap(
                connectedCount: connectedCount,
                isConnecting: isConnecting,
                bluetoothOn: bluetoothOn
            )
        } label: {
            Image(systemName: icon(connectedCount: connectedCount, isConnecting: isConnecting, bluetoothOn: bluetoothOn))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconTint(connectedCount: connectedCount, isConnecting: isConnecting, bluetoothOn: bluetoothOn))
                .symbolEffect(.pulse, isActive: isConnecting)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.white.opacity(0.55)))
                .shadow(color: Color.black.opacity(0.06), radius: 6, y: 1)
                .overlay(alignment: .trailing) {
                    // 已连台数小角标
                    if connectedCount > 1 {
                        Text("\(connectedCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.brand))
                            .offset(x: 4, y: -4)
                    }
                }
                .contentShape(Circle())
                .accessibilityLabel(connectedCount > 0 ? "蓝牙已连接" : "蓝牙连车")
        }
        .buttonStyle(PressableStyle(scale: 0.9, brightness: 0))
        .transaction { $0.animation = nil } // 高频 BLE 状态刷新不抖动
    }

    private func handleBluetoothKeyTap(
        connectedCount: Int,
        isConnecting: Bool,
        bluetoothOn: Bool
    ) {
        guard bluetoothOn else {
            showToast("蓝牙未开启，请在系统设置打开")
            return
        }
        if isConnecting {
            showToast("正在连车…")
            return
        }
        if connectedCount > 0 {
            showToast("蓝牙已连 \(connectedCount) 台外设")
            NotificationCenter.default.post(name: .openDeviceTab, object: nil)
            return
        }
        showToast("正在连车…")
        Task {
            let ok = await ble.manualConnectSavedDevices()
            if ok > 0 {
                showToast("已连上 \(ok) 台外设")
            } else {
                showToast("附近没找到记忆设备，去设备页扫描连接")
                NotificationCenter.default.post(name: .openDeviceTab, object: nil)
            }
        }
    }

    private func icon(connectedCount: Int, isConnecting: Bool, bluetoothOn: Bool) -> String {
        if !bluetoothOn { return "bluetooth.slash" }
        // 统一用 bluetooth 字形（DeviceSharedViews 已在用，避免新字形版本风险），靠颜色区分状态
        return "bluetooth"
    }

    private func iconTint(connectedCount: Int, isConnecting: Bool, bluetoothOn: Bool) -> Color {
        if !bluetoothOn { return Theme.tertiary }
        if connectedCount > 0 { return Theme.brand }
        return Theme.label
    }
}

extension Notification.Name {
    /// 车辆页蓝牙钥匙点击 → 主 Tab 切到设备页（MainTabView 监听）
    static let openDeviceTab = Notification.Name("jiheDrive.openDeviceTab")
}
