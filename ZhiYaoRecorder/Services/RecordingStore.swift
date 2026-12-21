import Foundation
import Combine
import SwiftUI
import AVFoundation
import CoreMedia
import AudioToolbox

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

    static let trPrimaryDir = URL(fileURLWithPath: "/var/mobile/Media/DCIM/TrollRecorder", isDirectory: true)
    static let trLegacyDir = URL(fileURLWithPath: "/var/mobile/Media/TrollRecorder", isDirectory: true)
    private static let supportedAudioExtensions: Set<String> = ["m4a", "wav", "caf", "mp3", "aac", "flac", "ogg"]

    private init() {
        self.settings = AppSettings.load()
        Self.ensureDirectories()
        self.metadataURL = Self.recordingsDirectory().appendingPathComponent("zhiyao_recordings_meta_v4.json")
        self.loadItems()
        if settings.enableFaceID {
            AuthService.shared.isLocked = true
        }
        // 首帧渲染后再异步扫描历史录音与启动监听，避免主线程卡死或启动崩溃
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.purgeExpiredIfNeeded()
            if self.settings.enableWebDAVServer {
                WebDAVServer.shared.start(port: self.settings.webDAVPort)
            }
            self.setupCallMonitor()
            self.setupDarwinBridge()
            if self.settings.floatingBallCallDetect && self.settings.appAllowFloatingBall {
                GlobalHUDController.shared.prepareHiddenIfNeeded()
            }
            if self.settings.checkUpdatesOnLaunch {
                self.checkForUpdates(silent: true)
            }
            DispatchQueue.global(qos: .utility).async {
                self.scanExistingTRAppRecordings(silent: true)
            }
        }
    }

    private func setupDarwinBridge() {
        let bridge = DarwinNotifyBridge.shared
        bridge.onCommand = { [weak self] name in
            guard let self = self else { return }
            switch name {
            case DarwinNotifyBridge.cmdStart:
                if !self.audio.isRecording {
                    self.startNewRecording(source: .memo)
                }
            case DarwinNotifyBridge.cmdStop:
                if self.audio.isRecording {
                    self.stopCurrentRecording()
                }
            case DarwinNotifyBridge.cmdToggle:
                if self.audio.isRecording {
                    self.stopCurrentRecording()
                } else {
                    self.startNewRecording(source: .memo)
                }
            case DarwinNotifyBridge.trWeChatUpdate:
                if self.settings.wechatCallAssistant && self.settings.autoRecord && !self.audio.isRecording {
                    self.startNewRecording(source: .wechat, title: "微信通话")
                }
            default:
                break
            }
        }
        bridge.startObserving()
    }

    private var activeCallRecordingSource: RecordingSource = .memo
    private var activeCallRecordingTitle: String? = nil

    private func setupCallMonitor() {
        let monitor = CallMonitorService.shared
        monitor.onCallDialing = { [weak self] source, _ in
            guard let self = self else { return }
            guard self.settings.serviceEnabled else { return }
            if self.settings.floatingBallCallDetect && self.settings.appAllowFloatingBall {
                GlobalHUDController.shared.show()
            }
        }
        monitor.onCallConnected = { [weak self] source, label in
            guard let self = self else { return }
            DiagnosticLog.shared.add("触发通话接通: \(label) service=\(self.settings.serviceEnabled) auto=\(self.settings.autoRecord) appAllow=\(self.settings.appAllowAutoRecord) isRec=\(self.audio.isRecording)")
            guard self.settings.serviceEnabled else { return }
            if self.settings.floatingBallCallDetect && self.settings.appAllowFloatingBall {
                GlobalHUDController.shared.show()
            }
            guard self.settings.autoRecord,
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
            if !self.settings.floatingBallAlwaysShow {
                GlobalHUDController.shared.hide()
            }
        }
        if settings.autoRecord && settings.serviceEnabled {
            monitor.startMonitoring()
        }
    }

    /// 优先使用 TRApp (TrollRecorder) 的真实保存路径 /var/mobile/Media/DCIM/TrollRecorder
    /// 若当前环境无权限写入（如模拟器/未赋予 no-sandbox），自动回退到 Documents/ZhiYaoRecordings
    static func recordingsDirectory() -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: trPrimaryDir.path) && fm.isWritableFile(atPath: trPrimaryDir.path) {
            return trPrimaryDir
        }
        do {
            try fm.createDirectory(at: trPrimaryDir, withIntermediateDirectories: true)
            if fm.isWritableFile(atPath: trPrimaryDir.path) {
                return trPrimaryDir
            }
        } catch {
            // 回退到沙盒目录
        }
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("ZhiYaoRecordings", isDirectory: true)
    }

    static func ensureDirectories() {
        let dir = recordingsDirectory()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    static func isUsingSharedTRAppPath() -> Bool {
        recordingsDirectory().path == trPrimaryDir.path
    }

    func fileURL(for item: RecordingItem) -> URL {
        if item.fileName.hasPrefix("/") {
            return URL(fileURLWithPath: item.fileName)
        }
        return Self.recordingsDirectory().appendingPathComponent(item.fileName)
    }

    /// 扫描 TRApp 已有录音目录（/var/mobile/Media/DCIM/TrollRecorder 与 /var/mobile/Media/TrollRecorder）
    /// 1. 自动过滤 waveform.* 波形缓存文件与空文件
    /// 2. 自动解析同级目录内的 .json / .plist / .meta / .txt 元数据提取联系人、号码、来去电/微信来源与时长
    /// 3. 极速读取 AVURLAsset 真实音频时长（不解码整文件，避免卡顿）
    @discardableResult
    func scanExistingTRAppRecordings(silent: Bool = false) -> Int {
        let fm = FileManager.default
        let scanRoots = [Self.trPrimaryDir, Self.trLegacyDir, Self.recordingsDirectory()]
        let snapshotItems = items
        var existingPaths = Set(snapshotItems.map { fileURL(for: $0).standardizedFileURL.path })
        var newItems: [RecordingItem] = []
        var seenRoots = Set<String>()
        var loggedSampleFolder = false

        for root in scanRoots {
            let stdRoot = root.standardizedFileURL.path
            guard !seenRoots.contains(stdRoot), fm.fileExists(atPath: stdRoot) else { continue }
            seenRoots.insert(stdRoot)

            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let url as URL in enumerator {
                let lowerName = url.lastPathComponent.lowercased()
                let ext = url.pathExtension.lowercased()
                guard Self.supportedAudioExtensions.contains(ext) else { continue }
                // 过滤波形缓存与临时文件
                if lowerName.hasPrefix("waveform.") || lowerName.contains(".waveform.") || lowerName.hasPrefix("._") {
                    continue
                }
                // 同目录若已有 audio.mixed.m4a，跳过纯分轨/冗余文件以外的常规重复命名保留主音频
                let stdPath = url.standardizedFileURL.path
                guard !existingPaths.contains(stdPath) else { continue }

                let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey])
                guard vals?.isRegularFile == true else { continue }

                let fileSize = Int64(vals?.fileSize ?? 0)
                if fileSize < 1024 { continue }
                // 自动清理之前测试失败留下的空壳 ZY_*/AQTEST_*.wav 文件
                if (lowerName.hasPrefix("zy_") || lowerName.hasPrefix("aqtest_")) && ext == "wav" && fileSize < 8192 {
                    try? fm.removeItem(at: url)
                    continue
                }

                let parentURL = url.deletingLastPathComponent()
                let parentName = parentURL.lastPathComponent
                let baseName = url.deletingPathExtension().lastPathComponent
                let created = vals?.creationDate ?? vals?.contentModificationDate ?? Date()

                // 解析同目录元数据
                let isSubdir = parentURL.standardizedFileURL.path != stdRoot
                let meta = Self.parseFolderMetadata(folderURL: parentURL, logSample: isSubdir && !loggedSampleFolder)
                if !loggedSampleFolder && isSubdir {
                    loggedSampleFolder = true
                }

                // 真实音频时长（只读 header）
                let assetDuration = CMTimeGetSeconds(AVURLAsset(url: url).duration)
                let duration = (assetDuration.isFinite && assetDuration > 0) ? assetDuration : (meta.duration ?? 0)

                let inferredSource = meta.source ?? Self.inferSource(from: "\(parentName) \(baseName)")
                let displayTitle: String = {
                    if let t = meta.title, !t.isEmpty { return t }
                    if let p = meta.phone, !p.isEmpty { return p }
                    if parentURL.standardizedFileURL.path != stdRoot && parentName != "TrollRecorder" && parentName != "ZhiYaoRecordings" {
                        return parentName
                    }
                    return baseName
                }()

                let safeSeed = (parentName + baseName).utf8.reduce(0) { ($0 &* 31) &+ Int($1) }
                let samples = AudioService.makeGentlePlaceholder(count: 64, seed: safeSeed)

                let storedName: String = {
                    let mainRoot = Self.recordingsDirectory().standardizedFileURL.path + "/"
                    if stdPath.hasPrefix(mainRoot) {
                        return String(stdPath.dropFirst(mainRoot.count))
                    }
                    return stdPath
                }()

                let item = RecordingItem(
                    title: displayTitle,
                    contactDetail: meta.phone ?? inferredSource.displayName,
                    source: inferredSource,
                    createdAt: meta.date ?? created,
                    duration: duration,
                    format: ext,
                    fileName: storedName,
                    samples: samples,
                    transcript: meta.transcript ?? "",
                    locationName: meta.location ?? "",
                    notes: stdPath.contains("TrollRecorder") ? "来自 TRApp 目录" : "",
                    fileSizeBytes: fileSize
                )
                newItems.append(item)
                existingPaths.insert(stdPath)
            }
        }

        let addedCount = newItems.count
        DispatchQueue.main.async {
            if addedCount > 0 {
                self.items.append(contentsOf: newItems)
                self.items.sort { $0.createdAt > $1.createdAt }
                self.saveItems()
                DiagnosticLog.shared.add("扫描完成，加载 \(addedCount) 条真实录音（已过滤波形缓存）")
                self.hydrateWaveformsInBackground()
            }
            if !silent {
                self.showToast(addedCount > 0 ? "已加载 \(addedCount) 条真实录音" : "未发现新的录音文件")
            }
        }
        return addedCount
    }

    private func hydrateWaveformsInBackground() {
        let targets = Array(activeItems.prefix(25))
        DispatchQueue.global(qos: .background).async {
            for item in targets where !item.isSampleDemo {
                let url = self.fileURL(for: item)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                let realSamples = AudioService.extractWaveform(from: url, targetCount: 64)
                DispatchQueue.main.async {
                    if let idx = self.items.firstIndex(where: { $0.id == item.id }) {
                        self.items[idx].samples = realSamples
                    }
                }
            }
            DispatchQueue.main.async {
                self.saveItems()
            }
        }
    }

    private struct ParsedFolderMeta {
        var title: String?
        var phone: String?
        var source: RecordingSource?
        var duration: TimeInterval?
        var date: Date?
        var location: String?
        var transcript: String?
    }

    private static func parseFolderMetadata(folderURL: URL, logSample: Bool) -> ParsedFolderMeta {
        var out = ParsedFolderMeta()
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else {
            return out
        }

        if logSample {
            let names = children.map { $0.lastPathComponent }.sorted().prefix(12).joined(separator: ", ")
            DiagnosticLog.shared.add("样例目录[\(folderURL.lastPathComponent)]文件: \(names)")
        }

        let metaFiles = children.filter {
            let e = $0.pathExtension.lowercased()
            return e == "json" || e == "plist" || e == "meta"
        }

        for file in metaFiles {
            guard let data = try? Data(contentsOf: file), data.count < 512_000 else { continue }
            var dict: [String: Any]?
            if let jsonObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                dict = jsonObj
            } else if let plistObj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                dict = plistObj
            }
            guard let d = dict else { continue }
            if logSample {
                let keys = d.keys.sorted().prefix(20).joined(separator: ", ")
                DiagnosticLog.shared.add("样例元数据[\(file.lastPathComponent)]键: \(keys)")
                if let primary = d["PrimaryCall"] as? [String: Any] {
                    let pkeys = primary.keys.sorted().prefix(25).joined(separator: ", ")
                    DiagnosticLog.shared.add("PrimaryCall 子键: \(pkeys)")
                }
            }
            parseTRAppManifest(d, into: &out)
            extractFields(from: d, into: &out)
        }
        return out
    }

    /// 针对 TRApp 4.8.2 的 manifest.plist 结构精准解析
    /// PrimaryCall 子键: Address, BundleDisplayName, BundleIdentifier, CallHistoryIdentifier,
    /// ConnectedAt, Direction, DisconnectedAt, Name, State, Type, UUID
    private static func parseTRAppManifest(_ dict: [String: Any], into out: inout ParsedFolderMeta) {
        if let dur = dict["Duration"] as? NSNumber, dur.doubleValue > 0 {
            out.duration = dur.doubleValue
        }
        if let created = dict["CreatedAt"] as? Date {
            out.date = created
        } else if let createdNum = dict["CreatedAt"] as? NSNumber, createdNum.doubleValue > 1_000_000_000 {
            let secs = createdNum.doubleValue > 10_000_000_000 ? createdNum.doubleValue / 1000.0 : createdNum.doubleValue
            out.date = Date(timeIntervalSince1970: secs)
        }

        let candidateCall: [String: Any]? = {
            if let p = dict["PrimaryCall"] as? [String: Any] { return p }
            if let arr = dict["ActiveCalls"] as? [[String: Any]], let first = arr.first { return first }
            return nil
        }()

        if let call = candidateCall {
            let rawName = (call["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let rawAddress = (call["Address"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let bundleDisplay = (call["BundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let bundleID = ((call["BundleIdentifier"] as? String) ?? "").lowercased()

            if !rawAddress.isEmpty {
                out.phone = rawAddress
            }
            // 若 Name 是空或等于泛称（如 "电话" / "微信" / BundleDisplayName），优先显示真实号码 Address
            let genericNames: Set<String> = ["电话", "Phone", "微信", "WeChat", "通话", "Call", bundleDisplay]
            if !rawName.isEmpty && !genericNames.contains(rawName) {
                out.title = rawName
            } else if !rawAddress.isEmpty {
                out.title = rawAddress
            } else if !rawName.isEmpty {
                out.title = rawName
            } else if !bundleDisplay.isEmpty {
                out.title = bundleDisplay
            }

            // 来源与方向
            if bundleID.contains("tencent.xin") || bundleID.contains("wechat") || bundleID.contains("weixin") || bundleDisplay.contains("微信") {
                out.source = .wechat
            } else if let dirStr = call["Direction"] as? String {
                let d = dirStr.lowercased()
                if d.contains("out") { out.source = .outgoing }
                else if d.contains("in") { out.source = .incoming }
            } else if let dirNum = call["Direction"] as? NSNumber {
                // TRApp 中通常 1 = incoming / 2 = outgoing（或 0/1）
                if dirNum.intValue == 2 || dirNum.intValue == 1 {
                    out.source = dirNum.intValue == 2 ? .outgoing : .incoming
                }
            }

            // 开始时间兜底
            if out.date == nil, let conn = call["ConnectedAt"] as? Date {
                out.date = conn
            }
        }
    }

    private static func extractFields(from dict: [String: Any], into out: inout ParsedFolderMeta) {
        for (rawKey, val) in dict {
            let k = rawKey.lowercased()
            if let nested = val as? [String: Any] {
                extractFields(from: nested, into: &out)
                continue
            }
            if let str = val as? String, !str.trimmingCharacters(in: .whitespaces).isEmpty {
                if out.title == nil && (k.contains("contactname") || k.contains("displayname") || k.contains("remark") || k.contains("nickname") || k == "name" || k == "title" || k.contains("caller")) {
                    out.title = str
                }
                if out.phone == nil && (k.contains("phone") || k.contains("number") || k.contains("destination") || k.contains("participant") || k.contains("remote")) {
                    out.phone = str
                }
                if out.location == nil && (k.contains("location") || k.contains("address") || k.contains("place")) {
                    out.location = str
                }
                if out.transcript == nil && (k.contains("transcript") || k.contains("caption")) {
                    out.transcript = str
                }
                let lower = str.lowercased()
                if out.source == nil {
                    if lower.contains("wechat") || lower.contains("micromessenger") || lower.contains("weixin") || lower.contains("微信") {
                        out.source = .wechat
                    } else if lower.contains("incoming") || lower.contains("来电") {
                        out.source = .incoming
                    } else if lower.contains("outgoing") || lower.contains("去电") {
                        out.source = .outgoing
                    }
                }
            } else if let num = val as? NSNumber {
                if k == "duration" || k == "length" {
                    let v = num.doubleValue
                    if v > 0 && v < 86400 * 7 { out.duration = v }
                } else if k.contains("incoming") && num.boolValue {
                    out.source = .incoming
                } else if k.contains("outgoing") && num.boolValue {
                    out.source = .outgoing
                } else if (k.contains("wechat") || k.contains("weixin")) && num.boolValue {
                    out.source = .wechat
                }
            } else if let dt = val as? Date, out.date == nil {
                out.date = dt
            }
        }
    }

    private static func inferSource(from name: String) -> RecordingSource {
        let lower = name.lowercased()
        if lower.contains("wechat") || lower.contains("weixin") || lower.contains("micromessenger") || lower.contains("wx") || lower.contains("微信") {
            return .wechat
        }
        if lower.contains("incoming") || lower.contains("in_") || lower.contains("来电") {
            return .incoming
        }
        if lower.contains("outgoing") || lower.contains("out_") || lower.contains("去电") {
            return .outgoing
        }
        return .memo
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
        BackgroundKeepAliveService.shared.stop()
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
                if self.settings.playRecordWarning && !self.settings.silentMode {
                    AudioServicesPlaySystemSound(1113)
                }
                if self.settings.hapticFeedback && !self.settings.silentMode {
                    NotificationHapticsService.shared.impact(.medium)
                }
                if self.settings.notifyOnStart && self.settings.showStartBanner && !self.settings.silentMode {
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
                DarwinNotifyBridge.shared.post(DarwinNotifyBridge.notifyDidStart)
                DiagnosticLog.shared.add("开始录音: \(source.displayName) (\(ext.uppercased()))")
                self.showToast("开始录音 · \(ext.uppercased())")
            case .failure(let error):
                let msg = "录音启动失败: \(error.localizedDescription)"
                DiagnosticLog.shared.add(msg)
                self.showToast(msg)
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
            format: (result.fileName as NSString).pathExtension.lowercased().isEmpty ? settings.fileFormat.rawValue : (result.fileName as NSString).pathExtension.lowercased(),
            fileName: result.fileName,
            samples: result.samples,
            transcript: captionText,
            locationName: settings.recordLocation ? LocationService.shared.lastLocationText : "",
            notes: "",
            fileSizeBytes: size
        )
        items.insert(item, at: 0)
        saveItems()

        if settings.hapticFeedback && !settings.silentMode {
            NotificationHapticsService.shared.notify(.success)
        }
        if settings.notifyOnEnd && settings.showEndBanner && !settings.silentMode {
            NotificationHapticsService.shared.sendNotification(
                title: "知遥录音 · 已保存",
                body: self.settings.showNotificationDetail ? "时长 \(item.formattedDuration) · \(item.formattedFileSize)" : "录音已完成",
                sound: self.settings.soundNotification,
                badgeCount: self.settings.showBadge ? 0 : nil
            )
        }
        if settings.openAppOnEnd, let url = URL(string: "zhiyaorecorder://open") {
            DispatchQueue.main.async {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        DarwinNotifyBridge.shared.post(DarwinNotifyBridge.notifyDidStop)
        DiagnosticLog.shared.add("保存录音: \(item.title) (\(item.formattedDuration))")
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

    func exportCSVURL() -> URL? {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("知遥录音_清单导出.csv")
        var csv = "标题,来源,号码/备注,日期时间,格式,时长(秒),大小(字节),地点,转写文字\n"
        let esc: (String) -> String = { s in
            let cleaned = s.replacingOccurrences(of: "\"", with: "\"\"").replacingOccurrences(of: "\n", with: " ")
            return "\"\(cleaned)\""
        }
        for item in activeItems {
            let row = [
                esc(item.title),
                esc(item.source.displayName),
                esc(item.contactDetail),
                esc(item.formattedDate),
                esc(item.format),
                String(format: "%.1f", item.duration),
                String(item.fileSizeBytes),
                esc(item.locationName),
                esc(item.transcript)
            ].joined(separator: ",")
            csv += row + "\n"
        }
        guard let data = csv.data(using: .utf8) else { return nil }
        try? data.write(to: outURL, options: .atomic)
        return outURL
    }

    func totalStorageSizeFormatted() -> String {
        let total = activeItems.reduce(Int64(0)) { $0 + max(0, $1.fileSizeBytes) }
        let mb = Double(total) / (1024.0 * 1024.0)
        if mb < 1024 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.2f GB", mb / 1024.0)
    }

    func resetAllSettings() {
        self.settings = AppSettings()
        showToast("已恢复默认设置")
    }

    /// 真实检查 GitHub Releases 最新版本（支持 /releases/latest 与 /releases 列表双兜底）
    func checkForUpdates(silent: Bool = false) {
        let primaryURL = URL(string: "https://api.github.com/repos/linjianyi1998/ZhiYaoRecorder/releases/latest")!
        let fallbackURL = URL(string: "https://api.github.com/repos/linjianyi1998/ZhiYaoRecorder/releases?per_page=1")!
        fetchLatestRelease(from: primaryURL, fallback: fallbackURL, silent: silent)
    }

    private func fetchLatestRelease(from url: URL, fallback: URL?, silent: Bool) {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("ZhiYaoRecorder/2.9.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err = err {
                    if let fb = fallback {
                        self.fetchLatestRelease(from: fb, fallback: nil, silent: silent)
                        return
                    }
                    let msg = "检查更新失败: \(err.localizedDescription)"
                    DiagnosticLog.shared.add(msg)
                    if !silent { self.showToast(msg) }
                    return
                }
                guard let data = data, status == 200 else {
                    if let fb = fallback {
                        self.fetchLatestRelease(from: fb, fallback: nil, silent: silent)
                        return
                    }
                    let msg = "检查更新失败 (HTTP \(status))"
                    DiagnosticLog.shared.add(msg)
                    if !silent { self.showToast(msg) }
                    return
                }

                var tag: String?
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    tag = obj["tag_name"] as? String
                } else if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], let first = arr.first {
                    tag = first["tag_name"] as? String
                }

                guard let rawTag = tag, !rawTag.isEmpty else {
                    if let fb = fallback {
                        self.fetchLatestRelease(from: fb, fallback: nil, silent: silent)
                        return
                    }
                    let msg = "未解析到版本号 (HTTP \(status))"
                    DiagnosticLog.shared.add(msg)
                    if !silent { self.showToast(msg) }
                    return
                }

                let latest = rawTag.replacingOccurrences(of: "v", with: "")
                let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.9.0"
                if latest != current && latest.compare(current, options: .numeric) == .orderedDescending {
                    self.showToast("发现新版本 \(rawTag)，可前往 GitHub 下载")
                    DiagnosticLog.shared.add("检测到新版本: \(rawTag)（当前 \(current)）")
                } else if !silent {
                    self.showToast("当前已是最新版本 v\(current)")
                }
            }
        }.resume()
    }
}

// MARK: - 颜色辅助
extension Color {
    static let zyPrimary = Color(red: 0.08, green: 0.37, blue: 0.66)
    static let zyWaveFill = Color(red: 0.89, green: 0.93, blue: 0.96)
    static let zyWaveBar = Color(red: 0.11, green: 0.36, blue: 0.62)
}
