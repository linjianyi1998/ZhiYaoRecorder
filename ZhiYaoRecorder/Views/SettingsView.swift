import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: RecordingStore
    @EnvironmentObject var webdav: WebDAVServer

    @State private var showShieldPopover: Bool = false
    @State private var showInfoAlert: Bool = false
    @State private var infoTitle: String = ""
    @State private var infoMessage: String = ""
    @State private var showRecycleBin: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackgroundView(style: store.settings.backgroundStyle)

                ScrollView {
                    VStack(spacing: 16) {
                        // 分组 1：核心录制
                        SettingSectionCard(header: "核心录制") {
                            NavigationLink { CallRecordingSettingsView() } label: {
                                SettingRow(icon: "phone.fill", iconBg: Color(red: 0.12, green: 0.68, blue: 0.42), title: "通话录音", subtitle: "自动录音 · 接通时录音 · AudioQueue 测试")
                            }
                            cardDivider
                            NavigationLink { NotificationSettingsView() } label: {
                                SettingRow(icon: "bell.fill", iconBg: Color(red: 0.94, green: 0.32, blue: 0.30), title: "通知与提醒", subtitle: "开始/结束提醒 · 触感反馈 · 角标")
                            }
                            cardDivider
                            NavigationLink { FloatingBallSettingsView() } label: {
                                SettingRow(icon: "smallcircle.filled.circle.fill", iconBg: Color(red: 0.12, green: 0.50, blue: 0.90), title: "悬浮球", subtitle: "尺寸 · 透明度 · 声级计 · 长按动作")
                            }
                            cardDivider
                            NavigationLink { LiveCaptionSettingsView() } label: {
                                SettingRow(icon: "captions.bubble.fill", iconBg: Color(red: 0.36, green: 0.42, blue: 0.88), title: "实时字幕", badge: "免费", badgeColor: .green, subtitle: "字体 · 行数 · 样式预览 · 转文字")
                            }
                        }

                        // 分组 2：规则与外观
                        SettingSectionCard(header: "规则与外观") {
                            NavigationLink { AppIntegrationSettingsView() } label: {
                                SettingRow(icon: "app.badge.checkmark.fill", iconBg: Color(red: 0.08, green: 0.58, blue: 0.82), title: "应用程序", badge: "建议", badgeColor: Color.zyPrimary, subtitle: "陌生号码 · 联系人例外 · 微信通话助理")
                            }
                            cardDivider
                            NavigationLink { AppearanceSettingsView() } label: {
                                SettingRow(icon: "paintpalette.fill", iconBg: Color(red: 0.92, green: 0.54, blue: 0.16), title: "显示与外观", subtitle: "背景样式 · 深浅模式 · 波形预览")
                            }
                            cardDivider
                            NavigationLink { LocationSettingsView() } label: {
                                SettingRow(icon: "location.fill", iconBg: Color(red: 0.16, green: 0.62, blue: 0.92), title: "位置服务", subtitle: "录音定位 · 逆地理编码 · 位置缓存")
                            }
                        }

                        // 分组 3：共享与存储
                        SettingSectionCard(header: "共享与存储") {
                            NavigationLink { ContentSharingSettingsView() } label: {
                                SettingRow(icon: "square.and.arrow.up.fill", iconBg: Color(red: 0.22, green: 0.46, blue: 0.86), title: "内容共享", subtitle: "JSON/CSV 导出 · 局域网 WebDAV")
                            }
                            cardDivider
                            NavigationLink { LocalStorageSettingsView(showRecycleBin: $showRecycleBin) } label: {
                                SettingRow(icon: "internaldrive.fill", iconBg: Color(red: 0.44, green: 0.48, blue: 0.55), title: "本地存储", subtitle: "容量统计 · 回收站 · TRApp 共享目录")
                            }
                            cardDivider
                            NavigationLink { NetworkStorageSettingsView() } label: {
                                SettingRow(icon: "cloud.fill", iconBg: Color(red: 0.18, green: 0.64, blue: 0.78), title: "网络存储", subtitle: "WebDAV 服务配置 · 连通性测试")
                            }
                            cardDivider
                            NavigationLink { PostProcessingSettingsView() } label: {
                                SettingRow(icon: "slider.horizontal.3", iconBg: Color(red: 0.56, green: 0.36, blue: 0.84), title: "后处理与输出", subtitle: "M4A/WAV/CAF · 音质 · 体积预估")
                            }
                        }

                        // 分组 4：自动化与系统
                        SettingSectionCard(header: "自动化与系统") {
                            NavigationLink { AutomationSettingsView() } label: {
                                SettingRow(icon: "bolt.fill", iconBg: Color(red: 0.94, green: 0.64, blue: 0.12), title: "自动化", subtitle: "快捷指令 · URL Scheme · 事件联动")
                            }
                            cardDivider
                            NavigationLink { AdvancedSettingsView() } label: {
                                SettingRow(icon: "gearshape.2.fill", iconBg: Color(red: 0.34, green: 0.38, blue: 0.46), title: "高级选项", badge: "注意", badgeColor: .orange, subtitle: "面容 ID · 启动守护 · 真机诊断日志")
                            }
                        }

                        footerView
                            .padding(.top, 8)
                            .padding(.bottom, 28)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showShieldPopover = true
                    } label: {
                        Image(systemName: store.settings.serviceEnabled ? "checkmark.shield.fill" : "shield.slash.fill")
                            .font(.system(size: 19))
                            .foregroundColor(store.settings.serviceEnabled ? Color.zyPrimary : .gray)
                    }
                    .popover(isPresented: $showShieldPopover, arrowEdge: .top) {
                        if #available(iOS 16.4, *) {
                            shieldMenuContent
                                .presentationCompactAdaptation(.popover)
                        } else {
                            shieldMenuContent
                        }
                    }
                }
            }
            .alert(infoTitle, isPresented: $showInfoAlert) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(infoMessage)
            }
            .sheet(isPresented: $showRecycleBin) {
                RecycleBinView()
            }
        }
    }

    private var shieldMenuContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showShieldPopover = false
                let res = SystemControlService.respring()
                if !res.ok {
                    infoTitle = "妙手回春"
                    infoMessage = res.message
                    showInfoAlert = true
                }
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("妙手回春")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("重新启动 SpringBoard 和“启动守护”小组件。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: 19))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
            }

            Divider()

            Button {
                showShieldPopover = false
                store.settings.serviceEnabled.toggle()
                if !store.settings.serviceEnabled {
                    if AudioService.shared.isRecording {
                        store.stopCurrentRecording()
                    }
                    WebDAVServer.shared.stop()
                    store.showToast("已停止录音服务")
                } else {
                    store.syncServices()
                    store.showToast("已恢复录音服务")
                }
            } label: {
                HStack {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                    Text(store.settings.serviceEnabled ? "停止服务" : "启动服务")
                        .font(.system(size: 15, weight: .medium))
                    Spacer()
                    Image(systemName: "power")
                        .font(.system(size: 17))
                }
                .foregroundColor(store.settings.serviceEnabled ? .red : .green)
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
            }
        }
        .frame(width: 260)
    }

    private var cardDivider: some View {
        Divider()
            .padding(.leading, 54)
    }

    private var footerView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                Button("关于知遥录音") {
                    infoTitle = "关于知遥录音"
                    infoMessage = "面向 iOS 16+ / TrollStore 免签直装的开源免费录音机。\n全部功能无内购、无订阅限制、无联网收集。\n\n作者署名：知遥\nGitHub：linjianyi1998"
                    showInfoAlert = true
                }
                Text("·").foregroundColor(.secondary.opacity(0.5))
                Button("隐私与使用说明") {
                    infoTitle = "隐私与本地说明"
                    infoMessage = "所有录音文件、字幕文本、元数据均保存在本机 /var/mobile/Media/DCIM/TrollRecorder（或沙盒 Documents/ZhiYaoRecordings），不会上传到任何第三方服务器。"
                    showInfoAlert = true
                }
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(Color.zyPrimary)

            Text("「知遥」倾情献制 · GitHub: linjianyi1998 · v3.1.1 (3102)")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
    }
}

private struct SettingSectionCard<Content: View>: View {
    let header: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(header)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.leading, 12)

            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 2)
            )
        }
    }
}

private struct SettingRow: View {
    let icon: String
    let iconBg: Color
    let title: String
    var badge: String? = nil
    var badgeColor: Color = .blue
    let subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconBg)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    if let badge = badge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4).fill(badgeColor))
                    }
                }

                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.5))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
