import SwiftUI

// 1. 通话录音
struct CallRecordingSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @StateObject private var callMonitor = CallMonitorService.shared
    @State private var aqTesting: Bool = false
    @State private var aqStatus: String = "未测试"

    var body: some View {
        Form {
            Section("通话监听状态") {
                LabeledContent("监听状态", value: callMonitor.statusDescription)
                if !callMonitor.currentNumber.isEmpty {
                    LabeledContent("当前通话", value: callMonitor.currentNumber)
                }
                LabeledContent("底层引擎", value: "CallKit + TelephonyUtilities")
                LabeledContent("音频采集", value: "AVAudioRecorder + AudioQueue")
            }
            Section("录制策略") {
                Toggle("自动录音", isOn: $store.settings.autoRecord)
                Toggle("接通时录音", isOn: $store.settings.recordOnAnswer)
                Toggle("快速录音", isOn: $store.settings.quickRecord)
                Toggle("播放录音警告", isOn: $store.settings.playRecordWarning)
            }
            Section("AudioQueue 低层引擎真机测试") {
                LabeledContent("测试状态", value: aqStatus)
                Button(aqTesting ? "停止 AudioQueue 测试并保存" : "启动 AudioQueue WAV 采集测试") {
                    if aqTesting {
                        let res = AudioQueueTapRecorder.shared.stop()
                        aqTesting = false
                        aqStatus = String(format: "已停止（%.1f 秒）", res.duration)
                        DiagnosticLog.shared.add("AudioQueue 测试停止: \(aqStatus)")
                        store.showToast(aqStatus)
                    } else {
                        let name = "AQTEST_\(Int(Date().timeIntervalSince1970)).wav"
                        let url = RecordingStore.recordingsDirectory().appendingPathComponent(name)
                        let ok = AudioQueueTapRecorder.shared.start(outputURL: url) { level, elapsed in
                            aqStatus = String(format: "采集中 %.1fs / 电平 %.2f", elapsed, level)
                        }
                        if ok {
                            aqTesting = true
                            DiagnosticLog.shared.add("AudioQueue 测试启动成功: \(name)")
                        } else {
                            aqStatus = "启动失败（详见诊断日志）"
                            DiagnosticLog.shared.add("AudioQueue 测试启动失败")
                        }
                    }
                }
                Button("模拟微信通话触发测试") {
                    DarwinNotifyBridge.shared.post(DarwinNotifyBridge.trWeChatUpdate)
                    store.showToast("已发送微信桥接测试通知")
                }
            }
            Section("权限说明") {
                Text("v2.4.0 已内置桌面「知遥小组件」(WidgetKit)，可在桌面长按添加快速开始/停止录音。电话/Telegram 走 CallKit 自动检测，微信通话可由跨进程桥接通知自动联动。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("通话录音")
    }
}

// 2. 通知与提醒
struct NotificationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("提醒与触感") {
                Toggle("开始时提醒", isOn: $store.settings.notifyOnStart)
                Toggle("结束时提醒", isOn: $store.settings.notifyOnEnd)
                Toggle("触感反馈", isOn: $store.settings.hapticFeedback)
            }
            Section("系统通知") {
                Toggle("显示开始通知", isOn: $store.settings.showStartBanner)
                Toggle("显示结束通知", isOn: $store.settings.showEndBanner)
                Toggle("显示有声通知", isOn: $store.settings.soundNotification)
                Toggle("显示通知角标", isOn: $store.settings.showBadge)
                Toggle("显示通知详情", isOn: $store.settings.showNotificationDetail)
                Toggle("结束时启动应用", isOn: $store.settings.openAppOnEnd)
            }
            Section {
                Button("立即测试通知与触感") {
                    NotificationHapticsService.shared.requestAuthorization()
                    if store.settings.hapticFeedback {
                        NotificationHapticsService.shared.notify(.success)
                    }
                    NotificationHapticsService.shared.sendNotification(
                        title: "知遥录音 · 测试通知",
                        body: "通知与触感反馈工作正常。",
                        sound: store.settings.soundNotification,
                        badgeCount: store.settings.showBadge ? 1 : nil
                    )
                    store.showToast("已发送测试通知与震动")
                }
                Button("申请通知权限") {
                    NotificationHapticsService.shared.requestAuthorization()
                    store.showToast("已请求系统通知权限")
                }
                Button("清除应用角标") {
                    NotificationHapticsService.shared.clearBadge()
                    store.showToast("角标已清除")
                }
            }
        }
        .navigationTitle("通知与提醒")
    }
}

