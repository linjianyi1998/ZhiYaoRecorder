import Foundation
import AVFoundation
import Combine

final class AudioService: NSObject, ObservableObject {
    static let shared = AudioService()

    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var currentRecordDuration: TimeInterval = 0
    @Published var currentLevel: Float = 0.0 // 0...1
    @Published var liveSamples: [Float] = []

    @Published var playingItemID: UUID? = nil
    @Published var isPlaying: Bool = false
    @Published var playbackTime: TimeInterval = 0
    @Published var playbackDuration: TimeInterval = 0
    @Published var playbackRate: Float = 1.0

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var playbackTimer: Timer?
    private var activeFileURL: URL?
    private var activeFileName: String?
    private var usingAudioQueueFallback: Bool = false

    var onPlaybackFinished: (() -> Void)?

    private override init() {
        super.init()
    }

    // MARK: - 权限申请
    func requestMicrophonePermission(completion: @escaping (Bool) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                completion(granted)
            }
        }
    }

    // MARK: - 开始录音
    func startRecording(format: AudioFileFormat, quality: AudioQualityPreset, fileName: String, completion: @escaping (Result<URL, Error>) -> Void) {
        requestMicrophonePermission { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                completion(.failure(NSError(domain: "ZhiYaoRecorder", code: -1, userInfo: [NSLocalizedDescriptionKey: "未获得麦克风权限，请在系统设置中允许访问。"])))
                return
            }

            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(
                    .playAndRecord,
                    mode: .default,
                    options: [.allowBluetooth, .mixWithOthers]
                )
                try session.setActive(true)

                let dir = RecordingStore.recordingsDirectory()
                let url = dir.appendingPathComponent(fileName)

                let settings: [String: Any]
                switch format {
                case .m4a:
                    settings = [
                        AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                        AVSampleRateKey: quality.sampleRate,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderBitRateKey: quality.bitRate,
                        AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
                    ]
                case .wav:
                    settings = [
                        AVFormatIDKey: Int(kAudioFormatLinearPCM),
                        AVSampleRateKey: quality.sampleRate,
                        AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsFloatKey: false
                    ]
                case .caf:
                    settings = [
                        AVFormatIDKey: Int(kAudioFormatAppleLossless),
                        AVSampleRateKey: quality.sampleRate,
                        AVNumberOfChannelsKey: 1,
                        AVEncoderAudioQualityKey: AVAudioQuality.max.rawValue
                    ]
                }

                self.stopPlayback()
                self.usingAudioQueueFallback = false
                let rec = try AVAudioRecorder(url: url, settings: settings)
                rec.delegate = self
                rec.isMeteringEnabled = true
                rec.prepareToRecord()
                guard rec.record() else {
                    if self.startAudioQueueFallback(fileName: fileName, quality: quality, completion: completion) {
                        return
                    }
                    completion(.failure(NSError(domain: "ZhiYaoRecorder", code: -2, userInfo: [NSLocalizedDescriptionKey: "启动录音失败"])))
                    return
                }

                self.recorder = rec
                self.activeFileURL = url
                self.activeFileName = fileName
                self.liveSamples = []
                self.currentRecordDuration = 0
                self.currentLevel = 0
                self.isRecording = true
                self.isPaused = false
                self.startMeterTimer()
                completion(.success(url))
            } catch {
                // 通话中 AVAudioSession.setActive(true) 会报 Session activation failed，
                // 自动回退到无需激活会话的 AudioQueueNewInput 引擎（利用 CanRecordWithoutSessionActivation）
                DiagnosticLog.shared.add("AVAudioSession 失败(\(error.localizedDescription))，尝试 AudioQueue 无会话回退")
                if self.startAudioQueueFallback(fileName: fileName, quality: quality, completion: completion) {
                    return
                }
                completion(.failure(error))
            }
        }
    }

    private func startAudioQueueFallback(fileName: String, quality: AudioQualityPreset, completion: @escaping (Result<URL, Error>) -> Void) -> Bool {
        let base = (fileName as NSString).deletingPathExtension
        let wavName = "\(base).wav"
        let wavURL = RecordingStore.recordingsDirectory().appendingPathComponent(wavName)
        self.liveSamples = []
        self.currentRecordDuration = 0
        self.currentLevel = 0

        let ok = AudioQueueTapRecorder.shared.start(outputURL: wavURL, sampleRate: min(quality.sampleRate, 44100)) { [weak self] level, elapsed in
            guard let self = self else { return }
            self.currentLevel = level
            self.currentRecordDuration = elapsed
            self.liveSamples.append(level)
            if self.liveSamples.count > 600 {
                self.liveSamples.removeFirst(self.liveSamples.count - 600)
            }
        }
        if ok {
            self.usingAudioQueueFallback = true
            self.activeFileURL = wavURL
            self.activeFileName = wavName
            self.isRecording = true
            self.isPaused = false
            DiagnosticLog.shared.add("AudioQueue 无会话通话录音已启动: \(wavName)")
            completion(.success(wavURL))
            return true
        }
        DiagnosticLog.shared.add("AudioQueue 无会话回退同样启动失败")
        return false
    }

    func togglePauseRecording() {
        guard let rec = recorder, isRecording else { return }
        if isPaused {
            rec.record()
            isPaused = false
        } else {
            rec.pause()
            isPaused = true
        }
    }

    func stopRecording() -> (url: URL, fileName: String, duration: TimeInterval, samples: [Float])? {
        if usingAudioQueueFallback, let url = activeFileURL, let name = activeFileName {
            let res = AudioQueueTapRecorder.shared.stop()
            usingAudioQueueFallback = false
            activeFileURL = nil
            activeFileName = nil
            isRecording = false
            isPaused = false
            currentLevel = 0
            currentRecordDuration = 0
            return (url, name, max(res.duration, 0.1), res.samples)
        }

        guard let rec = recorder, let url = activeFileURL, let name = activeFileName else {
            return nil
        }
        let dur = max(rec.currentTime, currentRecordDuration)
        rec.stop()
        stopMeterTimer()

        let normalized = Self.resampleWaveform(from: liveSamples, targetCount: 64)
        self.recorder = nil
        self.activeFileURL = nil
        self.activeFileName = nil
        self.isRecording = false
        self.isPaused = false
        self.currentLevel = 0
        self.currentRecordDuration = 0

        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        return (url, name, dur, normalized)
    }

    private func startMeterTimer() {
        stopMeterTimer()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self = self, let rec = self.recorder, !self.isPaused else { return }
            rec.updateMeters()
            let power = rec.averagePower(forChannel: 0) // -160 ... 0
            let clamped = max(-60.0, min(0.0, power))
            let normalized = Float((clamped + 60.0) / 60.0)
            let curved = pow(normalized, 1.5)
            self.currentLevel = curved
            self.currentRecordDuration = rec.currentTime
            self.liveSamples.append(max(0.05, min(1.0, curved)))
            if self.liveSamples.count > 600 {
                self.liveSamples.removeFirst(self.liveSamples.count - 600)
            }
        }
    }

    private func stopMeterTimer() {
        meterTimer?.invalidate()
        meterTimer = nil
    }

    // MARK: - 播放
    func togglePlay(item: RecordingItem, url: URL) {
        if playingItemID == item.id {
            if isPlaying {
                player?.pause()
                isPlaying = false
                stopPlaybackTimer()
            } else {
                player?.rate = playbackRate
                player?.play()
                isPlaying = true
                startPlaybackTimer()
            }
            return
        }

        stopPlayback()
        guard FileManager.default.fileExists(atPath: url.path) else {
            let msg = "音频文件不存在: \(url.lastPathComponent)"
            DiagnosticLog.shared.add(msg)
            RecordingStore.shared.showToast(msg)
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            // 仅传最纯净的 .playback + .default，不传 .allowBluetooth / .allowAirPlay 避免 OSStatus -50
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.enableRate = true
            p.volume = 1.0
            p.rate = playbackRate
            p.prepareToPlay()
            guard p.play() else {
                let msg = "播放器启动失败: \(url.lastPathComponent)"
                DiagnosticLog.shared.add(msg)
                RecordingStore.shared.showToast(msg)
                return
            }

            self.player = p
            self.playingItemID = item.id
            self.playbackDuration = p.duration
            self.playbackTime = 0
            self.isPlaying = true
            self.startPlaybackTimer()
            DiagnosticLog.shared.add("开始播放: \(item.title) (\(Int(p.duration))s)")
        } catch {
            // 若 AVAudioSession 抛错则再尝试直接用 AVAudioPlayer 默认会话播放
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.delegate = self
                p.enableRate = true
                p.volume = 1.0
                p.rate = playbackRate
                p.prepareToPlay()
                if p.play() {
                    self.player = p
                    self.playingItemID = item.id
                    self.playbackDuration = p.duration
                    self.playbackTime = 0
                    self.isPlaying = true
                    self.startPlaybackTimer()
                    DiagnosticLog.shared.add("兜底播放成功: \(item.title)")
                    return
                }
            } catch {}
            let msg = "播放失败: \(error.localizedDescription)"
            DiagnosticLog.shared.add(msg)
            RecordingStore.shared.showToast(msg)
        }
    }

    func seek(to fraction: Double) {
        guard let p = player else { return }
        let clamped = max(0, min(1, fraction))
        p.currentTime = p.duration * clamped
        playbackTime = p.currentTime
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if let p = player, isPlaying {
            p.rate = rate
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        stopPlaybackTimer()
        isPlaying = false
        playingItemID = nil
        playbackTime = 0
        playbackDuration = 0
    }

    private func startPlaybackTimer() {
        stopPlaybackTimer()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self, let p = self.player else { return }
            self.playbackTime = p.currentTime
        }
    }

    private func stopPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    // MARK: - 波形工具
    static func resampleWaveform(from source: [Float], targetCount: Int = 64) -> [Float] {
        guard !source.isEmpty else {
            return makeGentlePlaceholder(count: targetCount)
        }
        if source.count <= targetCount {
            var out = source
            while out.count < targetCount {
                out.append(0.08)
            }
            return out
        }
        var result: [Float] = []
        let bucket = Double(source.count) / Double(targetCount)
        for i in 0..<targetCount {
            let start = Int(Double(i) * bucket)
            let end = min(source.count, Int(Double(i + 1) * bucket))
            let slice = source[start..<max(start + 1, end)]
            let avg = slice.reduce(0, +) / Float(slice.count)
            result.append(max(0.05, min(1.0, avg * 1.15)))
        }
        return result
    }

    static func extractWaveform(from url: URL, targetCount: Int = 64) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat,
                frameCapacity: AVAudioFrameCount(min(file.length, 44100 * 60 * 5))
              ) else {
            return makeGentlePlaceholder(count: targetCount)
        }
        do {
            try file.read(into: buffer)
        } catch {
            return makeGentlePlaceholder(count: targetCount)
        }
        guard let channelData = buffer.floatChannelData?[0] else {
            return makeGentlePlaceholder(count: targetCount)
        }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return makeGentlePlaceholder(count: targetCount) }
        let stride = max(1, frameCount / targetCount)
        var bars: [Float] = []
        for i in 0..<targetCount {
            let start = i * stride
            let end = min(frameCount, start + stride)
            if start >= frameCount { break }
            var sum: Float = 0
            for j in start..<end {
                let v = abs(channelData[j])
                sum += v
            }
            let rms = sum / Float(max(1, end - start))
            bars.append(rms)
        }
        let maxVal = bars.max() ?? 1.0
        guard maxVal > 0.0001 else { return makeGentlePlaceholder(count: targetCount) }
        return bars.map { max(0.06, min(1.0, $0 / maxVal)) }
    }

    static func makeGentlePlaceholder(count: Int = 64, seed: Int = 7) -> [Float] {
        var result: [Float] = []
        var x: UInt64 = UInt64(bitPattern: Int64(seed)) &* 1103515245 &+ 12345
        for i in 0..<max(1, count) {
            x = x &* 1103515245 &+ 12345
            let r = Float((x >> 16) % 100) / 100.0
            let wave = sin(Double(i) * 0.45) * 0.35 + 0.5
            let val: Float = r > 0.72 ? 0.08 : max(0.12, min(0.96, Float(wave) * (0.4 + r * 0.6)))
            result.append(val)
        }
        return result
    }
}

extension AudioService: AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.stopPlayback()
            self.onPlaybackFinished?()
        }
    }
}
