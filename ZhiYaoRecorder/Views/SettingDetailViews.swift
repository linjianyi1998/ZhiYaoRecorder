import SwiftUI

// MARK: - 详情页统一视觉规范修饰器
private struct ZYDetailFormModifier: ViewModifier {
    let style: BackgroundStyle
    let title: String

    func body(content: Content) -> some View {
        ZStack {
            AppBackgroundView(style: style)
            content
                .scrollContentBackground(.hidden)
                .tint(Color.zyPrimary)
                .environment(\.defaultMinListRowHeight, 44)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func zyDetailForm(title: String, style: BackgroundStyle) -> some View {
        modifier(ZYDetailFormModifier(style: style, title: title))
    }
}

// MARK: - 精致图标徽章
private struct MiniBadgeIcon: View {
    let systemName: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(color.opacity(0.14))
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
        }
        .frame(width: 26, height: 26)
    }
}

// MARK: - 统一开关行
private struct StyledToggleRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                MiniBadgeIcon(systemName: icon, color: color)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(.primary)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 统一状态行
private struct StyledStatusRow: View {
    let icon: String
    let color: Color
    let title: String
    let value: String
    var valueColor: Color = .secondary

    var body: some View {
        HStack(spacing: 10) {
            MiniBadgeIcon(systemName: icon, color: color)
            Text(title)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundColor(.primary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 统一操作按钮行
private struct StyledActionRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    var destructive: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                MiniBadgeIcon(systemName: icon, color: destructive ? .red : color)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(destructive ? .red : Color.zyPrimary)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.45))
            }
            .padding(.vertical, 2)
        }
    }
}

// 1. 通话录音
struct CallRecordingSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @StateObject private var callMonitor = CallMonitorService.shared
    @State private var aqTesting: Bool = false
    @State private var aqStatus: String = "未测试"

    var body: some View {
        Form {
            Section("运行状态") {
                StyledStatusRow(icon: "dot.radiowaves.left.and.right", color: .green, title: "监听状态", value: callMonitor.statusDescription, valueColor: .green)
                if !callMonitor.currentNumber.isEmpty {
                    StyledStatusRow(icon: "phone.fill", color: .blue, title: "当前通话", value: callMonitor.currentNumber)
                }
                StyledStatusRow(icon: "cpu", color: .indigo, title: "底层引擎", value: "CallKit + TUCallCenter")
                StyledStatusRow(icon: "waveform", color: .teal, title: "音频采集", value: "AVAudio + AudioQueue")
            }
            Section("录制策略") {
                StyledToggleRow(icon: "record.circle", color: .red, title: "自动录音", subtitle: "来去电时自动启动录制", isOn: $store.settings.autoRecord)
                StyledToggleRow(icon: "phone.connection", color: .green, title: "接通时录音", subtitle: "仅在对方接通后开始", isOn: $store.settings.recordOnAnswer)
                StyledToggleRow(icon: "bolt.circle", color: .orange, title: "快速录音", subtitle: "缩短启动响应延迟", isOn: $store.settings.quickRecord)
                StyledToggleRow(icon: "speaker.wave.2", color: .purple, title: "播放录音警告", subtitle: "开始时播放提示音", isOn: $store.settings.playRecordWarning)
            }
            Section("低层引擎真机测试") {
                StyledStatusRow(icon: "gauge.medium", color: .blue, title: "测试状态", value: aqStatus)
                StyledActionRow(icon: aqTesting ? "stop.fill" : "play.fill", color: aqTesting ? .red : .blue, title: aqTesting ? "停止 AudioQueue 测试并保存" : "启动 AudioQueue WAV 采集测试", subtitle: "测试低层 PCM/WAV 采集链路") {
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
                            aqStatus = "启动失败"
                            DiagnosticLog.shared.add("AudioQueue 测试启动失败")
                        }
                    }
                }
                StyledActionRow(icon: "bubble.left.and.bubble.right.fill", color: .green, title: "模拟微信通话触发测试", subtitle: "发送桥接通知验证自动开录") {
                    DarwinNotifyBridge.shared.post(DarwinNotifyBridge.trWeChatUpdate)
                    store.showToast("已发送微信桥接测试通知")
                }
            }
            Section {
                Text("已内置桌面「知遥小组件」(WidgetKit)，长按桌面即可添加一键开始/停止录音。")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
        .zyDetailForm(title: "通话录音", style: store.settings.backgroundStyle)
    }
}

// 2. 通知与提醒
struct NotificationSettingsView: View {
    @EnvironmentObject var store: RecordingStore

