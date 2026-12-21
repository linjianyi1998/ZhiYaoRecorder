import Foundation
import SwiftUI

// MARK: - 录音来源
enum RecordingSource: String, Codable, CaseIterable, Identifiable {
    case wechat = "wechat"
    case incoming = "incoming"
    case outgoing = "outgoing"
    case memo = "memo"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wechat: return "微信通话"
        case .incoming: return "来电录音"
        case .outgoing: return "去电录音"
        case .memo: return "语音备忘"
        }
    }

    var systemIcon: String {
        switch self {
        case .wechat: return "bubble.left.and.bubble.right.fill"
        case .incoming: return "phone.arrow.down.left"
        case .outgoing: return "phone.arrow.up.right"
        case .memo: return "waveform"
        }
    }
}

// MARK: - 录音条目
struct RecordingItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var contactDetail: String
    var source: RecordingSource
    var createdAt: Date
    var duration: TimeInterval
    var format: String // m4a / wav / caf
    var fileName: String
    var samples: [Float] // 归一化波形 0.05...1.0
    var transcript: String
    var locationName: String
    var notes: String
    var isDeleted: Bool = false
    var deletedAt: Date? = nil
    var fileSizeBytes: Int64 = 0
    var isSampleDemo: Bool = false

    var formattedDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年MM月dd日 HH:mm"
        return f.string(from: createdAt)
    }

    var formattedDuration: String {
        let total = max(0, Int(duration.rounded()))
        let m = total / 60
        let s = total % 60
        if m >= 60 {
            let h = m / 60
            let rm = m % 60
            return "\(h)小时\(rm)分钟\(s)秒"
        } else if m > 0 {
            return "\(m)分钟\(s)秒"
        } else {
            return "\(s)秒"
        }
    }

    var relativeTimeString: String {
        let now = Date()
        let diff = now.timeIntervalSince(createdAt)
        if diff < 60 {
            return "刚刚"
        } else if diff < 3600 {
            return "\(Int(diff / 60))分钟前"
        } else if diff < 86400 {
            return "\(Int(diff / 3600))小时前"
        } else if diff < 86400 * 7 {
            return "\(Int(diff / 86400))天前"
        } else if diff < 86400 * 14 {
            return "上周"
        } else if diff < 86400 * 30 {
            return "\(Int(diff / (86400 * 7)))周前"
        } else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "zh_CN")
            f.dateFormat = "M月d日"
            return f.string(from: createdAt)
        }
    }

    var formattedFileSize: String {
        if fileSizeBytes <= 0 { return "0 KB" }
        let kb = Double(fileSizeBytes) / 1024.0
        if kb < 1024 {
            return String(format: "%.0f KB", kb)
        }
        return String(format: "%.2f MB", kb / 1024.0)
    }
}

// MARK: - 音频输出配置
enum AudioFileFormat: String, Codable, CaseIterable, Identifiable {
    case m4a = "m4a"
    case wav = "wav"
    case caf = "caf"
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
}

enum AudioQualityPreset: String, Codable, CaseIterable, Identifiable {
    case standard = "标准 (44.1kHz / 64kbps)"
    case high = "高清 (44.1kHz / 128kbps)"
    case studio = "无损 (48kHz / 256kbps)"
    var id: String { rawValue }

    var sampleRate: Double {
        switch self {
        case .standard, .high: return 44100
        case .studio: return 48000
        }
    }

    var bitRate: Int {
        switch self {
        case .standard: return 64000
        case .high: return 128000
        case .studio: return 256000
        }
    }
}

enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色模式"
    case dark = "深色模式"
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum BackgroundStyle: String, Codable, CaseIterable, Identifiable {
    case mist = "柔和云雾"
    case pure = "纯净素白"
    case aurora = "冰蓝极光"
    var id: String { rawValue }
}

enum CombineChannelMode: String, Codable, CaseIterable, Identifiable {
    case stereo = "立体声双通道"
    case mono = "单声道合并"
    case split = "分轨保存"
    var id: String { rawValue }
}

// MARK: - 全免费设置模型（对照截图全部 12+1 组）
struct AppSettings: Codable {
    // 1. 通话录音
    var autoRecord: Bool = true
    var recordOnAnswer: Bool = true
    var quickRecord: Bool = true
    var playRecordWarning: Bool = false

