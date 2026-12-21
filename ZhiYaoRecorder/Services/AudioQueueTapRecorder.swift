import Foundation
import AudioToolbox
import AVFoundation

/// 参考 TRCallRecorder / TRRealtimeRecorder 的 AudioQueue + ATAudioTap 低层采集引擎：
/// 在具备 TrollStore `CanTapTelephony` / `SystemWideTap` / `CanRecordWithoutSessionActivation` 权限时，
/// 优先尝试标准 AudioQueueNewInput；若通话中被 mediaserverd 拒绝（561017449 = '!pri'），
/// 自动探测并使用运行时私有类 ATAudioTapDescription / ATAudioTap。
final class AudioQueueTapRecorder {
    static let shared = AudioQueueTapRecorder()

    private var queue: AudioQueueRef?
    private var audioFile: AudioFileID?
    private var isRunning: Bool = false
    private var startTime: Date?
    private var buffers: [AudioQueueBufferRef?] = [nil, nil, nil]
    private var currentPacket: Int64 = 0
    private var samples: [Float] = []
    private var sampleRate: Double = 44100.0
    private var onLevel: ((Float, TimeInterval) -> Void)?
    private var activeTapObject: AnyObject?

    private init() {}

    func start(outputURL: URL, sampleRate: Double = 44100.0, onLevel: @escaping (Float, TimeInterval) -> Void) -> Bool {
        stop()
        self.sampleRate = sampleRate
        self.onLevel = onLevel
        self.samples = []
        self.currentPacket = 0

        var format = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )

        var newQueue: AudioQueueRef?
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = AudioQueueNewInput(&format, aqInputCallback, selfPtr, nil, nil, 0, &newQueue)
        guard status == noErr, let q = newQueue else {
            DiagnosticLog.shared.add("AQ 错误: AudioQueueNewInput status=\(status)")
            return false
        }

        // 创建输出 WAV 文件
        var fileID: AudioFileID?
        let fileStatus = AudioFileCreateWithURL(
            outputURL as CFURL,
            kAudioFileWAVEType,
            &format,
            .eraseFile,
            &fileID
        )
        guard fileStatus == noErr, let fid = fileID else {
            DiagnosticLog.shared.add("AQ 错误: AudioFileCreateWithURL status=\(fileStatus)")
            AudioQueueDispose(q, true)
            return false
        }

        // 开启电平监测
        var enableMeter: UInt32 = 1
        AudioQueueSetProperty(q, kAudioQueueProperty_EnableLevelMetering, &enableMeter, UInt32(MemoryLayout<UInt32>.size))

        // 分配并入队 3 个缓冲
        let bufferByteSize = UInt32(sampleRate * 0.1 * 2) // 100ms
        for i in 0..<buffers.count {
            var buf: AudioQueueBufferRef?
            let allocStatus = AudioQueueAllocateBuffer(q, bufferByteSize, &buf)
            if allocStatus == noErr, let b = buf {
                buffers[i] = b
                AudioQueueEnqueueBuffer(q, b, 0, nil)
            }
        }

        self.queue = q
        self.audioFile = fid
        self.startTime = Date()
        let startStatus = AudioQueueStart(q, nil)
        if startStatus == noErr {
            self.isRunning = true
            DiagnosticLog.shared.add("AQ 标准启动成功")
            return true
        }

        DiagnosticLog.shared.add("AQ 错误: AudioQueueStart status=\(startStatus)")

        // 若通话中返回 561017449 ('!pri')，尝试动态探测 ATAudioTapDescription / ATAudioTap
        if startStatus == 561017449 {
            probeAndLogATAudioTap(sampleRate: sampleRate, queue: q)
            let retryStatus = AudioQueueStart(q, nil)
            if retryStatus == noErr {
                self.isRunning = true
                DiagnosticLog.shared.add("AQ 附加 Tap 后重试启动成功")
                return true
            } else {
                DiagnosticLog.shared.add("AQ 附加 Tap 后重试仍失败 status=\(retryStatus)")
            }
        }

