import Foundation
import AVFoundation
import Speech

/// 真机运行诊断日志（方便在 iPhone 14 Pro / iOS 16.4.1 TrollStore 上排查权限、目录、通话事件与 Tap 状态）
final class DiagnosticLog: ObservableObject {
    static let shared = DiagnosticLog()

    @Published var entries: [String] = []
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private init() {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.3.0"
        let bld = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2301"
        add("知遥录音 v\(ver) (\(bld)) 初始化完成")
    }

    func add(_ message: String) {
        let line = "[\(formatter.string(from: Date()))] \(message)"
        DispatchQueue.main.async {
            self.entries.insert(line, at: 0)
            if self.entries.count > 120 {
                self.entries.removeLast(self.entries.count - 120)
            }
        }
    }

    func environmentSnapshot() -> String {
        let fm = FileManager.default
        let primary = RecordingStore.trPrimaryDir.path
        let legacy = RecordingStore.trLegacyDir.path
        let current = RecordingStore.recordingsDirectory().path
        let micStatus: String = {
            switch AVAudioSession.sharedInstance().recordPermission {
            case .granted: return "已授权"
            case .denied: return "已拒绝"
            case .undetermined: return "未申请"
            @unknown default: return "未知"
            }
        }()
        let speechStatus: String = {
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return "已授权"
            case .denied: return "已拒绝"
            case .restricted: return "受限制"
            case .notDetermined: return "未申请"
            @unknown default: return "未知"
            }
        }()
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.3.0"
        let bld = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2301"
        let lines = [
            "版本: \(ver) (\(bld))",
            "当前录音目录: \(current)",
            "TRApp 主目录存在: \(fm.fileExists(atPath: primary)) / 可写: \(fm.isWritableFile(atPath: primary))",
            "TRApp 旧目录存在: \(fm.fileExists(atPath: legacy)) / 可读: \(fm.isReadableFile(atPath: legacy))",
            "麦克风权限: \(micStatus)",
            "语音识别权限: \(speechStatus)",
            "通话监听状态: \(CallMonitorService.shared.statusDescription)",
            "--- 最近事件 ---"
        ]
        return (lines + entries.prefix(40)).joined(separator: "\n")
    }
}
