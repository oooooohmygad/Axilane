import SwiftUI

/// VehicleView 的蓝牙外设状态卡：
/// 汇总设备页的 BLE 连接情况（已连设备 / 蓝牙开关 / 上次连接记忆），
/// 灵感来自 Z-Link 的蓝牙钥匙状态面板 —— 车辆页一眼看到「手机和车边的蓝牙链路」。
/// 本文件的视图成员全部 internal（extension 加不了 private 存储，样式工具保持私有）。
extension VehicleView {

    // MARK: - 蓝牙状态卡

    /// 已连设备 chip 的展示条目（ForEach 数据；元组不能做 KeyPath id，结构化一下）
    struct ConnectedChip: Identifiable {
        let id: String
        let title: String
        let icon: String
        let tint: Color
    }

    func bluetoothCard() -> some View {
        let connected: [ConnectedChip] = DeviceKind.primaryKinds.compactMap { kind in
            guard let device = ble.connectedDevices[kind] else { return nil }
            return ConnectedChip(
                id: kind.rawValue,
                title: device.displayName,
                icon: kind.icon,
                tint: kind.accent
            )
        }
        let archived = Self.archivedConnections()
        let bluetoothOn = ble.powerState == .poweredOn
        let connectedCount = connected.count

        return Button {
            NotificationCenter.default.post(name: .openDeviceTab, object: nil)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: bluetoothOn
                        ? (connected.isEmpty ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right")
                        : "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(bluetoothOn ? Theme.brand : Theme.tertiary)
                    Text("蓝牙外设")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.label)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusColor(connectedCount: connectedCount, bluetoothOn: bluetoothOn))
                            .frame(width: 7, height: 7)
                        Text(statusText(connectedCount: connectedCount, bluetoothOn: bluetoothOn))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.tertiary)
                }

                if !connected.isEmpty {
                    // 已连设备 chips：类型图标 + 名称
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(connected) { chip in
                                HStack(spacing: 5) {
                                    Image(systemName: chip.icon)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(chip.tint)
                                    Text(chip.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(Theme.label)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(chip.tint.opacity(0.10))
                                )
                                .overlay(
                                    Capsule().strokeBorder(chip.tint.opacity(0.28), lineWidth: 0.5)
                                )
                            }
                        }
                        .padding(.vertical, 1)
                    }
                } else if bluetoothOn, !archived.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("未连接设备")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                        Text("上次连接：" + archived.joined(separator: " · "))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(2)
                    }
                } else {
                    Text(bluetoothOn ? "扫描或连接一台蓝牙外设" : "蓝牙未开启，去设备页查看")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.surface)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.separator.opacity(0.45), lineWidth: 0.5)
            }
            .shadow(color: Theme.cardShadow, radius: 12, x: 0, y: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.985, brightness: 0))
        .transaction { $0.animation = nil } // 高频通知刷新时不抖动整卡
    }

    private func statusColor(connectedCount: Int, bluetoothOn: Bool) -> Color {
        if connectedCount > 0 { return Color(hex: 0x30D158) }
        if !bluetoothOn { return Theme.tertiary }
        return ble.isScanning ? Theme.brand : Color(hex: 0xFF9F0A)
    }

    private func statusText(connectedCount: Int, bluetoothOn: Bool) -> String {
        if connectedCount == 1 { return "已连 1 台" }
        if connectedCount > 1 { return "已连 \(connectedCount) 台" }
        if !bluetoothOn { return "蓝牙关闭" }
        return ble.isScanning ? "扫描中" : "待连接"
    }

    /// 连接记忆（device.last.connections）：按设备页主类顺序取「上次连接」名称
    static func archivedConnections() -> [String] {
        let archive = UserDefaults.standard.dictionary(forKey: "device.last.connections")
            as? [String: [String: String]] ?? [:]
        return DeviceKind.primaryKinds.compactMap { kind in
            guard let entry = archive[kind.rawValue] else { return nil }
            let name = entry["name"] ?? ""
            return name.isEmpty ? nil : "\(kind.shortTitle)·\(name)"
        }
    }
}

extension Notification.Name {
    /// 车辆页蓝牙卡点击 → 主 Tab 切到设备页（MainTabView 监听）
    static let openDeviceTab = Notification.Name("jiheDrive.openDeviceTab")
}
