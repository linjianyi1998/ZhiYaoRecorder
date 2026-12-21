import Foundation
import Combine
import SwiftUI
import AVFoundation

final class RecordingStore: ObservableObject {
    static let shared = RecordingStore()

    @Published var items: [RecordingItem] = []
    @Published var settings: AppSettings {
        didSet {
            settings.save()
            syncServices()
        }
    }
    @Published var selectedSourceFilter: RecordingSource? = nil
    @Published var searchText: String = ""
    @Published var toastMessage: String? = nil

    private let metadataURL: URL
    private let audio = AudioService.shared

    private init() {
        self.settings = AppSettings.load()
        self.metadataURL = Self.recordingsDirectory().appendingPathComponent("recordings_meta.json")
        Self.ensureDirectories()
        self.loadItems()
        self.purgeExpiredIfNeeded()
        if settings.enableWebDAVServer {
            WebDAVServer.shared.start(port: settings.webDAVPort)
        }
        if settings.enableFaceID {
            AuthService.shared.isLocked = true
        }
        setupCallMonitor()
    }

    private var activeCallRecordingSource: RecordingSource = .memo
    private var activeCallRecordingTitle: String? = nil

    private func setupCallMonitor() {
        let monitor = CallMonitorService.shared
        monitor.onCallConnected = { [weak self] source, label in
            guard let self = self else { return }
            guard self.settings.serviceEnabled,
                  self.settings.autoRecord,
                  self.settings.appAllowAutoRecord,
                  !self.audio.isRecording else { return }
            self.activeCallRecordingSource = source
            self.activeCallRecordingTitle = label
            self.startNewRecording(source: source, title: label)
        }
        monitor.onCallEnded = { [weak self] source, label in
            guard let self = self else { return }
            if self.audio.isRecording {
                self.stopCurrentRecording(
                    defaultTitle: self.activeCallRecordingTitle ?? label,
                    source: self.activeCallRecordingSource == .memo ? source : self.activeCallRecordingSource
                )
                self.activeCallRecordingSource = .memo
                self.activeCallRecordingTitle = nil
            }
        }
        if settings.autoRecord && settings.serviceEnabled {
            monitor.startMonitoring()
        }
    }

