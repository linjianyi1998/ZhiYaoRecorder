import UIKit
import SwiftUI
import Darwin

/// 跨 App 全局系统悬浮球控制器（基于开源 TrollSpeed 方案：SBSAccessibilityWindowHostingController）
/// 依赖 TrollStore entitlements：
///   - com.apple.springboard.accessibility-window-hosting
///   - com.apple.QuartzCore.displayable-context
/// 在电话 / 微信 / Telegram / 桌面最顶层显示录音悬浮按钮与实时计时。
final class GlobalHUDController: ObservableObject {
    static let shared = GlobalHUDController()

    @Published var isShowing: Bool = false
    @Published var lastStatus: String = "未启动"

    private var hudWindow: UIWindow?
    private var registeredContextID: UInt32 = 0
    private var hostController: NSObject?

    private init() {}

    func show() {
        DispatchQueue.main.async {
            if self.hudWindow != nil {
                self.hudWindow?.isHidden = false
                self.isShowing = true
                return
            }

            let screen = UIScreen.main.bounds
            let ballSize: CGFloat = CGFloat(max(44, min(78, RecordingStore.shared.settings.floatingBallSize)))
            let winFrame = CGRect(
                x: screen.width - ballSize - 14,
                y: screen.height * 0.42,
                width: ballSize,
                height: ballSize
            )

            let window: UIWindow
            if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
                window = GlobalHUDPassthroughWindow(windowScene: scene)
            } else {
                window = GlobalHUDPassthroughWindow(frame: winFrame)
            }
            window.frame = winFrame
            window.windowLevel = UIWindow.Level(rawValue: 10000.0)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.isHidden = false

            let rootVC = UIHostingController(rootView: GlobalHUDBallView(ballSize: ballSize))
            rootVC.view.backgroundColor = .clear
            rootVC.view.frame = CGRect(origin: .zero, size: winFrame.size)
            window.rootViewController = rootVC

            // 允许拖拽整个悬浮球窗口
            let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
            window.addGestureRecognizer(pan)

            window.isHidden = false
            window.makeKeyAndVisible()
            window.layoutIfNeeded()

            // 加载 SpringBoardServices 并注册跨 App 全局窗口 contextID
            let sbsPath = "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices"
            _ = dlopen(sbsPath, RTLD_LAZY)

            // 延迟一帧等待 CoreAnimation commit 生成 CAContext
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.registerIfNeeded(window: window)
            }