// 3. 悬浮球
struct FloatingBallSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let actions = ["打开实时字幕", "开始/停止录音", "无动作"]

    var body: some View {
        Form {
            Section("显示与识别") {
                Toggle("始终显示", isOn: $store.settings.floatingBallAlwaysShow)
                Toggle("通话场景识别", isOn: $store.settings.floatingBallCallDetect)
                Toggle("声级计", isOn: $store.settings.floatingBallShowLevelMeter)
                Toggle("在锁定屏幕显示", isOn: $store.settings.floatingBallShowOnLockScreen)
                Toggle("截屏时隐藏", isOn: $store.settings.floatingBallHideInScreenshot)
            }
            Section("外观与手势") {
                Picker("长按动作", selection: $store.settings.floatingBallLongPressAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                VStack(alignment: .leading) {
                    Text("悬浮球尺寸：\(Int(store.settings.floatingBallSize)) pt")
                    Slider(value: $store.settings.floatingBallSize, in: 42...78, step: 1)
                }
                VStack(alignment: .leading) {
                    Text(String(format: "闲置透明度：%.0f%%", store.settings.floatingBallIdleOpacity * 100))
                    Slider(value: $store.settings.floatingBallIdleOpacity, in: 0.35...1.0, step: 0.05)
                }
            }
        }
        .navigationTitle("悬浮球")
    }
}

// 4. 实时字幕（免费）
struct LiveCaptionSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var caption: SpeechCaptionService
    private let styles = ["毛玻璃深色", "纯净白底"]

    var body: some View {
        Form {
            Section("字幕开关（全部免费）") {
                Toggle("启用实时字幕", isOn: $store.settings.liveCaptionEnabled)
                Button(caption.isListening ? "停止实时字幕测试" : "立即开启实时字幕测试") {
                    if caption.isListening {
                        caption.stopLiveCaption()
                    } else {
                        caption.startLiveCaption(staySeconds: store.settings.captionStaySeconds)
                    }
                }
                if !caption.statusMessage.isEmpty {
                    Text(caption.statusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Section("字幕样式") {
                VStack(alignment: .leading) {
                    Text("字体尺寸：\(Int(store.settings.captionFontSize)) pt")
                    Slider(value: $store.settings.captionFontSize, in: 12...28, step: 1)
                }
                Stepper("显示行数：\(store.settings.captionMaxLines) 行", value: $store.settings.captionMaxLines, in: 1...6)
                VStack(alignment: .leading) {
                    Text(String(format: "停留时长：%.0f 秒", store.settings.captionStaySeconds))
                    Slider(value: $store.settings.captionStaySeconds, in: 1...15, step: 1)
                }
                Picker("调节样式", selection: $store.settings.captionStyle) {
                    ForEach(styles, id: \.self) { Text($0).tag($0) }
                }
                Toggle("截屏时隐藏", isOn: $store.settings.captionHideInScreenshot)
            }
            Section("字幕样式预览") {
                Text("知遥录音实时字幕效果预览：今天下午三点开会。")
                    .font(.system(size: store.settings.captionFontSize, weight: .medium))
                    .lineLimit(store.settings.captionMaxLines)
                    .foregroundColor(store.settings.captionStyle == "纯净白底" ? .primary : .white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(store.settings.captionStyle == "纯净白底" ? Color.white : Color.black.opacity(0.78))
                    )
            }
        }
        .navigationTitle("实时字幕")
    }
}

// 5. 应用程序
struct AppIntegrationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("权限与联动") {
                Toggle("允许自动录音", isOn: $store.settings.appAllowAutoRecord)
                Toggle("允许唤醒悬浮球", isOn: $store.settings.appAllowFloatingBall)
                Toggle("允许实时字幕", isOn: $store.settings.appAllowLiveCaption)
            }
            Section("号码与助理规则") {
                Toggle("所有陌生号码录音", isOn: $store.settings.recordAllUnknownNumbers)
                Toggle("微信通话助理", isOn: $store.settings.wechatCallAssistant)
                TextField("联系人例外（逗号分隔）", text: $store.settings.contactExceptions)
            }
        }
        .navigationTitle("应用程序")
    }
}