    var body: some View {
        Form {
            Section("提醒与触感") {
                StyledToggleRow(icon: "play.circle", color: .blue, title: "开始时提醒", subtitle: "开始录音时触发提示", isOn: $store.settings.notifyOnStart)
                StyledToggleRow(icon: "stop.circle", color: .orange, title: "结束时提醒", subtitle: "保存录音时触发提示", isOn: $store.settings.notifyOnEnd)
                StyledToggleRow(icon: "hand.tap", color: .purple, title: "触感反馈", subtitle: "启停时伴随轻柔震动", isOn: $store.settings.hapticFeedback)
            }
            Section("系统通知") {
                StyledToggleRow(icon: "bell.badge", color: .red, title: "显示开始通知", isOn: $store.settings.showStartBanner)
                StyledToggleRow(icon: "checkmark.bubble", color: .green, title: "显示结束通知", isOn: $store.settings.showEndBanner)
                StyledToggleRow(icon: "speaker.wave.1", color: .teal, title: "显示有声通知", isOn: $store.settings.soundNotification)
                StyledToggleRow(icon: "app.badge", color: .red, title: "显示通知角标", isOn: $store.settings.showBadge)
                StyledToggleRow(icon: "text.bubble", color: .indigo, title: "显示通知详情", isOn: $store.settings.showNotificationDetail)
                StyledToggleRow(icon: "arrow.up.forward.app", color: .blue, title: "结束时启动应用", isOn: $store.settings.openAppOnEnd)
            }
            Section("快捷测试") {
                StyledActionRow(icon: "bell.and.waves.left.and.right", color: .blue, title: "立即测试通知与触感", subtitle: "触发一次横幅与震动反馈") {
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
                StyledActionRow(icon: "lock.open", color: .green, title: "申请通知权限") {
                    NotificationHapticsService.shared.requestAuthorization()
                    store.showToast("已请求系统通知权限")
                }
                StyledActionRow(icon: "xmark.circle", color: .orange, title: "清除应用角标") {
                    NotificationHapticsService.shared.clearBadge()
                    store.showToast("角标已清除")
                }
            }
        }
        .zyDetailForm(title: "通知与提醒", style: store.settings.backgroundStyle)
    }
}

// 3. 悬浮球
struct FloatingBallSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @StateObject private var hud = GlobalHUDController.shared
    private let actions = ["打开实时字幕", "开始/停止录音", "无动作"]

    var body: some View {
        Form {
            Section("跨 App 全局悬浮窗（TrollStore 宿主）") {
                StyledStatusRow(
                    icon: "macwindow.on.rectangle",
                    color: hud.isShowing ? .green : .gray,
                    title: "宿主状态",
                    value: hud.lastStatus,
                    valueColor: hud.isShowing ? .green : .secondary
                )
                StyledActionRow(
                    icon: hud.isShowing ? "eye.slash.fill" : "play.circle.fill",
                    color: hud.isShowing ? .red : .blue,
                    title: hud.isShowing ? "关闭全局悬浮球" : "立即开启全局悬浮球测试",
                    subtitle: "开启后切回桌面 / 电话 / 微信 / TG 查看效果"
                ) {
                    if hud.isShowing {
                        hud.hide()
                    } else {
                        hud.show()
                    }
                }
            }
            Section("显示与识别") {
                StyledToggleRow(icon: "eye", color: .blue, title: "始终显示", subtitle: "在应用内常驻显示悬浮球（默认关）", isOn: $store.settings.floatingBallAlwaysShow)
                StyledToggleRow(icon: "phone.arrow.up.right.fill", color: .green, title: "通话场景自动弹出", subtitle: "来去电/TG 接通时自动弹出全局悬浮球", isOn: $store.settings.floatingBallCallDetect)
                StyledToggleRow(icon: "waveform.path.ecg", color: .orange, title: "声级计", subtitle: "录音时随音量呼吸波动", isOn: $store.settings.floatingBallShowLevelMeter)
                StyledToggleRow(icon: "lock.display", color: .indigo, title: "在锁定屏幕显示", isOn: $store.settings.floatingBallShowOnLockScreen)
                StyledToggleRow(icon: "eye.slash", color: .gray, title: "截屏时隐藏", isOn: $store.settings.floatingBallHideInScreenshot)
            }
            Section("外观与手势") {
                Picker("长按动作", selection: $store.settings.floatingBallLongPressAction) {
                    ForEach(actions, id: \.self) { Text($0).tag($0) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        MiniBadgeIcon(systemName: "arrow.up.left.and.arrow.down.right", color: .blue)
                        Text("悬浮球尺寸")
                            .font(.system(size: 14.5, weight: .medium))
                        Spacer()
                        Text("\(Int(store.settings.floatingBallSize)) pt")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.zyPrimary)
                    }
                    Slider(value: $store.settings.floatingBallSize, in: 38...72, step: 1)
                }
                .padding(.vertical, 3)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        MiniBadgeIcon(systemName: "circle.lefthalf.filled", color: .purple)
                        Text("闲置透明度")
                            .font(.system(size: 14.5, weight: .medium))
                        Spacer()
                        Text(String(format: "%.0f%%", store.settings.floatingBallIdleOpacity * 100))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.zyPrimary)
                    }
                    Slider(value: $store.settings.floatingBallIdleOpacity, in: 0.35...1.0, step: 0.05)
                }
                .padding(.vertical, 3)
            }
        }
        .zyDetailForm(title: "悬浮球", style: store.settings.backgroundStyle)
    }
}