    // 2. 通知与提醒
    var notifyOnStart: Bool = true
    var notifyOnEnd: Bool = true
    var hapticFeedback: Bool = true
    var showStartBanner: Bool = true
    var showEndBanner: Bool = true
    var soundNotification: Bool = false
    var showBadge: Bool = true
    var showNotificationDetail: Bool = true
    var openAppOnEnd: Bool = false

    // 3. 悬浮球（默认不在主界面常驻遮挡内容，仅按需开启或通话时提示）
    var floatingBallAlwaysShow: Bool = false
    var floatingBallCallDetect: Bool = true
    var floatingBallLongPressAction: String = "打开实时字幕"
    var floatingBallSize: Double = 46.0
    var floatingBallIdleOpacity: Double = 0.78
    var floatingBallShowLevelMeter: Bool = true
    var floatingBallShowOnLockScreen: Bool = false
    var floatingBallHideInScreenshot: Bool = false

    // 4. 实时字幕（已免费开放）
    var liveCaptionEnabled: Bool = false
    var captionFontSize: Double = 16.0
    var captionMaxLines: Int = 3
    var captionStaySeconds: Double = 4.0
    var captionStyle: String = "毛玻璃深色"
    var captionHideInScreenshot: Bool = false

    // 5. 应用程序（已免费开放）
    var appAllowAutoRecord: Bool = true
    var appAllowFloatingBall: Bool = true
    var appAllowLiveCaption: Bool = true
    var recordAllUnknownNumbers: Bool = true
    var contactExceptions: String = ""
    var wechatCallAssistant: Bool = true

    // 6. 显示与外观（已免费开放）
    var backgroundStyle: BackgroundStyle = .mist
    var appearanceMode: AppearanceMode = .system
    var interfaceLanguage: String = "简体中文"
    var showContactName: Bool = true
    var showContactAvatar: Bool = false
    var showLargeIcon: Bool = true
    var showWaveformPreview: Bool = true

    // 7. 位置服务（已免费开放）
    var recordLocation: Bool = false
    var handleLocationChanges: Bool = false
    var reverseGeocode: Bool = true

    // 8. 内容共享（已免费开放）
    var exportMetadata: Bool = true
    var smartCloudArchive: Bool = false
    var customExportNameTemplate: String = "{date}_{contact}_{source}"
    var enableWebDAVServer: Bool = false
    var webDAVPort: Int = 8080
    var allowBrowserAccess: Bool = true

    // 9. 本地存储（已免费开放）
    var useRecycleBin: Bool = true
    var iCloudBackup: Bool = false
    var deleteExpiredRecordings: Bool = false
    var expireDays: Int = 30

    // 10. 网络存储（已免费开放）
    var networkProvider: String = "自定义 WebDAV"
    var networkEndpoint: String = ""
    var networkUsername: String = ""
    var networkPassword: String = ""
    var networkMode: String = "仅手动备份"
    var useCellularNetwork: Bool = false

    // 11. 后处理与输出（已免费开放）
    var keepAllChannels: Bool = true
    var realtimeEncoding: Bool = true
    var combineMode: CombineChannelMode = .mono
    var fileFormat: AudioFileFormat = .m4a
    var audioQuality: AudioQualityPreset = .high

    // 12. 自动化（已免费开放）
    var silentMode: Bool = false
    var physicalButtonCombo: String = "未绑定"
    var onBackupFinishAction: String = "无"
    var onRecordStartAction: String = "显示悬浮球"
    var onRecordEndAction: String = "生成波形预览"
    var onIncomingCallAction: String = "自动开始录音"
    var onOutgoingCallAction: String = "自动开始录音"

    // 13. 高级选项（已免费开放）
    var checkUpdatesOnLaunch: Bool = false
    var enableFaceID: Bool = false
    var enableLaunchDaemon: Bool = true

    // 运行状态标识（非隐私，用于顶部盾牌弹窗显示）
    var serviceEnabled: Bool = true
}

// MARK: - 存储键
extension AppSettings {
    static let storageKey = "com.zhiyao.recorder.settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: AppSettings.storageKey)
        }
    }
}
