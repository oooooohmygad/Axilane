import Foundation
import CoreMedia
import CoreVideo
import CoreImage
import ImageIO
import VideoToolbox

/// 视频转码器：任意来源（CarPlay 流）→ 解码 → 缩放 → 按仪表协商规格重编码
/// （默认 1024×480 @25fps / 2.5Mbps / H.264 Baseline，首帧强制 IDR；
/// 极核其他尺寸仪表经 setOutputSize 切换）。
final class CPVideoTranscoder {

    enum ScaleMode {
        case fit    // 完整画面，上下留黑边
        case crop   // 居中裁出横幅窗口填满仪表（竖屏导航信息区）
    }

    var scaleMode: ScaleMode = .fit
    /// 解码失效时由上层请求系统重发关键帧（恢复闭环）。
    var onKeyframeNeeded: (() -> Void)?
    /// 新解码帧入库后的通知（解码线程调用）：画中画推帧用（display link 回后台会停摆）
    var onFrameAvailable: (() -> Void)?

    // 输出尺寸：默认极核 6.2 寸；媒体协商出其他仪表尺寸时由上层 setOutputSize 切换
    private(set) var width = 1024
    private(set) var height = 480
    /// 帧率/码率/编码档来自 CarPlay 设置（CPDisplayConfig），会话创建时读定
    private(set) var fps: Double = Double(CPDisplayConfig.zeehoFPS.rawValue)
    private(set) var bitrate: Int = CPDisplayConfig.zeehoEffectiveBitrate
    /// H.264 档位：Main 允许 CABAC，同码率文字更干净；Baseline 兼容老解码器
    private(set) var profileLevel: CFString = CPDisplayConfig.zeehoProfile == .main
        ? kVTProfileLevel_H264_Main_AutoLevel
        : kVTProfileLevel_H264_Baseline_AutoLevel

    /// 每次启动 CarPlay 前应用最新设置：编码器即刻废弃，新会话按新参数创建
    func configureCastSettings() {
        encodeLock.lock()
        fps = Double(CPDisplayConfig.zeehoFPS.rawValue)
        bitrate = CPDisplayConfig.zeehoEffectiveBitrate
        profileLevel = CPDisplayConfig.zeehoProfile == .main
            ? kVTProfileLevel_H264_Main_AutoLevel
            : kVTProfileLevel_H264_Baseline_AutoLevel
        // 只摘引用不持锁 Invalidate：VTCompressionSessionInvalidate 会同步等
        // 编码回调收尾，回调要 encodeLock——锁内调用必自锁（与 241 崩溃同款）
        let stale = encoder
        encoder = nil
        encoderParamSets = nil
        encodedResult = nil
        encodeLock.unlock()
        discardEncoder(stale)
        MirrorLogStore.append("投屏参数：\(Int(fps))fps · \(bitrate / 1_000_000)Mbps · \(CPDisplayConfig.zeehoProfile.title)")
    }

    /// 按协商结果切换输出尺寸（如极核其他尺寸仪表）。下一次编码前生效，
    /// 旧编码器即刻废弃，新会话按新尺寸创建。
    func setOutputSize(width newWidth: Int, height newHeight: Int) {
        guard newWidth != width || newHeight != height else { return }
        encodeLock.lock()
        width = newWidth
        height = newHeight
        let stale = encoder
        encoder = nil
        encoderParamSets = nil
        encodedResult = nil
        encodeLock.unlock()
        discardEncoder(stale)
        MirrorLogStore.append("投屏输出尺寸切换为 \(newWidth)×\(newHeight)")
    }

