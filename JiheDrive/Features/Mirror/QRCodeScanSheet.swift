import AVFoundation
import SwiftUI

/// 相机扫码读取仪表二维码里的 Wi-Fi 名称与密码：
/// 支持 WIFI:T:WPA;S:xxx;P:yyy;; 标准格式与常见 JSON 键名；
/// 解析不出结构化字段时把原文带回，由调用页提示手动查看。
struct QRCodeScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// 解析结果回调（ssid / password / 原文）
    let onResult: (_ ssid: String?, _ password: String?, _ raw: String) -> Void

    @State private var statusText = "对准仪表屏幕上的二维码"
    @State private var parsedSSID: String?
    @State private var parsedPassword: String?
    @State private var rawText = ""
    @State private var torchOn = false
    @State private var torchAvailable = false

    var body: some View {
        NavigationStack {
            ZStack {
                CameraPreviewView(onDecoded: handleDecoded, torchOn: torchOn,
                                  onTorchAvailable: { torchAvailable = true },
                                  onStatus: { statusText = $0 })
                    .ignoresSafeArea()
                VStack {
                    HStack {
                        Spacer()
                        // 闪光灯开关（设备支持时显示）：拍远距离/反光屏时补光
                        if torchAvailable {
                            Button {
                                torchOn.toggle()
                            } label: {
                                Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(torchOn ? .yellow : .white)
                                    .frame(width: 42, height: 42)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .padding(.trailing, 16)
                            .padding(.top, 8)
                        }
                    }
                    Spacer()
                    VStack(spacing: 12) {
                        Text(statusText)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                        if !rawText.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(parsedSSID != nil ? "识别成功" : "未能解析出 Wi-Fi 字段，二维码原文：")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(parsedSSID != nil ? Color.green : Color.orange)
                                Text(rawText)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .lineLimit(4)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        HStack(spacing: 12) {
                            if parsedSSID != nil {
                                Button {
                                    onResult(parsedSSID, parsedPassword, rawText)
                                    dismiss()
                                } label: {
                                    Text("自动回填")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 26)
                                        .frame(height: 44)
                                        .background(Color.white, in: Capsule())
                                }
                            }
                            Button {
                                dismiss()
                            } label: {
                                Text("关闭")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 26)
                                    .frame(height: 44)
                                    .background(Color.white.opacity(0.18), in: Capsule())
                            }
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("扫码读取 Wi-Fi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    /// 同一码只处理一次，避免连拍轰炸
    private func handleDecoded(_ raw: String) {
        guard rawText != raw else { return }
        rawText = raw
        let result = Self.parseWiFi(raw)
        parsedSSID = result.ssid
        parsedPassword = result.password
        if let ssid = result.ssid {
            statusText = "已识别：\(ssid)"
        } else {
            statusText = "识别到二维码，但没有 Wi-Fi 字段"
        }
    }

    /// Wi-Fi 二维码解析：ZEEHO 仪表 URL 格式 + 标准 WIFI: 格式 + 常见 JSON 键名
    static func parseWiFi(_ raw: String) -> (ssid: String?, password: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }

        // 1) ZEEHO 仪表格式：URL 查询参数
        // https://zhbackend.zeehoev.com/app_download/?modelid=...&ssid=ZEEHO-xxx&pwd=xxx&auth=wpa2-psk&mac=...
        if trimmed.contains("://"), let components = URLComponents(string: trimmed),
           let items = components.queryItems {
            let values: (String) -> String? = { key in
                items.first(where: { $0.name.lowercased() == key })?.value
            }
            let ssid = values("ssid") ?? values("name") ?? values("S")
            let password = values("pwd") ?? values("password") ?? values("pass") ?? values("P")
            if let ssid, !ssid.isEmpty { return (ssid, password) }
        }

        // 2) 标准 Wi-Fi 二维码：WIFI:T:WPA;S:<ssid>;P:<pass>;H:false;;
        if trimmed.uppercased().hasPrefix("WIFI:") {
            var ssid: String?
            var password: String?
            // 处理转义分号：按未被 \ 转义的 ; 分段
            var parts: [String] = []
            var current = ""
            var iterator = trimmed.dropFirst(5).makeIterator()
            while let ch = iterator.next() {
                if ch == "\\", let next = iterator.next() {
                    current.append(next)   // 解转义 \; \\ \,
                    continue
                }
                if ch == ";" {
                    parts.append(current)
                    current = ""
                } else {
                    current.append(ch)
                }
            }
            if !current.isEmpty { parts.append(current) }
            for part in parts {
                if part.hasPrefix("S:"), ssid == nil {
                    ssid = String(part.dropFirst(2))
                } else if part.hasPrefix("P:"), password == nil {
                    password = String(part.dropFirst(2))
                }
            }
            if ssid != nil { return (ssid, password) }
        }

        // 2) JSON：常见键名（ssid/SSID/wifi_ssid/wifiName + password/pwd/wifi_password）
        if let data = trimmed.data(using: .utf8),
           let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let ssidCandidates = ["ssid", "SSID", "wifi_ssid", "wifiName", "wifi_name", "S"]
            let passCandidates = ["password", "pwd", "wifi_password", "wifiPassword", "pass", "P"]
            let ssid = ssidCandidates.compactMap { object[$0] as? String }.first
            let pass = passCandidates.compactMap { object[$0] as? String }.first
            if let ssid, !ssid.isEmpty { return (ssid, pass) }
        }

        // 3) 宽松分号段：任意 text 里找 ssid=/SSID=/S: 与 pass=/password=/pwd=/P:
        var ssid: String?
        var password: String?
        for segment in trimmed.split(separator: ";") {
            let piece = segment.trimmingCharacters(in: .whitespaces)
            let lower = piece.lowercased()
            if ssid == nil {
                for key in ["ssid=", "s="] where lower.hasPrefix(key) {
                    ssid = String(piece.dropFirst(key.count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            }
            if password == nil {
                for key in ["password=", "pwd=", "pass=", "p="] where lower.hasPrefix(key) {
                    password = String(piece.dropFirst(key.count)).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            }
        }
        if ssid != nil { return (ssid, password) }
        return (nil, nil)
    }
}

// MARK: - 相机预览 + 元数据识别

struct CameraPreviewView: UIViewControllerRepresentable {
    let onDecoded: (String) -> Void
    var torchOn: Bool = false
    var onTorchAvailable: (() -> Void)?
    /// 权限/会话状态回调（主线程），扫不到码时给页面提示
    var onStatus: ((String) -> Void)?

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onDecoded = onDecoded
        controller.onTorchAvailable = onTorchAvailable
        controller.onStatus = onStatus
        return controller
    }

    func updateUIViewController(_ controller: ScannerViewController, context: Context) {
        controller.setTorch(torchOn)
    }

    final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onDecoded: ((String) -> Void)?
        var onTorchAvailable: (() -> Void)?
        var onStatus: ((String) -> Void)?
        private let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "qrcode.scan.session")
        private var device: AVCaptureDevice?
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var configured = false
        private var torchWanted = false
        private var lastDecoded = ""
        private var lastAt: TimeInterval = 0

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            // 预览层先挂上（会话后续再喂数），frame 由 viewDidLayoutSubviews 跟手
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            preview.frame = view.bounds
            view.layer.insertSublayer(preview, at: 0)
            previewLayer = preview
            startIfAuthorized()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        /// 权限检查 → 配置会话。之前黑屏的根因：权限在 viewDidLoad 之后才批，
        /// 而配置只在 viewDidLoad 跑一次，授权后没有任何路径把会话搭起来。
        private func startIfAuthorized() {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                configureSession()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        granted ? self.configureSession()
                            : self.onStatus?("相机权限被拒绝：请到系统设置开启后重试")
                    }
                }
            default:
                onStatus?("相机权限被拒绝：请到系统设置开启后重试")
            }
        }

        /// 输入/输出/对焦全部在会话队列搭好再 startRunning（主线程只管 UI）
        private func configureSession() {
            guard !configured else { return }
            configured = true
            sessionQueue.async { [weak self] in
                guard let self else { return }
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    DispatchQueue.main.async { self.onStatus?("未找到可用相机") }
                    return
                }
                self.device = device
                self.session.beginConfiguration()
                self.session.addInput(input)
                let output = AVCaptureMetadataOutput()
                guard self.session.canAddOutput(output) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async { self.onStatus?("相机初始化失败") }
                    return
                }
                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr, .dataMatrix, .aztec, .code128]
                // 连续自动对焦 + 近距偏好：拍仪表屏幕的小二维码更稳
                do {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isAutoFocusRangeRestrictionSupported {
                        device.autoFocusRangeRestriction = .near
                    }
                    device.unlockForConfiguration()
                } catch { /* 对焦不可用则跳过 */ }
                self.session.commitConfiguration()
                self.session.startRunning()
                DispatchQueue.main.async {
                    if device.hasTorch { self.onTorchAvailable?() }
                }
            }
        }

        /// 点击画面手动对焦（连拍仪表屏幕对不上时点一下立即可用）
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            guard let device, let touch = touches.first else { return }
            let point = touch.location(in: view)
            let devicePoint = previewLayer?.captureDevicePointConverted(fromLayerPoint: point)
            guard let devicePoint else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch { /* 对焦不可用则跳过 */ }
        }

        /// 闪光灯开关（主线程调用）
        func setTorch(_ on: Bool) {
            torchWanted = on
            applyTorch()
        }

        private func applyTorch() {
            guard let device, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = torchWanted ? .on : .off
                device.unlockForConfiguration()
            } catch { /* 忽略：部分设备会话未运行时不允许切换 */ }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if device?.hasTorch == true { setTorch(false) }
            sessionQueue.async { [weak self] in
                guard let self, self.session.isRunning else { return }
                self.session.stopRunning()
            }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput metadataObjects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let object = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first,
                  let value = object.stringValue, !value.isEmpty else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if value == lastDecoded, now - lastAt < 1.5 { return }
            lastDecoded = value
            lastAt = now
            onDecoded?(value)
        }
    }
}