// 4. 实时字幕
struct LiveCaptionSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var caption: SpeechCaptionService
    private let styles = ["毛玻璃深色", "纯净白底"]

    var body: some View {
        Form {
            Section("字幕开关（全部免费）") {
                StyledToggleRow(icon: "captions.bubble", color: .indigo, title: "启用实时字幕", subtitle: "录音时实时显示中文识别文字", isOn: $store.settings.liveCaptionEnabled)
                StyledActionRow(icon: caption.isListening ? "stop.fill" : "mic.fill", color: caption.isListening ? .red : .indigo, title: caption.isListening ? "停止实时字幕测试" : "立即开启实时字幕测试") {
                    if caption.isListening {
                        caption.stopLiveCaption()
                    } else {
                        caption.startLiveCaption(staySeconds: store.settings.captionStaySeconds)
                    }
                }
                if !caption.statusMessage.isEmpty {
                    Text(caption.statusMessage)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            Section("样式调节") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        MiniBadgeIcon(systemName: "textformat.size", color: .blue)
                        Text("字体尺寸")
                            .font(.system(size: 14.5, weight: .medium))
                        Spacer()
                        Text("\(Int(store.settings.captionFontSize)) pt")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.zyPrimary)
                    }
                    Slider(value: $store.settings.captionFontSize, in: 12...28, step: 1)
                }
                .padding(.vertical, 3)
                Stepper("显示行数：\(store.settings.captionMaxLines) 行", value: $store.settings.captionMaxLines, in: 1...6)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        MiniBadgeIcon(systemName: "timer", color: .orange)
                        Text("停留时长")
                            .font(.system(size: 14.5, weight: .medium))
                        Spacer()
                        Text(String(format: "%.0f 秒", store.settings.captionStaySeconds))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color.zyPrimary)
                    }
                    Slider(value: $store.settings.captionStaySeconds, in: 1...15, step: 1)
                }
                .padding(.vertical, 3)
                Picker("调节样式", selection: $store.settings.captionStyle) {
                    ForEach(styles, id: \.self) { Text($0).tag($0) }
                }
                StyledToggleRow(icon: "eye.slash", color: .gray, title: "截屏时隐藏", isOn: $store.settings.captionHideInScreenshot)
            }
            Section("效果预览") {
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
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            }
        }
        .zyDetailForm(title: "实时字幕", style: store.settings.backgroundStyle)
    }
}

// 5. 应用程序
struct AppIntegrationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("权限与联动") {
                StyledToggleRow(icon: "mic.badge.plus", color: .blue, title: "允许自动录音", isOn: $store.settings.appAllowAutoRecord)
                StyledToggleRow(icon: "smallcircle.filled.circle", color: .teal, title: "允许唤醒悬浮球", isOn: $store.settings.appAllowFloatingBall)
                StyledToggleRow(icon: "captions.bubble", color: .indigo, title: "允许实时字幕", isOn: $store.settings.appAllowLiveCaption)
            }
            Section("号码与助理规则") {
                StyledToggleRow(icon: "person.crop.circle.badge.questionmark", color: .orange, title: "所有陌生号码录音", isOn: $store.settings.recordAllUnknownNumbers)
                StyledToggleRow(icon: "bubble.left.and.bubble.right.fill", color: .green, title: "微信通话助理", subtitle: "兼容微信桥接通知联动", isOn: $store.settings.wechatCallAssistant)
                TextField("联系人例外（逗号分隔）", text: $store.settings.contactExceptions)
                    .font(.system(size: 14))
            }
        }
        .zyDetailForm(title: "应用程序", style: store.settings.backgroundStyle)
    }
}

