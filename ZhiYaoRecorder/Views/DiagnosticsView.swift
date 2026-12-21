import SwiftUI

struct DiagnosticsView: View {
    @EnvironmentObject var store: RecordingStore
    @StateObject private var log = DiagnosticLog.shared
    @StateObject private var callMonitor = CallMonitorService.shared

    var body: some View {
        List {
            Section("目录与权限体检") {
                let fm = FileManager.default
                LabeledContent("主保存目录", value: RecordingStore.isUsingSharedTRAppPath() ? "DCIM/TrollRecorder" : "App Documents")
                LabeledContent("DCIM/TrollRecorder 可写", value: fm.isWritableFile(atPath: RecordingStore.trPrimaryDir.path) ? "是" : "否")
                LabeledContent("Media/TrollRecorder 可读", value: fm.isReadableFile(atPath: RecordingStore.trLegacyDir.path) ? "是" : "否")
                LabeledContent("通话监听状态", value: callMonitor.statusDescription)
                Button("立即扫描 TRApp 历史录音") {
                    log.add("开始后台扫描 TRApp 目录...")
                    DispatchQueue.global(qos: .utility).async {
                        store.scanExistingTRAppRecordings(silent: false)
                    }
                }
                Button("发送测试 Darwin 开始命令") {
                    DarwinNotifyBridge.shared.post(DarwinNotifyBridge.notifyDidStart)
                    log.add("已广播 notifyDidStart")
                    store.showToast("已发送测试跨进程通知")
                }
                Button("复制全部诊断日志") {
                    UIPasteboard.general.string = log.environmentSnapshot()
                    store.showToast("诊断日志已复制")
                }
            }

            Section("实时事件日志 (\(log.entries.count))") {
                if log.entries.isEmpty {
                    Text("暂无日志")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(log.entries.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackgroundView(style: store.settings.backgroundStyle))
        .navigationTitle("诊断与日志")
        .navigationBarTitleDisplayMode(.inline)
    }
}