// 6. 显示与外观
struct AppearanceSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let langs = ["简体中文", "English"]

    var body: some View {
        Form {
            Section("主题") {
                Picker("背景样式", selection: $store.settings.backgroundStyle) {
                    ForEach(BackgroundStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("界面样式", selection: $store.settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("界面语言", selection: $store.settings.interfaceLanguage) {
                    ForEach(langs, id: \.self) { Text($0).tag($0) }
                }
            }
            Section("列表展示") {
                Toggle("显示联系人姓名", isOn: $store.settings.showContactName)
                Toggle("显示联系人头像", isOn: $store.settings.showContactAvatar)
                Toggle("显示大图标", isOn: $store.settings.showLargeIcon)
                Toggle("显示波形预览", isOn: $store.settings.showWaveformPreview)
            }
        }
        .navigationTitle("显示与外观")
    }
}

// 7. 位置服务
struct LocationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("定位选项") {
                Toggle("录音定位", isOn: $store.settings.recordLocation)
                Toggle("处理位置变化", isOn: $store.settings.handleLocationChanges)
                Toggle("逆地理编码", isOn: $store.settings.reverseGeocode)
            }
            Section {
                Button("测试获取当前位置") {
                    LocationService.shared.requestAndFetch(reverseGeocode: store.settings.reverseGeocode)
                    store.showToast("正在定位...")
                }
                if !LocationService.shared.lastLocationText.isEmpty {
                    LabeledContent("最近位置", value: LocationService.shared.lastLocationText)
                    Button("清除位置缓存", role: .destructive) {
                        LocationService.shared.lastLocationText = ""
                        store.showToast("已清除位置缓存")
                    }
                }
            }
        }
        .navigationTitle("位置服务")
    }
}

// 8. 内容共享（内置真实 HTTP/WebDAV 服务）
struct ContentSharingSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var webdav: WebDAVServer
    @State private var shareMetaURL: URL? = nil
    @State private var showShare: Bool = false

    var body: some View {
        Form {
            Section("导出选项") {
                Toggle("导出元数据", isOn: $store.settings.exportMetadata)
                Toggle("智能云归档", isOn: $store.settings.smartCloudArchive)
                TextField("自定义导出名称", text: $store.settings.customExportNameTemplate)
                Button("导出当前元数据 JSON") {
                    if let url = store.exportMetadataURL() {
                        shareMetaURL = url
                        showShare = true
                    }
                }
                Button("导出录音清单 CSV（Excel 可读）") {
                    if let url = store.exportCSVURL() {
                        shareMetaURL = url
                        showShare = true
                    }
                }
            }
            Section("局域网 WebDAV / 浏览器访问") {
                Toggle("启用 WebDAV 服务器", isOn: $store.settings.enableWebDAVServer)
                Toggle("从浏览器访问", isOn: $store.settings.allowBrowserAccess)
                Stepper("端口：\(store.settings.webDAVPort)", value: $store.settings.webDAVPort, in: 1024...65535)
                LabeledContent("状态", value: webdav.statusText)
                if !webdav.serverURL.isEmpty {
                    LabeledContent("访问地址", value: webdav.serverURL)
                    Button("复制访问地址") {
                        UIPasteboard.general.string = webdav.serverURL
                        store.showToast("已复制：\(webdav.serverURL)")
                    }
                }
            }
        }
        .navigationTitle("内容共享")
        .sheet(isPresented: $showShare) {
            if let url = shareMetaURL {
                ShareSheet(items: [url])
            }
        }
    }
}