// 6. 显示与外观
struct AppearanceSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let langs = ["简体中文", "English"]

    var body: some View {
        Form {
            Section("主题风格") {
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
                StyledToggleRow(icon: "person.text.rectangle", color: .blue, title: "显示联系人姓名", isOn: $store.settings.showContactName)
                StyledToggleRow(icon: "person.circle", color: .teal, title: "显示联系人头像", isOn: $store.settings.showContactAvatar)
                StyledToggleRow(icon: "square.grid.2x2", color: .orange, title: "显示大图标", isOn: $store.settings.showLargeIcon)
                StyledToggleRow(icon: "waveform", color: .indigo, title: "显示波形预览", isOn: $store.settings.showWaveformPreview)
            }
        }
        .zyDetailForm(title: "显示与外观", style: store.settings.backgroundStyle)
    }
}

// 7. 位置服务
struct LocationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    var body: some View {
        Form {
            Section("定位选项") {
                StyledToggleRow(icon: "location", color: .blue, title: "录音定位", subtitle: "在录音时附加地理标签", isOn: $store.settings.recordLocation)
                StyledToggleRow(icon: "figure.walk", color: .green, title: "处理位置变化", isOn: $store.settings.handleLocationChanges)
                StyledToggleRow(icon: "map", color: .orange, title: "逆地理编码", subtitle: "将坐标转为中文地址", isOn: $store.settings.reverseGeocode)
            }
            Section("定位测试与缓存") {
                StyledActionRow(icon: "location.circle", color: .blue, title: "测试获取当前位置") {
                    LocationService.shared.requestAndFetch(reverseGeocode: store.settings.reverseGeocode)
                    store.showToast("正在定位...")
                }
                if !LocationService.shared.lastLocationText.isEmpty {
                    StyledStatusRow(icon: "mappin.and.ellipse", color: .red, title: "最近位置", value: LocationService.shared.lastLocationText)
                    StyledActionRow(icon: "trash", color: .red, title: "清除位置缓存", destructive: true) {
                        LocationService.shared.lastLocationText = ""
                        store.showToast("已清除位置缓存")
                    }
                }
            }
        }
        .zyDetailForm(title: "位置服务", style: store.settings.backgroundStyle)
    }
}

