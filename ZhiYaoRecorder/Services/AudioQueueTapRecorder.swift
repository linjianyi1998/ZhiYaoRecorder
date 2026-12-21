import Foundation
import AudioToolbox

/// 参考 TRCallRecorder / TRRealtimeRecorder 的 AudioQueue 低层采集引擎：
/// 在具备 TrollStore `CanRecordWithoutSessionActivation` / `CanTapTelephony` 权限时，
/// 可尝试不抢占 AVAudioSession 直接采集输入 PCM/WAV 流并实时输出电平波形。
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
        guard startStatus == noErr else {
            DiagnosticLog.shared.add("AQ 错误: AudioQueueStart status=\(startStatus)")
            stop()
            return false
        }
        self.isRunning = true
        return true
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

        // 计算简明归一化电平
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
