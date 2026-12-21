import Foundation
import AVFoundation

/// 后台通话监听静音保活服务：
/// 在未安装独立 LaunchDaemon 的单 App 环境下，维持一个零音量、不打断其它 App 音频的后台会话，
/// 降低 iOS 在切到后台后冻结 CallMonitorService 的概率，使来电/Telegram 接通时无需切回本 App 即可自动触发开录。
final class BackgroundKeepAliveService: ObservableObject {
    static let shared = BackgroundKeepAliveService()
    @Published var isActive: Bool = false

    private var silentPlayer: AVAudioPlayer?

    private init() {}

    func start() {
        guard !isActive else { return }
        // 若正在录音则不干扰录音会话
        if AudioService.shared.isRecording { return }

        guard let wavData = Self.makeSilentWAVData(durationSeconds: 1.0, sampleRate: 8000) else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let player = try AVAudioPlayer(data: wavData)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            if player.play() {
                self.silentPlayer = player
                self.isActive = true
                DiagnosticLog.shared.add("后台静音保活已启动")
            }
        } catch {
            DiagnosticLog.shared.add("后台保活启动失败: \(error.localizedDescription)")
        }
    }

    func stop() {
        silentPlayer?.stop()
        silentPlayer = nil
        isActive = false
    }

    private static func makeSilentWAVData(durationSeconds: Double, sampleRate: Int) -> Data? {
        let numSamples = Int(durationSeconds * Double(sampleRate))
        let dataSize = numSamples * 2
        var data = Data(capacity: 44 + dataSize)

        func append(_ s: String) { data.append(s.data(using: .ascii)!) }
        func appendU32(_ v: UInt32) { var le = v.littleEndian; data.append(Data(bytes: &le, count: 4)) }
        func appendU16(_ v: UInt16) { var le = v.littleEndian; data.append(Data(bytes: &le, count: 2)) }

        append("RIFF")
        appendU32(UInt32(36 + dataSize))
        append("WAVE")
        append("fmt ")
        appendU32(16)
        appendU16(1)
        appendU16(1)
        appendU32(UInt32(sampleRate))
        appendU32(UInt32(sampleRate * 2))
        appendU16(2)
        appendU16(16)
        append("data")
        appendU32(UInt32(dataSize))
        data.append(Data(count: dataSize))
        return data
    }
}
