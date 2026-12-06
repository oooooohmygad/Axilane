#if canImport(NinebotDashCore)
import SwiftUI
import NinebotDashCore

/// Settings migration stage: original section names and conditional functions are retained.
/// Do not expose fake switches for controllers that have not been integrated.
@MainActor
struct NativeDashboardSettings: View {
    @ObservedObject var store: NativeThemeStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("axilane.preview.targetIP") private var savedIP = ""
    @AppStorage("axilane.preview.targetFps") private var savedFPS = 0
    @AppStorage("axilane.preview.powerSaving") private var powerSaving = true
    @AppStorage("axilane.preview.imuFusion") private var imuFusion = false
    @AppStorage("axilane.preview.speedResponse") private var speedResponse = 1.4
    @AppStorage("axilane.preview.nitroEnabled") private var nitroEnabled = false
    @AppStorage("axilane.preview.nitroColor") private var nitroColor = NitroColorPreset.purple.rawValue
    @AppStorage("axilane.preview.nitroMode") private var nitroMode = NitroTriggerMode.auto.rawValue
    @AppStorage("axilane.preview.nitroDelay") private var nitroDelay = 2.0
    @AppStorage("axilane.preview.nitroCooldown") private var nitroCooldown = true
    @AppStorage("axilane.preview.nitroSensitivity") private var nitroSensitivity = NitroSensitivity.standard.rawValue