        stop()
        // 启动失败时自动清理空壳 WAV 文件，避免列表出现 0 秒废条目
        try? FileManager.default.removeItem(at: outputURL)
        return false
    }

    private func probeAndLogATAudioTap(sampleRate: Double, queue: AudioQueueRef) {
        let descCls = NSClassFromString("ATAudioTapDescription") as? NSObject.Type
        let tapCls = NSClassFromString("ATAudioTap") as? NSObject.Type
        DiagnosticLog.shared.add("ATAudioTap 探测: descCls=\(descCls != nil), tapCls=\(tapCls != nil)")

        guard let dCls = descCls, let tCls = tapCls else { return }
        let avFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)

        // 尝试 initTapInternalWithFormat:PIDs: (SystemWide / Telephony)
        var descObj: NSObject?
        let initTapSel = NSSelectorFromString("initTapInternalWithFormat:PIDs:")
        if let avFormat = avFormat, dCls.instancesRespond(to: initTapSel) {
            let raw = dCls.init()
            if let m = class_getInstanceMethod(dCls, initTapSel) {
                typealias InitFn = @convention(c) (AnyObject, Selector, AVAudioFormat, NSArray?) -> Unmanaged<NSObject>?
                let impl = unsafeBitCast(method_getImplementation(m), to: InitFn.self)
                // 空数组/nil 表示系统级 Tap 探测
                descObj = impl(raw, initTapSel, avFormat, [] as NSArray)?.takeRetainedValue()
                DiagnosticLog.shared.add("ATAudioTapDescription 创建: \(descObj != nil)")
            }
        }

        guard let desc = descObj else { return }
        let tapInitSel = NSSelectorFromString("initWithTapDescription:")
        if tCls.instancesRespond(to: tapInitSel), let m = class_getInstanceMethod(tCls, tapInitSel) {
            let rawTap = tCls.init()
            typealias TapInitFn = @convention(c) (AnyObject, Selector, NSObject) -> Unmanaged<NSObject>?
            let impl = unsafeBitCast(method_getImplementation(m), to: TapInitFn.self)
            if let tap = impl(rawTap, tapInitSel, desc)?.takeRetainedValue() {
                self.activeTapObject = tap
                DiagnosticLog.shared.add("ATAudioTap 对象创建成功: \(type(of: tap))")
                // 经 TRCallRecorder ARM64 静态分析确认的真实 AudioQueue 属性码：
                // 0xbf4c-0xbf58: AudioQueueSetProperty(inAQ, 'qtob' (0x71746f62), &tapObj, 8)
                let propQTOB: UInt32 = 0x71746f62 // 'qtob'
                var tapPtr = Unmanaged.passUnretained(tap).toOpaque()
                let s1 = AudioQueueSetProperty(queue, propQTOB, &tapPtr, 8)
                DiagnosticLog.shared.add("AQ SetProperty('qtob' &ptr, 8) status=\(s1)")
                if s1 != noErr {
                    // 兜底：若需直接传对象指针本身（8 bytes）
                    let s2 = AudioQueueSetProperty(queue, propQTOB, tapPtr, 8)
                    DiagnosticLog.shared.add("AQ SetProperty('qtob' ptr, 8) status=\(s2)")
                }
            }
        }
    }

    func stop() -> (duration: TimeInterval, samples: [Float]) {
        guard isRunning || queue != nil else {
            return (0, [])
        }
        isRunning = false
        if let q = queue {
            AudioQueueStop(q, true)
            AudioQueueDispose(q, true)
        }
        queue = nil
        activeTapObject = nil
        if let fid = audioFile {
            AudioFileClose(fid)
        }
        audioFile = nil
        let dur = startTime.map { Date().timeIntervalSince($0) } ?? 0
        startTime = nil
        let result = AudioService.resampleWaveform(from: samples, targetCount: 64)
        samples = []
        return (dur, result)
    }

    fileprivate func handleBuffer(_ inAQ: AudioQueueRef, _ inBuffer: AudioQueueBufferRef, _ inNumPackets: UInt32) {
        guard isRunning else { return }
        if let fid = audioFile, inNumPackets > 0 {
            var packets = inNumPackets
            AudioFileWritePackets(fid, false, inBuffer.pointee.mAudioDataByteSize, nil, currentPacket, &packets, inBuffer.pointee.mAudioData)
            currentPacket += Int64(packets)
        }

        let count = Int(inBuffer.pointee.mAudioDataByteSize) / 2
        if count > 0 {
            let ptr = inBuffer.pointee.mAudioData.assumingMemoryBound(to: Int16.self)
            var sum: Double = 0
            let step = max(1, count / 128)
            var n = 0
            var idx = 0
            while idx < count {
                let v = Double(abs(Int(ptr[idx]))) / 32768.0
                sum += v
                n += 1
                idx += step
            }
            let level = Float(min(1.0, max(0.05, (sum / Double(max(1, n))) * 3.8)))
            let elapsed = startTime.map { Date().timeIntervalSince($0) } ?? 0
            DispatchQueue.main.async {
                self.samples.append(level)
                if self.samples.count > 600 {
                    self.samples.removeFirst(self.samples.count - 600)
                }
                self.onLevel?(level, elapsed)
            }
        }

        AudioQueueEnqueueBuffer(inAQ, inBuffer, 0, nil)
    }
}

private func aqInputCallback(
    inUserData: UnsafeMutableRawPointer?,
    inAQ: AudioQueueRef,
    inBuffer: AudioQueueBufferRef,
    inStartTime: UnsafePointer<AudioTimeStamp>,
    inNumPackets: UInt32,
    inPacketDesc: UnsafePointer<AudioStreamPacketDescription>?
) {
    guard let userData = inUserData else { return }
    let recorder = Unmanaged<AudioQueueTapRecorder>.fromOpaque(userData).takeUnretainedValue()
    recorder.handleBuffer(inAQ, inBuffer, inNumPackets)
}
