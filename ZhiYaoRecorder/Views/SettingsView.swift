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
                    VStack(spacing: 0) {
                        // 1. 通话录音
                        NavigationLink {
                            CallRecordingSettingsView()
                        } label: {
                            SettingRow(
                                icon: "phone",
                                title: "通话录音",
                                subtitle: "自动录音 / 接通时录音 / 快速录音 / 播放录音警告"
                            )
                        }
                        rowDivider

                        // 2. 通知与提醒
                        NavigationLink {
                            NotificationSettingsView()
                        } label: {
                            SettingRow(
                                icon: "bell",
                                title: "通知与提醒",
                                subtitle: "开始时提醒 / 结束时提醒 / 触感反馈 / 显示开始通知 / 显示结束通知 / 显示有声通知 / 显示通知角标 / 显示通知详情 / 结束时启动应用"
                            )
                        }
                        rowDivider

                        // 3. 悬浮球
                        NavigationLink {
                            FloatingBallSettingsView()
                        } label: {
                            SettingRow(
                                icon: "smallcircle.filled.circle",
                                title: "悬浮球",
                                subtitle: "始终显示 / 通话场景识别 / 长按动作 / 尺寸 / 闲置效果 / 声级计 / 在锁定屏幕显示 / 截屏时隐藏"
                            )
                        }
                        rowDivider

                        // 4. 实时字幕（免费开放）
                        NavigationLink {
                            LiveCaptionSettingsView()
                        } label: {
                            SettingRow(
                                icon: "captions.bubble",
                                title: "实时字幕",
                                badge: "免费",
                                badgeColor: .green,
                                subtitle: "字体尺寸 / 显示行数 / 停留时长 / 调节样式 / 截屏时隐藏"
                            )
                        }
                        rowDivider

                        // 5. 应用程序 [建议]
                        NavigationLink {
                            AppIntegrationSettingsView()
                        } label: {
                            SettingRow(
                                icon: "app.badge.checkmark",
                                title: "应用程序",
                                badge: "建议",
                                badgeColor: Color.zyPrimary,
                                subtitle: "允许自动录音 / 允许唤醒悬浮球 / 允许实时字幕 / 所有陌生号码录音 / 联系人例外 / 微信通话助理"
                            )
                        }
                        rowDivider

                        // 6. 显示与外观
                        NavigationLink {
                            AppearanceSettingsView()
                        } label: {
                            SettingRow(
                                icon: "paintpalette",
                                title: "显示与外观",
                                subtitle: "背景样式 / 界面样式 / 界面语言 / 显示联系人姓名 / 显示联系人头像 / 显示大图标 / 显示波形预览"
                            )
                        }
                        rowDivider

                        // 7. 位置服务
                        NavigationLink {
                            LocationSettingsView()
                        } label: {
                            SettingRow(
                                icon: "location",
                                title: "位置服务",
                                subtitle: "录音定位 / 处理位置变化 / 逆地理编码"
                            )
                        }
                        rowDivider

                        // 8. 内容共享
                        NavigationLink {
                            ContentSharingSettingsView()
                        } label: {
                            SettingRow(
                                icon: "person.wave.2",
                                title: "内容共享",
                                subtitle: "导出元数据 / 智能云归档 / 自定义导出名称 / 启用 WebDAV 服务器 / 从浏览器访问 / 导出到其他设备"
                            )
                        }
                        rowDivider

                        // 9. 本地存储
                        NavigationLink {
                            LocalStorageSettingsView(showRecycleBin: $showRecycleBin)
                        } label: {
                            SettingRow(
                                icon: "internaldrive",
                                title: "本地存储",
                                subtitle: "使用回收站 / 通过 iCloud 备份 / 删除过期录音"
                            )
                        }
                        rowDivider

                        // 10. 网络存储
                        NavigationLink {
                            NetworkStorageSettingsView()
                        } label: {
                            SettingRow(
                                icon: "externaldrive.connected.to.line.below",
                                title: "网络存储",
                                subtitle: "服务提供商 / 服务模式 / 使用蜂窝网络"
                            )
                        }
                        rowDivider

                        // 11. 后处理与输出
                        NavigationLink {
                            PostProcessingSettingsView()
                        } label: {
                            SettingRow(
                                icon: "slider.horizontal.3",
                                title: "后处理与输出",
                                subtitle: "保留所有通道 / 实时编码 / 组合模式 / 文件格式 / 音频格式 / 音频质量"
                            )
                        }
                        rowDivider

                        // 12. 自动化
                        NavigationLink {
                            AutomationSettingsView()
                        } label: {
                            SettingRow(
                                icon: "figure.walk.circle",
                                title: "自动化",
                                subtitle: "静默模式 / 物理按键组合 / 备份同步结束时 / 通话录音开始时 / 通话录音结束时 / 来电时 / 去电时"
                            )
                        }
                        rowDivider

                        // 13. 高级选项 [注意]
                        NavigationLink {
                            AdvancedSettingsView()
                        } label: {
                            SettingRow(
                                icon: "gearshape.2",
                                title: "高级选项",
                                badge: "注意",
                                badgeColor: .orange,
                                subtitle: "启动时检查更新 / 启用面容 ID / 启动守护"
                            )
                        }

                        // 页脚署名（知遥）
                        footerView
                            .padding(.top, 28)
                            .padding(.bottom, 36)
                    }
                    .padding(.top, 6)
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
                            .font(.system(size: 20))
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

    // 图5同款盾牌气泡菜单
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
                    VStack(alignment: .leading, spacing: 4) {
                        Text("妙手回春")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("重新启动 SpringBoard 和“启动守护”小组件。")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "arrow.clockwise.circle")
                        .font(.system(size: 20))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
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
                        .font(.system(size: 16, weight: .medium))
                    Spacer()
                    Image(systemName: "power")
                        .font(.system(size: 18))
                }
                .foregroundColor(store.settings.serviceEnabled ? .red : .green)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
        }
        .frame(width: 268)
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 18)
    }

    private var footerView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                Button("关于知遥录音") {
                    infoTitle = "关于知遥录音"
                    infoMessage = "面向 iOS 16+ / TrollStore 免签直装的开源免费录音机。\n全部功能无内购、无订阅限制、无联网收集。\n\n作者署名：知遥\nGitHub：linjianyi1998"
                    showInfoAlert = true
                }
                Button("使用说明与隐私") {
                    infoTitle = "隐私与本地说明"
                    infoMessage = "所有录音文件、字幕文本、元数据均保存在本机 Documents/ZhiYaoRecordings 目录，不会上传到任何第三方服务器。\n\n注意：非越狱环境系统限制普通 App 直接静默录制蜂窝电话下行音轨，可通过免提/外放、语音备忘或配合 TrollStore 系统能力使用。"
                    showInfoAlert = true
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(Color.zyPrimary)

            Text("免费开源 · 无广告无内购 · TrollStore 免签版")
                .font(.system(size: 12))
                .foregroundColor(.secondary)

            Text("「知遥」倾情献制\nGitHub: linjianyi1998\n版本 2.5.0 构建 2501")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 2)
        }
        .padding(.horizontal, 20)
    }
}

private struct SettingRow: View {
    let icon: String
    let title: String
    var badge: String? = nil
    var badgeColor: Color = .blue
    let subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 20, alignment: .center)

                    Text(title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if let badge = badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4).fill(badgeColor))
                    }
                }

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(1.5)
                    .minimumScaleFactor(0.88)
            }

            Spacer(minLength: 6)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10.5)
        .contentShape(Rectangle())
    }
}