            self.hudWindow = window
            self.isShowing = true
        }
    }

    private func extractContextID(from window: UIWindow) -> UInt32 {
        // 第 1 路：UIWindow._contextId（TrollSpeed iOS 16 标准写法）
        let winCtxSel = NSSelectorFromString("_contextId")
        if window.responds(to: winCtxSel), let m = class_getInstanceMethod(type(of: window), winCtxSel) {
            typealias CtxFn = @convention(c) (AnyObject, Selector) -> UInt32
            let cid = unsafeBitCast(method_getImplementation(m), to: CtxFn.self)(window, winCtxSel)
            DiagnosticLog.shared.add("GlobalHUD: UIWindow._contextId = \(cid)")
            if cid != 0 { return cid }
        }

        // 第 2 路：UIWindow._contextBinder 或 _layer.contextId
        if let ctxObj = window.layer.value(forKey: "context") as? NSObject,
           let cid = ctxObj.value(forKey: "contextId") as? UInt32, cid != 0 {
            DiagnosticLog.shared.add("GlobalHUD: layer.context.contextId = \(cid)")
            return cid
        }

        // 第 3 路：CALayer._contextId / contextId
        let ctxSel = NSSelectorFromString("_contextId")
        let altCtxSel = NSSelectorFromString("contextId")
        if window.layer.responds(to: altCtxSel), let m = class_getInstanceMethod(type(of: window.layer), altCtxSel) {
            typealias CtxFn = @convention(c) (AnyObject, Selector) -> UInt32
            let cid = unsafeBitCast(method_getImplementation(m), to: CtxFn.self)(window.layer, altCtxSel)
            if cid != 0 { return cid }
        }
        if window.layer.responds(to: ctxSel), let m = class_getInstanceMethod(type(of: window.layer), ctxSel) {
            typealias CtxFn = @convention(c) (AnyObject, Selector) -> UInt32
            let cid = unsafeBitCast(method_getImplementation(m), to: CtxFn.self)(window.layer, ctxSel)
            if cid != 0 { return cid }
        }

        // 第 4 路：KVC _contextId
        if let cid = (window.value(forKey: "_contextId") as? NSNumber)?.uint32Value, cid != 0 {
            DiagnosticLog.shared.add("GlobalHUD: KVC _contextId = \(cid)")
            return cid
        }

        return 0
    }

    private func registerIfNeeded(window: UIWindow) {
        let ctxID = extractContextID(from: window)
        if ctxID != 0 {
            register(contextID: ctxID, level: 10000.0)
        } else {
            lastStatus = "未获取到 CAContextID"
            DiagnosticLog.shared.add("GlobalHUD: 四路均未获取到 contextId")
        }
    }

    private func register(contextID: UInt32, level: CGFloat) {
        guard contextID != 0 else { return }
        if registeredContextID == contextID { return }

        guard let cls = NSClassFromString("SBSAccessibilityWindowHostingController") as? NSObject.Type else {
            lastStatus = "未找到宿主类"
            DiagnosticLog.shared.add("GlobalHUD: 未找到 SBSAccessibilityWindowHostingController")
            return
        }

        let obj: NSObject
        let sharedSel = NSSelectorFromString("sharedInstance")
        if cls.responds(to: sharedSel), let inst = cls.perform(sharedSel)?.takeUnretainedValue() as? NSObject {
            obj = inst
        } else {
            obj = cls.init()
        }

        let regSel = NSSelectorFromString("registerWindowWithContextID:atLevel:")
        guard obj.responds(to: regSel), let method = class_getInstanceMethod(type(of: obj), regSel) else {
            lastStatus = "宿主不支持注册方法"
            DiagnosticLog.shared.add("GlobalHUD: 不支持 registerWindowWithContextID:atLevel:")
            return
        }

        typealias RegFn = @convention(c) (AnyObject, Selector, UInt32, Double) -> Void
        let impl = unsafeBitCast(method_getImplementation(method), to: RegFn.self)
        impl(obj, regSel, contextID, Double(level))

        self.hostController = obj
        self.registeredContextID = contextID
        self.lastStatus = "已全局托管 (ctx:\(contextID))"
        DiagnosticLog.shared.add("GlobalHUD: 全局悬浮窗已注册 contextID=\(contextID), level=\(Int(level))")
    }

    func hide() {
        DispatchQueue.main.async {
            if let obj = self.hostController, self.registeredContextID != 0 {
                let unregSel = NSSelectorFromString("unregisterWindowWithContextID:")
                if obj.responds(to: unregSel), let method = class_getInstanceMethod(type(of: obj), unregSel) {
                    typealias UnregFn = @convention(c) (AnyObject, Selector, UInt32) -> Void
                    unsafeBitCast(method_getImplementation(method), to: UnregFn.self)(obj, unregSel, self.registeredContextID)
                }
            }
            self.registeredContextID = 0
            self.hudWindow?.isHidden = true
            self.hudWindow?.rootViewController = nil
            self.hudWindow = nil
            self.isShowing = false
            self.lastStatus = "已隐藏"
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let window = hudWindow else { return }
        let translation = gesture.translation(in: nil)
        let screen = UIScreen.main.bounds
        let half = window.frame.width / 2
        let newX = max(half + 6, min(screen.width - half - 6, window.center.x + translation.x))
        let newY = max(56, min(screen.height - 64, window.center.y + translation.y))
        window.center = CGPoint(x: newX, y: newY)
        gesture.setTranslation(.zero, in: nil)
    }
}

private final class GlobalHUDPassthroughWindow: UIWindow {
    override var canBecomeKey: Bool { false }
}

private struct GlobalHUDBallView: View {
    let ballSize: CGFloat
    @ObservedObject var store = RecordingStore.shared
    @ObservedObject var audio = AudioService.shared

    var body: some View {
        ZStack {
            Circle()
                .fill(audio.isRecording ? Color.red.opacity(0.92) : Color.zyPrimary.opacity(0.90))
                .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 3)

            if store.settings.floatingBallShowLevelMeter && audio.isRecording {
                Circle()
                    .stroke(Color.white.opacity(0.55), lineWidth: 2)
                    .scaleEffect(0.85 + CGFloat(audio.currentLevel) * 0.22)
                    .animation(.easeOut(duration: 0.08), value: audio.currentLevel)
            }

            VStack(spacing: 1) {
                Image(systemName: audio.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: ballSize * 0.34, weight: .bold))
                    .foregroundColor(.white)
                if audio.isRecording {
                    Text(shortClock(audio.currentRecordDuration))
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
            }
        }
        .frame(width: ballSize, height: ballSize)
        .contentShape(Circle())
        .onTapGesture {
            if store.settings.hapticFeedback {
                NotificationHapticsService.shared.impact(.medium)
            }
            if audio.isRecording {
                store.stopCurrentRecording()
                if !store.settings.floatingBallAlwaysShow {
                    GlobalHUDController.shared.hide()
                }
            } else {
                store.startNewRecording(source: .memo)
            }
        }
    }

    private func shortClock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