// 8. 内容共享
struct ContentSharingSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var webdav: WebDAVServer
    @State private var shareMetaURL: URL? = nil
    @State private var showShare: Bool = false

    var body: some View {
        Form {
            Section("导出选项") {
                StyledToggleRow(icon: "doc.text", color: .blue, title: "导出元数据", isOn: $store.settings.exportMetadata)
                StyledToggleRow(icon: "icloud.and.arrow.up", color: .teal, title: "智能云归档", isOn: $store.settings.smartCloudArchive)
                TextField("自定义导出名称模板", text: $store.settings.customExportNameTemplate)
                    .font(.system(size: 13.5))
                StyledActionRow(icon: "curlybraces", color: .indigo, title: "导出当前元数据 JSON") {
                    if let url = store.exportMetadataURL() {
                        shareMetaURL = url
                        showShare = true
                    }
                }
                StyledActionRow(icon: "tablecells", color: .green, title: "导出录音清单 CSV（Excel 可读）") {
                    if let url = store.exportCSVURL() {
                        shareMetaURL = url
                        showShare = true
                    }
                }
            }
            Section("局域网 WebDAV / 浏览器访问") {
                StyledToggleRow(icon: "network", color: .blue, title: "启用 WebDAV 服务器", isOn: $store.settings.enableWebDAVServer)
                StyledToggleRow(icon: "safari", color: .teal, title: "从浏览器访问", isOn: $store.settings.allowBrowserAccess)
                Stepper("服务端口：\(store.settings.webDAVPort)", value: $store.settings.webDAVPort, in: 1024...65535)
                StyledStatusRow(icon: "bolt.horizontal.circle", color: webdav.isRunning ? .green : .gray, title: "状态", value: webdav.statusText, valueColor: webdav.isRunning ? .green : .secondary)
                if !webdav.serverURL.isEmpty {
                    StyledStatusRow(icon: "link", color: .blue, title: "访问地址", value: webdav.serverURL)
                    StyledActionRow(icon: "doc.on.doc", color: .blue, title: "复制访问地址") {
                        UIPasteboard.general.string = webdav.serverURL
                        store.showToast("已复制：\(webdav.serverURL)")
                    }
                }
            }
        }
        .zyDetailForm(title: "内容共享", style: store.settings.backgroundStyle)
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
                StyledStatusRow(icon: "waveform.circle", color: .blue, title: "有效录音", value: "\(store.activeItems.count) 条", valueColor: .primary)
                StyledStatusRow(icon: "internaldrive", color: .indigo, title: "占用空间", value: store.totalStorageSizeFormatted(), valueColor: .primary)
                StyledStatusRow(icon: "trash", color: .orange, title: "回收站", value: "\(store.trashedItems.count) 条")
            }
            Section("存储策略") {
                StyledToggleRow(icon: "trash.circle", color: .orange, title: "使用回收站", isOn: $store.settings.useRecycleBin)
                StyledToggleRow(
                    icon: "icloud",
                    color: .blue,
                    title: "通过 iCloud 备份",
                    isOn: Binding(
                        get: { store.settings.iCloudBackup },
                        set: { newVal in
                            if newVal && FileManager.default.ubiquityIdentityToken == nil {
                                store.settings.iCloudBackup = false
                                store.showToast("当前设备未登录 iCloud 或未启用 iCloud Drive")
                            } else {
                                store.settings.iCloudBackup = newVal
                                store.showToast(newVal ? "已开启 iCloud 备份标记" : "已关闭 iCloud 备份")
                            }
                        }
                    )
                )
                StyledToggleRow(icon: "clock.badge.xmark", color: .red, title: "删除过期录音", isOn: $store.settings.deleteExpiredRecordings)
                if store.settings.deleteExpiredRecordings {
                    Stepper("保留天数：\(store.settings.expireDays) 天", value: $store.settings.expireDays, in: 1...365)
                }
            }
            Section("目录管理") {
                StyledActionRow(icon: "trash", color: .orange, title: "打开回收站（\(store.trashedItems.count) 条）") {
                    showRecycleBin = true
                }
                StyledActionRow(icon: "arrow.triangle.2.circlepath", color: .green, title: "重新扫描 TRApp 历史录音") {
                    DispatchQueue.global(qos: .utility).async {
                        store.scanExistingTRAppRecordings(silent: false)
                    }
                }
                StyledActionRow(icon: "sparkles", color: .blue, title: "立即清理过期录音") {
                    store.purgeExpiredIfNeeded()
                    store.showToast("清理完成")
                }
            }
            Section("共享路径") {
                StyledStatusRow(icon: "folder", color: .teal, title: "当前目录", value: RecordingStore.isUsingSharedTRAppPath() ? "DCIM/TrollRecorder" : "App Documents")
                Text(RecordingStore.recordingsDirectory().path)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
        .zyDetailForm(title: "本地存储", style: store.settings.backgroundStyle)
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
                StyledToggleRow(icon: "antenna.radiowaves.left.and.right", color: .orange, title: "使用蜂窝网络", isOn: $store.settings.useCellularNetwork)
            }
            Section("远端连接信息") {
                TextField("服务器地址 (https://...)", text: $store.settings.networkEndpoint)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .font(.system(size: 14))
                TextField("用户名", text: $store.settings.networkUsername)
                    .autocapitalization(.none)
                    .font(.system(size: 14))
                SecureField("密码 / 应用专用密码", text: $store.settings.networkPassword)
                    .font(.system(size: 14))
                StyledActionRow(icon: "network.badge.shield.half.filled", color: .blue, title: isTesting ? "正在测试..." : "测试 WebDAV 连通性") {
                    testRemoteWebDAV()
                }
                .disabled(isTesting || store.settings.networkEndpoint.trimmingCharacters(in: .whitespaces).isEmpty)
                if !testResult.isEmpty {
                    Text(testResult)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
        }
        .zyDetailForm(title: "网络存储", style: store.settings.backgroundStyle)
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
                StyledToggleRow(icon: "waveform.path", color: .purple, title: "保留所有通道", isOn: $store.settings.keepAllChannels)
                StyledToggleRow(icon: "speedometer", color: .teal, title: "实时编码", isOn: $store.settings.realtimeEncoding)
                let estKBPerMin: Double = {
                    switch store.settings.fileFormat {
                    case .m4a: return Double(store.settings.audioQuality.bitRate) * 60.0 / 8.0 / 1024.0
                    case .wav: return store.settings.audioQuality.sampleRate * 2.0 * 60.0 / 1024.0
                    case .caf: return store.settings.audioQuality.sampleRate * 1.3 * 60.0 / 1024.0
                    }
                }()
                StyledStatusRow(
                    icon: "chart.pie",
                    color: .blue,
                    title: "预估体积",
                    value: estKBPerMin >= 1024 ? String(format: "%.1f MB/分钟", estKBPerMin / 1024.0) : String(format: "%.0f KB/分钟", estKBPerMin),
                    valueColor: Color.zyPrimary
                )
            }
        }
        .zyDetailForm(title: "后处理与输出", style: store.settings.backgroundStyle)
    }
}