// 9. 本地存储
struct LocalStorageSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @Binding var showRecycleBin: Bool

    var body: some View {
        Form {
            Section("存储统计") {
                LabeledContent("有效录音", value: "\(store.activeItems.count) 条")
                LabeledContent("占用空间", value: store.totalStorageSizeFormatted())
                LabeledContent("回收站", value: "\(store.trashedItems.count) 条")
            }
            Section("存储策略") {
                Toggle("使用回收站", isOn: $store.settings.useRecycleBin)
                Toggle("通过 iCloud 备份", isOn: $store.settings.iCloudBackup)
                Toggle("删除过期录音", isOn: $store.settings.deleteExpiredRecordings)
                if store.settings.deleteExpiredRecordings {
                    Stepper("保留天数：\(store.settings.expireDays) 天", value: $store.settings.expireDays, in: 1...365)
                }
            }
            Section("管理") {
                Button("打开回收站（\(store.trashedItems.count) 条）") {
                    showRecycleBin = true
                }
                Button("立即清理过期录音") {
                    store.purgeExpiredIfNeeded()
                    store.showToast("清理完成")
                }
            }
            Section("文件位置（已兼容 TRApp 目录）") {
                LabeledContent("当前保存路径", value: RecordingStore.isUsingSharedTRAppPath() ? "DCIM/TrollRecorder" : "App Documents")
                Text(RecordingStore.recordingsDirectory().path)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Button("重新扫描 TRApp 历史录音") {
                    store.scanExistingTRAppRecordings(silent: false)
                }
            }
        }
        .navigationTitle("本地存储")
    }
}