    static func recordingsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("ZhiYaoRecordings", isDirectory: true)
        return dir
    }

    static func ensureDirectories() {
        let dir = recordingsDirectory()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    func fileURL(for item: RecordingItem) -> URL {
        Self.recordingsDirectory().appendingPathComponent(item.fileName)
    }

    var activeItems: [RecordingItem] {
        items
            .filter { !$0.isDeleted }
            .filter { selectedSourceFilter == nil || $0.source == selectedSourceFilter }
            .filter {
                searchText.trimmingCharacters(in: .whitespaces).isEmpty ||
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.contactDetail.localizedCaseInsensitiveContains(searchText) ||
                $0.transcript.localizedCaseInsensitiveContains(searchText) ||
                $0.notes.localizedCaseInsensitiveContains(searchText)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var trashedItems: [RecordingItem] {
        items
            .filter { $0.isDeleted }
            .sorted { ($0.deletedAt ?? $0.createdAt) > ($1.deletedAt ?? $1.createdAt) }
    }

    func loadItems() {
        guard FileManager.default.fileExists(atPath: metadataURL.path),
              let data = try? Data(contentsOf: metadataURL),
              let decoded = try? JSONDecoder().decode([RecordingItem].self, from: data) else {
            self.items = []
            return
        }
        self.items = decoded
    }

    func saveItems() {
        Self.ensureDirectories()
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    func syncServices() {
        if settings.enableWebDAVServer {
            if !WebDAVServer.shared.isRunning {
                WebDAVServer.shared.start(port: settings.webDAVPort)
            }
        } else {
            if WebDAVServer.shared.isRunning {
                WebDAVServer.shared.stop()
            }
        }
        if settings.autoRecord && settings.serviceEnabled {
            CallMonitorService.shared.startMonitoring()
        } else {
            CallMonitorService.shared.stopMonitoring()
        }
    }

    func showToast(_ msg: String) {
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.2)) {
                self.toastMessage = msg
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                if self.toastMessage == msg {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        self.toastMessage = nil
                    }
                }
            }
        }
    }

    // MARK: - 录音控制
    func startNewRecording(source: RecordingSource = .memo, title: String? = nil) {
        guard settings.serviceEnabled else {
            showToast("服务已停止，请在设置右上角重新开启")
            return
        }
        self.activeCallRecordingSource = source
        self.activeCallRecordingTitle = title
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let ext = settings.fileFormat.rawValue
        let fileName = "ZY_\(formatter.string(from: Date())).\(ext)"

        if settings.recordLocation {
            LocationService.shared.requestAndFetch(reverseGeocode: settings.reverseGeocode)
        }

        audio.startRecording(format: settings.fileFormat, quality: settings.audioQuality, fileName: fileName) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success:
                if self.settings.hapticFeedback {
                    NotificationHapticsService.shared.impact(.medium)
                }
                if self.settings.notifyOnStart && self.settings.showStartBanner {
                    NotificationHapticsService.shared.sendNotification(
                        title: "知遥录音 · 已开始",
                        body: self.settings.showNotificationDetail ? "正在录制 \(source.displayName) (\(ext.uppercased()))" : "录音进行中",
                        sound: self.settings.soundNotification,
                        badgeCount: self.settings.showBadge ? 1 : nil
                    )
                }
                if self.settings.liveCaptionEnabled && self.settings.appAllowLiveCaption {
                    SpeechCaptionService.shared.startLiveCaption(staySeconds: self.settings.captionStaySeconds)
                }
                self.showToast("开始录音 · \(ext.uppercased())")
            case .failure(let error):
                self.showToast(error.localizedDescription)
            }
        }
    }

    func stopCurrentRecording(defaultTitle: String? = nil, source: RecordingSource = .memo) {
        guard let result = audio.stopRecording() else { return }
        if SpeechCaptionService.shared.isListening {
            SpeechCaptionService.shared.stopLiveCaption()
        }

        let size = (try? FileManager.default.attributesOfItem(atPath: result.url.path)[.size] as? Int64) ?? 0
        let captionText = SpeechCaptionService.shared.liveText
        SpeechCaptionService.shared.liveText = ""

        let timeTitleFormatter = DateFormatter()
        timeTitleFormatter.locale = Locale(identifier: "zh_CN")
        timeTitleFormatter.dateFormat = "录音 M-d HH:mm"

        let item = RecordingItem(
            title: defaultTitle ?? timeTitleFormatter.string(from: Date()),
            contactDetail: source.displayName,
            source: source,
            createdAt: Date(),
            duration: result.duration,
            format: settings.fileFormat.rawValue,
            fileName: result.fileName,
            samples: result.samples,
            transcript: captionText,
            locationName: settings.recordLocation ? LocationService.shared.lastLocationText : "",
            notes: "",
            fileSizeBytes: size
        )
        items.insert(item, at: 0)
        saveItems()

        if settings.hapticFeedback {
            NotificationHapticsService.shared.notify(.success)
        }
        if settings.notifyOnEnd && settings.showEndBanner {
            NotificationHapticsService.shared.sendNotification(
                title: "知遥录音 · 已保存",
                body: self.settings.showNotificationDetail ? "时长 \(item.formattedDuration) · \(item.formattedFileSize)" : "录音已完成",
                sound: self.settings.soundNotification,
                badgeCount: self.settings.showBadge ? 0 : nil
            )
        }
        showToast("已保存录音（\(item.formattedDuration)）")
    }

    // MARK: - 增删改查
    func updateItem(_ item: RecordingItem) {
        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            items[idx] = item
            saveItems()
        }
    }

    func moveToTrashOrDelete(_ item: RecordingItem) {
        if audio.playingItemID == item.id {
            audio.stopPlayback()
        }
        if settings.useRecycleBin && !item.isDeleted {
            if let idx = items.firstIndex(where: { $0.id == item.id }) {
                items[idx].isDeleted = true
                items[idx].deletedAt = Date()
                saveItems()
                showToast("已移入回收站")
            }
        } else {
            permanentlyDelete(item)
        }
    }

    func restoreItem(_ item: RecordingItem) {
        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            items[idx].isDeleted = false
            items[idx].deletedAt = nil
            saveItems()
            showToast("已恢复录音")
        }
    }

    func permanentlyDelete(_ item: RecordingItem) {
        if audio.playingItemID == item.id {
            audio.stopPlayback()
        }
        let url = fileURL(for: item)
        try? FileManager.default.removeItem(at: url)
        items.removeAll { $0.id == item.id }
        saveItems()
        showToast("已彻底删除")
    }

    func emptyTrash() {
        let doomed = trashedItems
        for item in doomed {
            let url = fileURL(for: item)
            try? FileManager.default.removeItem(at: url)
        }
        items.removeAll { $0.isDeleted }
        saveItems()
        showToast("回收站已清空")
    }

    func purgeExpiredIfNeeded() {
        guard settings.deleteExpiredRecordings else { return }
        let cutoff = Date().addingTimeInterval(-Double(max(1, settings.expireDays)) * 86400)
        let expired = items.filter { $0.createdAt < cutoff }
        guard !expired.isEmpty else { return }
        for item in expired {
            try? FileManager.default.removeItem(at: fileURL(for: item))
        }
        items.removeAll { $0.createdAt < cutoff }
        saveItems()
    }

    func importAudio(from sourceURL: URL) {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }
        let ext = sourceURL.pathExtension.lowercased().isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
        let fileName = "IMP_\(Int(Date().timeIntervalSince1970)).\(ext)"
        let destURL = Self.recordingsDirectory().appendingPathComponent(fileName)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let size = (try? FileManager.default.attributesOfItem(atPath: destURL.path)[.size] as? Int64) ?? 0
            let samples = AudioService.extractWaveform(from: destURL, targetCount: 64)
            let duration = (try? AVAudioPlayer(contentsOf: destURL).duration) ?? 0
            let item = RecordingItem(
                title: sourceURL.deletingPathExtension().lastPathComponent,
                contactDetail: "外部导入",
                source: .memo,
                createdAt: Date(),
                duration: duration,
                format: ext,
                fileName: fileName,
                samples: samples,
                transcript: "",
                locationName: "",
                notes: "",
                fileSizeBytes: size
            )
            items.insert(item, at: 0)
            saveItems()
            showToast("已导入音频")
        } catch {
            showToast("导入失败: \(error.localizedDescription)")
        }
    }

    func addDemoSamples() {
        let now = Date()
        let demos: [RecordingItem] = [
            RecordingItem(
                title: "示例微信通话",
                contactDetail: "演示数据 · 可左滑删除",
                source: .wechat,
                createdAt: now.addingTimeInterval(-3 * 86400),
                duration: 52,
                format: "m4a",
                fileName: "demo_wechat.m4a",
                samples: AudioService.makeGentlePlaceholder(count: 64, seed: 11),
                transcript: "这是一条知遥录音的界面演示条目，实际录音会生成真实音频文件与波形。",
                locationName: "",
                notes: "示例条目",
                fileSizeBytes: 0,
                isSampleDemo: true
            ),
            RecordingItem(
                title: "18400001234",
                contactDetail: "演示来电 · 可左滑删除",
                source: .incoming,
                createdAt: now.addingTimeInterval(-4 * 86400),
                duration: 12,
                format: "m4a",
                fileName: "demo_in.m4a",
                samples: AudioService.makeGentlePlaceholder(count: 64, seed: 23),
                transcript: "",
                locationName: "",
                notes: "示例条目",
                fileSizeBytes: 0,
                isSampleDemo: true
            ),
            RecordingItem(
                title: "18800005678",
                contactDetail: "演示去电 · 可左滑删除",
                source: .outgoing,
                createdAt: now.addingTimeInterval(-8 * 86400),
                duration: 278,
                format: "m4a",
                fileName: "demo_out.m4a",
                samples: AudioService.makeGentlePlaceholder(count: 64, seed: 37),
                transcript: "",
                locationName: "",
                notes: "示例条目",
                fileSizeBytes: 0,
                isSampleDemo: true
            )
        ]
        items.insert(contentsOf: demos, at: 0)
        saveItems()
        showToast("已添加 3 条演示录音")
    }

    func exportMetadataURL() -> URL? {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("知遥录音_元数据导出.json")
        guard let data = try? JSONEncoder().encode(activeItems) else { return nil }
        try? data.write(to: outURL, options: .atomic)
        return outURL
    }
}

// MARK: - 颜色辅助
extension Color {
    static let zyPrimary = Color(red: 0.08, green: 0.37, blue: 0.66)
    static let zyWaveFill = Color(red: 0.89, green: 0.93, blue: 0.96)
    static let zyWaveBar = Color(red: 0.11, green: 0.36, blue: 0.62)
}
