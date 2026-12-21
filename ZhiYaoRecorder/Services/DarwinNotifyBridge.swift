import Foundation
import Darwin

/// 轻量级 Darwin Notification 跨进程控制与状态总线（CFNotificationCenterGetDarwinNotifyCenter）
/// 1. 响应自身命令：com.zhiyao.recorder.command.recording.{start,stop,toggle,discard}
/// 2. 兼容监听 TRWeChatBridgeClient 通话更新通知，便于在存在桥接环境时自动联动
final class DarwinNotifyBridge {
    static let shared = DarwinNotifyBridge()

    static let cmdStart = "com.zhiyao.recorder.command.recording.start"
    static let cmdStop = "com.zhiyao.recorder.command.recording.stop"
    static let cmdToggle = "com.zhiyao.recorder.command.recording.toggle"
    static let cmdDiscard = "com.zhiyao.recorder.command.recording.discard"

    static let notifyDidStart = "com.zhiyao.recorder.notify.recording-did-start"
    static let notifyDidStop = "com.zhiyao.recorder.notify.recording-did-stop"

    /// 兼容监听参考样本微信桥接状态通知名
    static let trWeChatUpdate = "wiki.qaq.trapp.notify.TRWeChatBridgeClientDidUpdateNotification"

    var onCommand: ((String) -> Void)?
    private var registered = false

    private init() {}

    func startObserving() {
        guard !registered else { return }
        registered = true
        let names = [Self.cmdStart, Self.cmdStop, Self.cmdToggle, Self.cmdDiscard, Self.trWeChatUpdate]
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()

        for name in names {
            CFNotificationCenterAddObserver(
                center,
                observer,
                darwinCallback,
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        DiagnosticLog.shared.add("DarwinNotifyBridge 已注册 \(names.count) 个跨进程通知")
    }

    func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }

    fileprivate func handle(name: String) {
        DispatchQueue.main.async {
            DiagnosticLog.shared.add("收到 Darwin 通知: \(name)")
            self.onCommand?(name)
        }
    }
}

private func darwinCallback(
    center: CFNotificationCenter?,
    observer: UnsafeMutableRawPointer?,
    name: CFNotificationName?,
    object: UnsafeRawPointer?,
    userInfo: CFDictionary?
) {
    guard let observer = observer, let name = name else { return }
    let bridge = Unmanaged<DarwinNotifyBridge>.fromOpaque(observer).takeUnretainedValue()
    bridge.handle(name: name.rawValue as String)
}