    private var fps: Int {
        store.model.availableFpsOptions.contains(savedFPS) ? savedFPS :
            NativeProjectionConfiguration.defaultFPS(for: store.model)
    }
    private var projectionConfig: NativeProjectionConfiguration? {
        try? NativeProjectionConfiguration(model: store.model, address: savedIP, fps: fps)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BentoTokens.spacing) {
                    Text("开发预览设置。仪表尺寸、避让区和速度表刻度已接入原生渲染；投屏地址与帧率用于下次开发台架会话；正式投屏及其他控制器功能待接入。")
                        .font(.footnote).foregroundStyle(BentoTokens.secondary)
                    group("面板外观") {
                        pending("面板外观", "保留全局 Color Bento 外观，独立面板外观待迁移", "paintbrush")
                    }
                    group("功能") {
                        pending("高德骑行导航", "待接入导航服务及 Key 配置", "location.north.line.fill")
                        DashboardBatteryStatusCard()
                        if store.model.brand != .zeeho {
                            pending("九号车辆蓝牙", "待接入车辆 BLE 配对及凭证", "antenna.radiowaves.left.and.right")
                            pending("连接车辆蓝牙时打开 App", "待接入快捷指令配置", "bolt.circle.fill")
                        }
                        pending("外接控制器", "待接入控制器连接与配置", "cpu")
                    }
                    group("仪表与投屏") {
                        Picker("仪表尺寸", selection: Binding(get: { store.model }, set: store.selectModel)) {
                            ForEach(NinebotDashboardModel.groupedByBrand) { group in
                                Section(group.brand.displayName) {
                                    ForEach(group.models) { model in
                                        Text(model.displayName + " · " + model.resolutionText).tag(model)
                                    }
                                }
                            }
                        }
                        Text(store.model.pickerSubtitle).font(.caption).foregroundStyle(BentoTokens.secondary)
                        Toggle("显示仪表避让区", isOn: $store.guides)
                        Divider()
                        HStack {
                            Text("仪表地址")
                            Spacer()
                            TextField(store.model.brand == .zeeho ? "自动查找" : store.model.defaultIP, text: $savedIP)
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                                .font(.body.monospacedDigit())
                        }
                        Text(projectionConfig.map { "当前配置：\($0.addressLabel) · 下次台架配置" } ?? "仪表地址无效，请输入有效 IPv4 地址")
                            .font(.caption).foregroundStyle(projectionConfig == nil ? Color.red : BentoTokens.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("画面帧率")
                            Picker("画面帧率", selection: Binding(get: { fps }, set: { savedFPS = $0 })) {
                                ForEach(store.model.availableFpsOptions, id: \.self) { value in
                                    Text("\(value)").tag(value)
                                }
                            }.pickerStyle(.segmented)
                            Text("台架目标帧率；有效上限 \(min(fps, store.model.maxFps)) FPS，原生预览速率独立。")
                                .font(.caption).foregroundStyle(BentoTokens.secondary)
                        }
                        Divider()
                        pending("锁屏后台保活", "待接入后台投屏会话", "lock.iphone")
                        #if AXILANE_NATIVE_TRANSPORT && DEBUG
                        if store.model == .fiveInch {
                            Toggle("省电模式（下次台架投屏生效）", isOn: $powerSaving)
                            Text("使用上游 5 寸 UDP 心跳视频需求机制；BLE 降频尚未接入。")
                                .font(.caption).foregroundStyle(BentoTokens.secondary)
                        } else {
                            pending("省电模式", "该型号的完整省电策略待接入", "leaf.fill")
                        }
                        #else
                        pending("省电模式", "待接入心跳、编码及 BLE 降频", "leaf.fill")
                        #endif
                        if store.model.brand != .zeeho {
                            pending("连上仪表 Wi-Fi 自动投屏", "需有效车辆蓝牙凭证；待接入检测", "play.circle.fill")
                        }
                        pending("防官方投屏抢屏", "待接入投屏保活策略", "shield.lefthalf.filled")
                    }
                    group("测速与表盘") {
                        if store.model.brand != .zeeho {
                            pending("优先使用车辆蓝牙数据", "待接入车辆 BLE 遥测", "antenna.radiowaves.left.and.right")
                        }
                        pending("下雨天气提醒", "待接入高德天气与定位", "cloud.rain")
                        Toggle("氮气加速特效（模拟预览）", isOn: $nitroEnabled)
                        if nitroEnabled {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("氮气特效配色").font(.subheadline.weight(.semibold))
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                                    ForEach(NitroColorPreset.allCases) { preset in
                                        let rgb = preset.swatchRGB
                                        Button { nitroColor = preset.rawValue } label: {
                                            VStack(spacing: 4) {
                                                Circle().fill(Color(red: rgb.r / 255, green: rgb.g / 255, blue: rgb.b / 255))
                                                    .frame(width: 24, height: 24)
                                                    .overlay(Circle().strokeBorder(BentoTokens.text, lineWidth: nitroColor == preset.rawValue ? 2 : 0))
                                                Text(preset.shortLabel).font(.caption2)
                                            }.frame(maxWidth: .infinity, minHeight: 44)
                                        }.buttonStyle(.plain)
                                            .accessibilityAddTraits(nitroColor == preset.rawValue ? .isSelected : [])
                                    }
                                }
                            }
                            Picker("氮气触发方式", selection: $nitroMode) {
                                ForEach(NitroTriggerMode.allCases) { value in Text(value.shortLabel).tag(value.rawValue) }
                            }.pickerStyle(.segmented)
                            if nitroMode == NitroTriggerMode.factoryOnly.rawValue {
                                Text("原厂模式等待真实车辆 BLE 数据；模拟预览不会伪造原厂触发。")
                                    .font(.caption).foregroundStyle(BentoTokens.secondary)
                            } else {
                                Toggle("算法氮气蓄力冷却", isOn: $nitroCooldown)
                                Picker("算法触发灵敏度", selection: $nitroSensitivity) {
                                    ForEach(NitroSensitivity.allCases) { value in Text(value.shortLabel).tag(value.rawValue) }
                                }.pickerStyle(.segmented)
                            }
                            VStack(alignment: .leading) {
                                Text("爆闪延迟：\(nitroDelay, specifier: "%.1f") 秒")
                                Slider(value: $nitroDelay, in: NitroBoostConfig.minStrobeDelaySec...NitroBoostConfig.maxStrobeDelaySec, step: 0.1)
                            }
                            Text("仅作用于手机模拟主题预览；真实 GPS 和车机投屏不启用此特效，不控制车辆动力。")
                                .font(.caption).foregroundStyle(BentoTokens.secondary)
                        }
                        Toggle("车速灵敏度优化", isOn: $imuFusion)
                        if imuFusion {
                            Picker("加速跟手度", selection: $speedResponse) {
                                ForEach(DashboardSpeedResponse.allCases, id: \.rawValue) { response in
                                    Text(response.label).tag(response.rawValue)
                                }
                            }.pickerStyle(.segmented)
                        }
                        Text("下次手机测速或真实数据台架会话生效；无新鲜 GPS 时不使用惯导推算。")
                            .font(.caption).foregroundStyle(BentoTokens.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("速度表满刻度（km/h）")
                            Picker("速度表满刻度", selection: Binding(get: { store.maxScaleKmh }, set: store.setMaxScale)) {
                                ForEach([60.0, 80, 100, 120], id: \.self) { value in
                                    Text("\(Int(value))").tag(value)
                                }
                            }.pickerStyle(.segmented)
                            Text("立即应用于原生预览与缩略图").font(.caption).foregroundStyle(BentoTokens.secondary)
                        }
                    }
                    group("网页预览服务") {
                        pending("网页预览", "待接入局域网服务及日志导出，默认关闭", "globe")
                        pending("服务端口 / 应用端口并重启预览服务", "仅在服务启用后可用", "network")
                    }
                    group("关于") {
                        LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                        pending("检查更新", "Axilane 独立发布源未配置", "arrow.triangle.2.circlepath")
                        pending("GitHub 发布页", "不使用上游 IPA 发布地址", "arrow.up.right.square")
                        pending("本次更新内容", "待接入自主更新日志", "sparkles")
                        pending("免费声明与使用步骤", "待接入完整声明与原作者署名", "info.circle")
                        pending("本机地址", "待接入投屏网络状态", "wifi")
                    }
                }.padding(BentoTokens.pageInset)
            }
            .background(BentoTokens.canvas)
            .foregroundStyle(BentoTokens.text)
            .tint(BentoTokens.text)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 14, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(BentoTokens.cardInset)
                .background(BentoTokens.surface, in: RoundedRectangle(cornerRadius: BentoTokens.cardRadius))
        }
    }

    private func pending(_ title: String, _ detail: String, _ icon: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            BentoIconBadge(symbol: icon, accent: .lavender)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(BentoTokens.secondary)
            }
            Spacer(minLength: 4)
            Text("待接入").font(.caption2).foregroundStyle(BentoTokens.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