// 12. 自动化
struct AutomationSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    private let actions = ["无", "显示悬浮球", "生成波形预览", "自动开始录音", "开启实时字幕"]

    var body: some View {
        Form {
            Section("模式与按键") {
                StyledToggleRow(icon: "moon.zzz", color: .indigo, title: "静默模式", isOn: $store.settings.silentMode)
                TextField("物理按键组合", text: $store.settings.physicalButtonCombo)
                    .font(.system(size: 14))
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
                StyledActionRow(icon: "doc.on.doc", color: .green, title: "开始录音", subtitle: "zhiyaorecorder://start") {
                    UIPasteboard.general.string = "zhiyaorecorder://start"
                    store.showToast("已复制 URL Scheme")
                }
                StyledActionRow(icon: "doc.on.doc", color: .red, title: "停止录音", subtitle: "zhiyaorecorder://stop") {
                    UIPasteboard.general.string = "zhiyaorecorder://stop"
                    store.showToast("已复制 URL Scheme")
                }
                StyledActionRow(icon: "doc.on.doc", color: .blue, title: "切换录音", subtitle: "zhiyaorecorder://toggle") {
                    UIPasteboard.general.string = "zhiyaorecorder://toggle"
                    store.showToast("已复制 URL Scheme")
                }
                StyledActionRow(icon: "arrow.up.right.square", color: .orange, title: "打开系统「快捷指令」App") {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .zyDetailForm(title: "自动化", style: store.settings.backgroundStyle)
    }
}

// 13. 高级选项
struct AdvancedSettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @State private var showResetConfirm: Bool = false

    var body: some View {
        Form {
            Section("安全与守护") {
                StyledToggleRow(icon: "arrow.clockwise", color: .blue, title: "启动时检查更新", subtitle: "自动查询 GitHub 最新 Release", isOn: $store.settings.checkUpdatesOnLaunch)
                StyledActionRow(icon: "arrow.down.circle", color: .teal, title: "立即检查更新") {
                    store.checkForUpdates(silent: false)
                }
                StyledToggleRow(
                    icon: "faceid",
                    color: .green,
                    title: "启用面容 ID",
                    subtitle: "打开与切回前台时锁定应用",
                    isOn: Binding(
                        get: { store.settings.enableFaceID },
                        set: { newVal in
                            if newVal {
                                AuthService.shared.authenticate(reason: "验证身份以开启面容 ID 应用锁") { ok, err in
                                    if ok {
                                        store.settings.enableFaceID = true
                                        store.showToast("已启用 \(AuthService.shared.biometryDisplayName) 应用锁")
                                    } else {
                                        store.settings.enableFaceID = false
                                        store.showToast(err ?? "验证未通过，未开启")
                                    }
                                }
                            } else {
                                store.settings.enableFaceID = false
                                AuthService.shared.isLocked = false
                                store.showToast("已关闭面容 ID 应用锁")
                            }
                        }
                    )
                )
                StyledToggleRow(icon: "shield.lefthalf.filled", color: .orange, title: "启动守护", isOn: $store.settings.enableLaunchDaemon)
            }
            Section("排查与维护") {
                NavigationLink {
                    DiagnosticsView()
                } label: {
                    HStack(spacing: 10) {
                        MiniBadgeIcon(systemName: "ladybug", color: .indigo)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("真机诊断与日志")
                                .font(.system(size: 14.5, weight: .medium))
                            Text("查看目录、权限、事件与跨进程通知")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                StyledActionRow(icon: "arrow.counterclockwise", color: .red, title: "恢复全部默认设置", subtitle: "不会删除任何本地录音文件", destructive: true) {
                    showResetConfirm = true
                }
            }
            Section {
                Text("本应用专为 iOS 16+ / TrollStore 免签安装构建，使用 ldid 注入 entitlements，无需 Apple 开发者证书签名。")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
        }
        .zyDetailForm(title: "高级选项", style: store.settings.backgroundStyle)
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