    /// 异步废弃编码会话：Invalidate 同步等待回调收尾，绝不持锁调用。
    /// 且必须延迟一拍：摘引用发生在 encodeLatest 取出旧 session 之后，喂帧线程
    /// 可能正用旧 session 做 EncodeFrame——立即 Invalidate 会与 EncodeFrame
    /// 并发命中同一 VideoToolbox 会话（不保证线程安全），偶发闪退。
    /// 延迟 0.5s 后喂帧线程早已换用新 session，旧的一定无人使用。
    private func discardEncoder(_ session: VTCompressionSession?) {
        guard let session else { return }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) {
            VTCompressionSessionInvalidate(session)
        }
    }

    // 解码状态
    private let decodeQueue = DispatchQueue(label: "cp.transcode.decode")
    private var decoder: VTDecompressionSession?
    private var decoderFormat: CMVideoFormatDescription?
    private var vps: Data?
    private var sps: Data?
    private var pps: Data?
    private var formatDirty = false
    /// 优先硬解（又快又省电）；硬解会话创建/解码连续失败时自动降级软解。
    /// 之所以以前一律软解：锁屏/切后台硬解可能被系统回收后停摆——用失败降级兜住这个坑。
    private var preferHardwareDecode = true
    private var hardwareDecodeFailures = 0

    // 最新画面
    private let bufferLock = NSLock()
    private var latestBuffer: CVPixelBuffer?
    private var bufferFresh = false
    private var frameCounter = 0

    // 编码状态
    private let encodeLock = NSLock()
    private var encoder: VTCompressionSession?
    private var encoderParamSets: [Data]?
    private var encodedResult: Result<Data, Error>?
    // 缩放走 GPU：软渲染下每帧整幅 CI 缩放会吃掉几十毫秒，直接导致录屏掉帧发卡。
    private lazy var compositor = CIContext(options: [.cacheIntermediates: false])
    private var lastCodecFailure: TimeInterval = -1000
    /// BMS 叠画合成目标缓冲（尺寸不变时逐帧复用，避免 1080P@60 逐帧分配）
    private var overlayBuffer: CVPixelBuffer?

    // MARK: - 输入：CarPlay Annex-B 访问单元

    func appendAnnexB(_ accessUnit: Data, codec: CPVideoCodec = .h264) {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.decodeAnnexB(accessUnit, codec: codec)
        }
    }

    /// 输入：广播扩展的系统编码帧（带格式描述的 CMSampleBuffer）。
    func append(sampleBuffer: CMSampleBuffer) {
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0 else { return }
        // ReplayKit 广播给的常常已经是解码后的像素缓冲，直接入库；
        // 再走一次性 VT 解码是纯浪费（每帧多几毫秒，录屏就卡了）。
        if let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) {
            store(imageBuffer: pixel)
            return
        }
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else { return }
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.decode(sampleBuffer: sampleBuffer, format: format as CMVideoFormatDescription)
        }
    }

    // MARK: - 输出：拉帧时同步重编码

    /// 编码最新画面；首帧（或强制）带 IDR。返回 Annex-B 访问单元。
    /// 输出回调异步到达：提交后短轮询取结果（不持锁等待，避免死锁）。
    func encodeLatest(forceKeyframe: Bool) -> Data? {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastCodecFailure >= 0.5 else { return nil }
        bufferLock.lock()
        let image = latestBuffer
        bufferLock.unlock()
        guard let image else { return nil }

        // ensureEncoder 需在锁内；EncodeFrame/CompleteFrames 可能在当前线程同步触发
        // handleEncoded 回调（回调本身要 encodeLock），所以必须在锁外调用，
        // 否则自锁挂死喂帧线程，进而让 stop() 等锁触发看门狗。
        encodeLock.lock()
        let session: VTCompressionSession
        let force: Bool
        do {
            session = try ensureEncoder()
            force = forceKeyframe || encoderParamSets == nil
            encodedResult = nil
        } catch {
            encodeLock.unlock()
            invalidateEncoder()
            lastCodecFailure = ProcessInfo.processInfo.systemUptime
            MirrorLogStore.append("重编码失败：\(error.localizedDescription)")
            return nil
        }
        encodeLock.unlock()

        let scaled: CVPixelBuffer
        do {
            scaled = try fittedBuffer(image)
        } catch {
            return nil
        }
        let presentation = CMTime(seconds: now, preferredTimescale: 1_000)
        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: scaled,
            presentationTimeStamp: presentation,
            duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
            frameProperties: force
                ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary
                : nil,
            sourceFrameRefcon: nil,
            infoFlagsOut: nil)
        guard status == noErr else {
            lastCodecFailure = ProcessInfo.processInfo.systemUptime
            return nil
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: presentation)

        // 短轮询等待输出回调（回调线程自行持锁写结果）
        var result: Result<Data, Error>?
        for _ in 0..<40 where result == nil {
            encodeLock.lock()
            result = encodedResult
            encodeLock.unlock()
            if result == nil {
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        switch result {
        case .success(let data): return data
        case .failure: return nil
        case nil: return nil
        }
    }

    /// 是否已有可供重编码的解码帧。喂帧循环在首帧到达前不要消耗仪表的 0x72 拉帧请求。
    var hasDecodedFrame: Bool {
        bufferLock.lock()
        defer { bufferLock.unlock() }
        return latestBuffer != nil
    }

    /// 预览用：取最新解码帧（buffer 与递增帧号；帧号用于预览层去重）。
    /// 若开启氛围光/BMS 叠画，返回合成后的缓冲副本（画中画也能看到）。
    func snapshotForDisplay() -> (buffer: CVPixelBuffer, frame: Int)? {
        bufferLock.lock()
        let source = latestBuffer
        let frame = frameCounter
        bufferLock.unlock()
        guard let source else { return nil }
        if let composed = bufferWithBurnIn(source) {
            return (composed, frame)
        }
        return (source, frame)
    }

    /// 可操作预览窗口用：最新解码帧转 JPEG（内嵌预览页的 MJPEG 流）。
    func jpegLatest(quality: CGFloat = 0.6) -> Data? {
        bufferLock.lock()
        let image = latestBuffer
        bufferLock.unlock()
        guard let image else { return nil }
        var ciImage = CIImage(cvPixelBuffer: image)
        ciImage = Self.burnIn(ciImage,
                              glow: BMSOverlayBurnIn.shared.currentGlow(),
                              snapshot: BMSOverlayBurnIn.shared.currentSnapshot(),
                              canvasWidth: ciImage.extent.width,
                              canvasHeight: ciImage.extent.height,
                              intensity: BMSOverlayConfig.ambilightIntensity)
        let extent = ciImage.extent.integral
        guard let cgImage = compositor.createCGImage(ciImage, from: extent) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cgImage,
                                   [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// 氛围光 + BMS 叠画烧进像素缓冲（两者都没有时返回 nil，调用方用原缓冲）。
    /// 目标缓冲复用上一次的分配（1080P@60 逐帧新建缓冲会产生可观分配开销）。
    private func bufferWithBurnIn(_ image: CVPixelBuffer) -> CVPixelBuffer? {
        let snap = BMSOverlayBurnIn.shared.currentSnapshot()
        let glow = BMSOverlayBurnIn.shared.currentGlow()
        guard snap != nil || glow != nil else { return nil }
        let w = CVPixelBufferGetWidth(image)
        let h = CVPixelBufferGetHeight(image)
        if overlayBuffer == nil || CVPixelBufferGetWidth(overlayBuffer!) != w
            || CVPixelBufferGetHeight(overlayBuffer!) != h {
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault, w, h,
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                [kCVPixelBufferIOSurfacePropertiesKey: [:] ] as CFDictionary,
                &buffer)
            guard status == kCVReturnSuccess, let buffer else { return nil }
            overlayBuffer = buffer
        }
        guard let buffer = overlayBuffer else { return nil }
        var composed = CIImage(cvPixelBuffer: image)
        composed = Self.burnIn(composed, glow: glow, snapshot: snap,
                               canvasWidth: CGFloat(w), canvasHeight: CGFloat(h),
                               intensity: BMSOverlayConfig.ambilightIntensity)
        compositor.render(
            composed,
            to: buffer,
            bounds: CGRect(x: 0, y: 0, width: w, height: h),
            colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer
    }

    func invalidate() {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            if let decoder = self.decoder { VTDecompressionSessionInvalidate(decoder) }
            self.decoder = nil
            self.decoderFormat = nil
            self.vps = nil
            self.sps = nil
            self.pps = nil
            self.inputCodec = .h264
            self.formatDirty = true
            self.bufferLock.lock()
            self.latestBuffer = nil
            self.bufferFresh = false
            self.bufferLock.unlock()
        }
        invalidateEncoder()
    }

    // MARK: - 解码

    /// 当前解码编码（CarPlay 可能给 H.264 或 H.265；输出给极核始终重编码为 H.264）
    private var inputCodec: CPVideoCodec = .h264

    private func decodeAnnexB(_ accessUnit: Data, codec: CPVideoCodec) {
        if codec != inputCodec {
            inputCodec = codec
            vps = nil; sps = nil; pps = nil
            formatDirty = true
            if let old = decoder { VTDecompressionSessionInvalidate(old); decoder = nil }
            MirrorLogStore.append("转码器输入编码切换为 \(codec.displayName)")
        }
        guard let units = try? CPAnnexB.units(in: accessUnit) else { return }
        var picture: [Data] = []
        for unit in units {
            switch codecRole(unit, codec: codec) {
            case .vps: if vps != unit { vps = unit; formatDirty = true }
            case .sps: if sps != unit { sps = unit; formatDirty = true }
            case .pps: if pps != unit { pps = unit; formatDirty = true }
            case nil: picture.append(unit)
            }
        }
        // H.265 需要 VPS+SPS+PPS；H.264 只要 SPS+PPS
        let paramsReady = sps != nil && pps != nil && (codec == .h264 || vps != nil)
        guard !picture.isEmpty, paramsReady else { return }
        if decoder == nil || formatDirty {
            guard buildDecoder(codec: codec) else { return }
        }
        guard let decoder, let format = decoderFormat else { return }
        // Annex-B → AVCC/HVCC（4 字节长度前缀）打包为 CMSampleBuffer
        var avcc = Data()
        for unit in picture {
            avcc.putBE32(UInt32(unit.count))
            avcc.append(unit)
        }
        var blockBuffer: CMBlockBuffer?
        let createStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: avcc.count,
            blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: avcc.count, flags: 0, blockBufferOut: &blockBuffer)
        guard createStatus == kCMBlockBufferNoErr, let blockBuffer else { return }
        let fillStatus = avcc.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: blockBuffer,
                                          offsetIntoDestination: 0, dataLength: avcc.count)
        }
        guard fillStatus == kCMBlockBufferNoErr else { return }
        var sampleBuffer: CMSampleBuffer?
        var sampleSize = avcc.count
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
            presentationTimeStamp: CMTime(seconds: ProcessInfo.processInfo.systemUptime,
                                          preferredTimescale: 1_000),
            decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault,
                                        dataBuffer: blockBuffer,
                                        formatDescription: format,
                                        sampleCount: 1,
                                        sampleTimingEntryCount: 1,
                                        sampleTimingArray: &timing,
                                        sampleSizeEntryCount: 1,
                                        sampleSizeArray: &sampleSize,
                                        sampleBufferOut: &sampleBuffer) == noErr,
              let sample = sampleBuffer else { return }
        decode(sampleBuffer: sample, format: format)
    }

    private enum CodecRole { case vps, sps, pps }

    private func codecRole(_ unit: Data, codec: CPVideoCodec) -> CodecRole? {
        switch codec.parameterSet(unit) {
        case .vps: return .vps
        case .sps: return .sps
        case .pps: return .pps
        case nil: return nil
        }
    }

    private func buildDecoder(codec: CPVideoCodec) -> Bool {
        formatDirty = false
        guard let sps, let pps else { return false }
        if codec == .h265, vps == nil { return false }
        if let old = decoder { VTDecompressionSessionInvalidate(old); self.decoder = nil }
        var format: CMVideoFormatDescription?
        var sets: [UnsafePointer<UInt8>] = []
        var sizes: [Int] = []
        let payloads: [Data] = codec == .h265 ? [vps!, sps, pps] : [sps, pps]
        for payload in payloads {
            let length = payload.count
            let pointer = UnsafeMutablePointer<UInt8>.allocate(capacity: length)
            payload.copyBytes(to: pointer, count: length)
            sets.append(UnsafePointer(pointer))
            sizes.append(length)
        }
        let status: OSStatus
        if codec == .h265 {
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: sets.count,
                parameterSetPointers: &sets,
                parameterSetSizes: &sizes,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &format)
        } else {
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: sets.count,
                parameterSetPointers: &sets,
                parameterSetSizes: &sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &format)
        }
        for pointer in sets { UnsafeMutablePointer(mutating: pointer).deallocate() }
        guard status == noErr, let format else {
            MirrorLogStore.append("构建 \(codec.displayName) 解码描述失败（\(status)）")
            return false
        }
        decoderFormat = format
        // 解码输出经逐帧 completionHandler 回来，会话不挂全局回调。
        // 像素格式用 420v（编码器输入也是 420v），省掉 BGRA 互转。
        let attributes = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        ] as CFDictionary

        func makeSession(enableHardware: Bool) -> (OSStatus, VTDecompressionSession?) {
            var session: VTDecompressionSession?
            let spec = [kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder:
                            enableHardware] as CFDictionary
            let status = VTDecompressionSessionCreate(
                allocator: kCFAllocatorDefault,
                formatDescription: format,
                decoderSpecification: spec,
                imageBufferAttributes: attributes,
                decompressionSessionOut: &session)
            return (status, session)
        }

        var (decodeStatus, session) = makeSession(enableHardware: preferHardwareDecode)
        if decodeStatus != noErr, preferHardwareDecode {
            preferHardwareDecode = false
            (decodeStatus, session) = makeSession(enableHardware: false)
            MirrorLogStore.append("硬解会话创建失败（\(decodeStatus)），改用软解")
        }
        guard decodeStatus == noErr, let session else {
            MirrorLogStore.append("创建解码会话失败（\(decodeStatus)）")
            return false
        }
        self.decoder = session
        return true
    }

    private func decode(sampleBuffer: CMSampleBuffer, format: CMVideoFormatDescription) {
        guard let decoder = self.decoder else { return }
        // kVTDecodeFrame_EnableAsynchronousDecompression = 1 << 0
        let infoFlags = VTDecodeFrameFlags(rawValue: 1 << 0)
        var flagsOut = VTDecodeInfoFlags()
        let status = VTDecompressionSessionDecodeFrame(
            decoder,
            sampleBuffer: sampleBuffer,
            flags: infoFlags,
            infoFlagsOut: &flagsOut,
            completionHandler: { [weak self] status, _, imageBuffer, _, _, _ in
                guard let self else { return }
                guard status == noErr, let imageBuffer else {
                    self.handleDecodeFailure(status)
                    return
                }
                self.store(imageBuffer: imageBuffer)
            })
        if status != noErr {
            handleDecodeFailure(status)
        }
    }

    private func handleDecodeFailure(_ status: OSStatus) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastCodecFailure >= 0.5 else { return }
        lastCodecFailure = now
        // 硬解连续失败（锁屏/切后台被回收的典型表现）就永久降到软解，避免反复黑屏
        hardwareDecodeFailures += 1
        if preferHardwareDecode, hardwareDecodeFailures >= 3 {
            preferHardwareDecode = false
            MirrorLogStore.append("硬解连续失败，降级软解")
        }
        MirrorLogStore.append("解码失败（\(status)），等待关键帧重建")
        invalidate()
        onKeyframeNeeded?()
    }

    private func store(imageBuffer: CVBuffer) {
        bufferLock.lock()
        latestBuffer = imageBuffer as CVPixelBuffer
        bufferFresh = true
        frameCounter &+= 1
        bufferLock.unlock()
        onFrameAvailable?()
    }

    // MARK: - 缩放

    private func fittedBuffer(_ image: CVPixelBuffer) throws -> CVPixelBuffer {
        let sourceWidth = CVPixelBufferGetWidth(image)
        let sourceHeight = CVPixelBufferGetHeight(image)
        let snap = BMSOverlayBurnIn.shared.currentSnapshot()
        let glow = BMSOverlayBurnIn.shared.currentGlow()
        // 尺寸已匹配且无叠画/氛围光：直接复用原缓冲，避免多余 GPU 拷贝
        if sourceWidth == width, sourceHeight == height, snap == nil, glow == nil {
            return image
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height,
                                         kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                         [kCVPixelBufferIOSurfacePropertiesKey: [:] ] as CFDictionary,
                                         &buffer)
        guard status == kCVReturnSuccess, let buffer else {
            throw CPError.malformed("分配缩放画面失败（\(status)）")
        }
        let source = CIImage(cvPixelBuffer: image)
        let transformed: CIImage
        if sourceWidth == width, sourceHeight == height {
            transformed = source
        } else {
            switch scaleMode {
            case .fit:
                let scale = min(CGFloat(width) / source.extent.width,
                                CGFloat(height) / source.extent.height)
                let scaled = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                transformed = scaled.transformed(by: CGAffineTransform(
                    translationX: (CGFloat(width) - scaled.extent.width) / 2,
                    y: (CGFloat(height) - scaled.extent.height) / 2))
            case .crop:
                // 居中裁出与仪表同比例的横幅窗口再缩放（竖屏导航信息区）。
                // 窗口偏上（0.65 而非 0.5 居中）：CarPlay 源画面底部是 dock/地图品牌
                // 白条区，居中裁会把白条放大成投屏画面底部的「空白」，偏上跳过它。
                let targetRatio = CGFloat(width) / CGFloat(height)
                let cropHeight = min(CGFloat(sourceHeight), CGFloat(sourceWidth) / targetRatio)
                let cropWidth = cropHeight * targetRatio
                let originX = (source.extent.width - cropWidth) / 2
                let originY = (source.extent.height - cropHeight) * 0.65
                let cropped = source.cropped(to: CGRect(x: originX, y: originY,
                                                        width: cropWidth, height: cropHeight))
                let scale = CGFloat(width) / cropWidth
                transformed = cropped.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
        }
        var composed: CIImage
        // 画面先落在黑底上，再统一烧进氛围光与 BMS 叠画（卡片压在光晕上面）
        composed = transformed.composited(over: CIImage(color: .black))
        composed = Self.burnIn(composed, glow: glow, snapshot: snap,
                               canvasWidth: CGFloat(width), canvasHeight: CGFloat(height),
                               intensity: BMSOverlayConfig.ambilightIntensity)
        compositor.render(composed,
                          to: buffer,
                          bounds: CGRect(x: 0, y: 0, width: width, height: height),
                          colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer
    }

    /// 统一烧入管线（仪表投屏 / 画中画 / 网页预览共用）：
    /// 先画面四周一圈联动色内发光（电视 ambilight 效果），再叠 BMS 卡片。
    static func burnIn(_ base: CIImage,
                                   glow: BMSOverlayBurnIn.GlowSnapshot?,
                                   snapshot: BMSOverlayBurnIn.Snapshot?,
                                   canvasWidth: CGFloat, canvasHeight: CGFloat,
                                   intensity: Double) -> CIImage {
        var composed = base
        if let glow, BMSOverlayConfig.ambilightEnabled {
            composed = innerEdgeGlow(glow, over: composed, intensity: intensity)
        }
        if let snapshot {
            composed = BMSOverlayBurnIn.composite(base: composed, canvasWidth: canvasWidth,
                                                  canvasHeight: canvasHeight, snapshot: snapshot)
        }
        return composed
    }

    /// 画面四周一圈联动色内发光：画布边缘向内渐隐的光晕，经 CIBlendWithMask
    /// 叠在画面之上（crop/fit 通用，光晕烧进输出帧——仪表和画中画都带）。
    /// 掩膜 = 白色环带 + 黑色中心 + 高斯模糊 → 边缘 1、中心 0 的软渐变。
    private static func innerEdgeGlow(_ glow: BMSOverlayBurnIn.GlowSnapshot, over base: CIImage,
                                      intensity: Double) -> CIImage {
        let canvas = base.extent
        let depth = 18.0 + 46.0 * intensity          // 光晕内渗深度（随强度加深）
        guard canvas.width > depth * 1.6, canvas.height > depth * 1.6 else { return base }
        let softness = depth * 0.6                    // 渐隐模糊半径
        // 光色亮度：强度 20% 时很淡，100% 时接近纯色
        let k = 0.3 + 0.65 * intensity
        let band = CIImage(color: .white).cropped(to: canvas.insetBy(dx: -softness, dy: -softness))
        let hole = CIImage(color: .black).cropped(to: canvas.insetBy(dx: depth * 0.5, dy: depth * 0.5))
        let mask = hole.composited(over: band)
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: softness])
            .cropped(to: canvas)
        let tint = CIImage(color: CIColor(red: glow.rgb.r * k, green: glow.rgb.g * k,
                                          blue: glow.rgb.b * k)).cropped(to: canvas)
        return tint.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputImageKey: tint,
            kCIInputBackgroundImageKey: base,
            kCIInputMaskImageKey: mask,
        ])
    }

    // MARK: - 编码

    private func ensureEncoder() throws -> VTCompressionSession {
        if let encoder { return encoder }
        var session: VTCompressionSession?
        let refcon = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let callback: VTCompressionOutputCallback = { refCon, _, status, flags, sampleBuffer in
            guard let refCon, status == noErr, let sampleBuffer else { return }
            Unmanaged<CPVideoTranscoder>.fromOpaque(refCon).takeUnretainedValue()
                .handleEncoded(sampleBuffer: sampleBuffer, flags: flags)
        }
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            // 硬件加速编码器由系统按 RealTime 属性自动选择（规格常量在扩展内 17.4 才可用）
            encoderSpecification: nil,
            imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: callback,
            refcon: refcon,
            compressionSessionOut: &session)
        guard status == noErr, let session else {
            throw CPError.malformed("创建编码会话失败（\(status)）")
        }
        // 压缩属性须在创建后通过 VTSessionSetProperties 设置
        // DataRateLimits 对齐 CarWithin NinebotH264Encoder：1 秒窗口 1.5 倍码率上限，
        // 防止 RealTime 下编码器把瞬时码率压扁导致画面发糊
        let byteLimit = max(1, bitrate * 3 / 2 / 8)
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_ProfileLevel: profileLevel,
            kVTCompressionPropertyKey_AverageBitRate: bitrate,
            kVTCompressionPropertyKey_ExpectedFrameRate: fps,
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            // 质量优先：不牺牲画质换编码速度（仪表帧率低，压力可控）
            kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality: false,
            kVTCompressionPropertyKey_MaxFrameDelayCount: 0,
            // 每秒一个 IDR：仪表/浏览器中途接入或丢帧后可快速重新同步。
            kVTCompressionPropertyKey_MaxKeyFrameInterval: Int32(fps),
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 1,
            kVTCompressionPropertyKey_DataRateLimits: [byteLimit, 1] as CFArray,
        ]
        guard VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary) == noErr,
              VTCompressionSessionPrepareToEncodeFrames(session) == noErr else {
            VTCompressionSessionInvalidate(session)
            throw CPError.malformed("编码会话配置失败")
        }
        encoder = session
        encoderParamSets = nil
        return session
    }

    private func invalidateEncoder() {
        // 不能在主线程同步等 encodeLock：喂帧线程可能正持锁做
        // VTCompressionSessionEncodeFrame，VideoToolbox 同步回调会让主线程卡死，
        // 触发 iOS scene-update 看门狗（0x8BADF00D）。
        // 只清引用，实际 Invalidate 异步执行。
        encodeLock.lock()
        let session = encoder
        encoder = nil
        encoderParamSets = nil
        encodedResult = nil
        encodeLock.unlock()
        discardEncoder(session)
    }

    private func handleEncoded(sampleBuffer: CMSampleBuffer, flags: VTEncodeInfoFlags) {
        encodeLock.lock()
        defer { encodeLock.unlock() }
        do {
            let data = try Self.annexB(fromEncoded: sampleBuffer, cachedParamSets: &encoderParamSets)
            encodedResult = .success(data)
        } catch {
            encodedResult = .failure(error)
        }
    }

    /// 编码输出 → Annex-B 访问单元（IDR 前置 SPS/PPS）。
    private static func annexB(fromEncoded sampleBuffer: CMSampleBuffer,
                               cachedParamSets: inout [Data]?) throws -> Data {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer) else {
            throw CPError.malformed("编码输出缺格式描述")
        }
        let isKeyframe: Bool
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
           let first = attachments.first {
            isKeyframe = (first[kCMSampleAttachmentKey_DependsOnOthers] as? Bool) == false
        } else {
            isKeyframe = false
        }
        var output = Data()
        if isKeyframe {
            // 从编码器格式描述取 SPS/PPS（数量可能随会话变化）
            var sets: [Data] = []
            var index: Int = 0
            while true {
                var size = 0
                var headerLength: Int32 = 0
                var pointer: UnsafePointer<UInt8>?
                guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format, parameterSetIndex: index,
                    parameterSetPointerOut: &pointer,
                    parameterSetSizeOut: &size,
                    parameterSetCountOut: nil,
                    nalUnitHeaderLengthOut: &headerLength) == noErr,
                    let pointer, size > 0 else { break }
                sets.append(Data(bytes: pointer, count: size))
                index += 1
            }
            if sets.count >= 2 { cachedParamSets = sets }
            for set in cachedParamSets ?? sets {
                output.append(contentsOf: [0, 0, 0, 1])
                output.append(set)
            }
        }
        // 载荷：AVCC → Annex-B
        guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            throw CPError.malformed("编码输出缺数据块")
        }
        let total = CMBlockBufferGetDataLength(block)
        var bytes = Data(count: total)
        let copied = bytes.withUnsafeMutableBytes { pointer in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: total,
                                       destination: pointer.baseAddress!)
        }
        guard copied == kCMBlockBufferNoErr else { throw CPError.malformed("编码输出读取失败") }
        var offset = 0
        while offset + 4 <= total {
            let length = Int(bytes.be32(offset))
            offset += 4
            guard length > 0, offset + length <= total else { throw CPError.malformed("编码 NAL 长度") }
            output.append(contentsOf: [0, 0, 0, 1])
            output.append(bytes.dropFirst(offset).prefix(length))
            offset += length
        }
        return output
    }
}