// 10. 网络存储
struct NetworkStorageSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let providers = ["自定义 WebDAV", "坚果云 WebDAV", "NAS (Synology/QNAP)", "本地备份"]
    private let modes = ["仅手动备份", "仅 Wi-Fi 自动备份", "始终自动备份"]
    @State private var testResult: String = ""
    @State private var isTesting: Bool = false

    var body: some View {
        Form {
            Section("服务配置") {
                Picker("服务提供商", selection: $store.settings.networkProvider) {
                    ForEach(providers, id: \.self) { Text($0).tag($0) }
                }
                Picker("服务模式", selection: $store.settings.networkMode) {
                    ForEach(modes, id: \.self) { Text($0).tag($0) }
                }
                Toggle("使用蜂窝网络", isOn: $store.settings.useCellularNetwork)
            }
            Section("远端连接信息") {
                TextField("服务器地址 (https://...)", text: $store.settings.networkEndpoint)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                TextField("用户名", text: $store.settings.networkUsername)
                    .autocapitalization(.none)
                SecureField("密码 / 应用专用密码", text: $store.settings.networkPassword)
                Button(isTesting ? "正在测试..." : "测试 WebDAV 连通性") {
                    testRemoteWebDAV()
                }
                .disabled(isTesting || store.settings.networkEndpoint.trimmingCharacters(in: .whitespaces).isEmpty)
                if !testResult.isEmpty {
                    Text(testResult)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("网络存储")
    }

    private func testRemoteWebDAV() {
        guard let url = URL(string: store.settings.networkEndpoint.trimmingCharacters(in: .whitespaces)) else {
            testResult = "地址格式无效"
            return
        }
        isTesting = true
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "OPTIONS"
        let user = store.settings.networkUsername
        let pass = store.settings.networkPassword
        if !user.isEmpty || !pass.isEmpty {
            let auth = "\(user):\(pass)".data(using: .utf8)?.base64EncodedString() ?? ""
            req.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        }
        URLSession.shared.dataTask(with: req) { _, resp, err in
            DispatchQueue.main.async {
                isTesting = false
                if let err = err {
                    testResult = "连接失败：\(err.localizedDescription)"
                } else if let http = resp as? HTTPURLResponse {
                    testResult = "已响应：HTTP \(http.statusCode)"
                } else {
                    testResult = "已连接，但未收到 HTTP 响应"
                }
            }
        }.resume()
    }
}

// 11. 后处理与输出
struct PostProcessingSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("音频格式与质量") {
                Picker("文件格式", selection: $store.settings.fileFormat) {
                    ForEach(AudioFileFormat.allCases) { Text($0.label).tag($0) }
                }
                Picker("音频质量", selection: $store.settings.audioQuality) {
                    ForEach(AudioQualityPreset.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("组合模式", selection: $store.settings.combineMode) {
                    ForEach(CombineChannelMode.allCases) { Text($0.rawValue).tag($0) }
                }
            }
            Section("处理选项") {
                Toggle("保留所有通道", isOn: $store.settings.keepAllChannels)
                Toggle("实时编码", isOn: $store.settings.realtimeEncoding)
                let estKBPerMin: Double = {
                    switch store.settings.fileFormat {
                    case .m4a: return Double(store.settings.audioQuality.bitRate) * 60.0 / 8.0 / 1024.0
                    case .wav: return store.settings.audioQuality.sampleRate * 2.0 * 60.0 / 1024.0
                    case .caf: return store.settings.audioQuality.sampleRate * 1.3 * 60.0 / 1024.0
                    }
                }()
                LabeledContent("预估体积", value: estKBPerMin >= 1024 ? String(format: "%.1f MB/分钟", estKBPerMin / 1024.0) : String(format: "%.0f KB/分钟", estKBPerMin))
            }
        }
        .navigationTitle("后处理与输出")
    }
}

// 12. 自动化
struct AutomationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let actions = ["无", "显示悬浮球", "生成波形预览", "自动开始录音", "开启实时字幕"]

    var body: some View {
        Form {
            Section("模式与按键") {
                Toggle("静默模式", isOn: $store.settings.silentMode)
                TextField("物理按键组合", text: $store.settings.physicalButtonCombo)
            }
            Section("事件动作") {
                Picker("备份同步结束时", selection: $store.settings.onBackupFinishAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                Picker("通话录音开始时", selection: $store.settings.onRecordStartAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                Picker("通话录音结束时", selection: $store.settings.onRecordEndAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                Picker("来电时", selection: $store.settings.onIncomingCallAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                Picker("去电时", selection: $store.settings.onOutgoingCallAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
            }
            Section("快捷指令 URL Scheme") {
                Button("复制开始录音：zhiyaorecorder://start") {
                    UIPasteboard.general.string = "zhiyaorecorder://start"
                    store.showToast("已复制 URL Scheme")
                }
                Button("复制停止录音：zhiyaorecorder://stop") {
                    UIPasteboard.general.string = "zhiyaorecorder://stop"
                    store.showToast("已复制 URL Scheme")
                }
                Button("复制切换录音：zhiyaorecorder://toggle") {
                    UIPasteboard.general.string = "zhiyaorecorder://toggle"
                    store.showToast("已复制 URL Scheme")
                }
                Button("打开系统「快捷指令」App") {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .navigationTitle("自动化")
    }
}

// 13. 高级选项
struct AdvancedSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @State private var showResetConfirm: Bool = false

    var body: some View {
        Form {
            Section("安全与守护") {
                Toggle("启动时检查更新", isOn: $store.settings.checkUpdatesOnLaunch)
                Toggle("启用面容 ID", isOn: $store.settings.enableFaceID)
                Toggle("启动守护", isOn: $store.settings.enableLaunchDaemon)
            }
            Section("排查与跨进程调试") {
                NavigationLink("真机诊断与日志") {
                    DiagnosticsView()
                }
                Button("恢复全部默认设置", role: .destructive) {
                    showResetConfirm = true
                }
            }
            Section("TrollStore 环境说明") {
                Text("本应用专为 iOS 16+ / TrollStore 免签安装构建，使用 ldid 注入 entitlements，无需 Apple 开发者证书签名。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("高级选项")
        .confirmationDialog("确认恢复全部默认设置？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) {
                store.resetAllSettings()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("不会删除任何本地录音文件。")
        }
    }
}
