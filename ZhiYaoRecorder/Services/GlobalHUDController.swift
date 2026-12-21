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

    private let hudLevel: CGFloat = 1000000.0
    private var hudWindow: UIWindow?
    private var registeredContextID: UInt32 = 0
    private var hostController: NSObject?

    private init() {}

    /// 在前台预热并注册 contextID（平时隐藏），确保后台打 10086/微信/TG 时可瞬间显示悬浮球
    func prepareHiddenIfNeeded() {
        DispatchQueue.main.async {
            if self.hudWindow != nil { return }
            self.createAndRegisterWindow(initiallyHidden: true)
        }
    }

    func show() {
        DispatchQueue.main.async {
            if let w = self.hudWindow {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                w.alpha = 1.0
                w.isHidden = false
                w.layer.opacity = 1.0
                CATransaction.commit()
                CATransaction.flush()
                self.isShowing = true
                DiagnosticLog.shared.add("GlobalHUD: show() 已 flush (ctx:\(self.registeredContextID))")
                if self.registeredContextID == 0 {
                    self.registerIfNeeded(window: w)
                }
                return
            }
            self.createAndRegisterWindow(initiallyHidden: false)
        }
    }

    private func createAndRegisterWindow(initiallyHidden: Bool, attempt: Int = 1) {
        let allScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = allScenes.first(where: { $0.activationState == .foregroundActive }) ?? allScenes.first else {
            if attempt < 6 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.createAndRegisterWindow(initiallyHidden: initiallyHidden, attempt: attempt + 1)
                }
            } else {
                lastStatus = "等待前台 WindowScene"
                DiagnosticLog.shared.add("GlobalHUD: 未找到有效 UIWindowScene")
            }
            return
        }

        let screen = scene.screen.bounds
        let ballSize: CGFloat = CGFloat(max(44, min(78, RecordingStore.shared.settings.floatingBallSize)))
        let winFrame = CGRect(
            x: screen.width - ballSize - 10,
            y: screen.height * 0.65,
            width: ballSize,
            height: ballSize
        )

        let window = GlobalHUDPassthroughWindow(windowScene: scene)
        window.frame = winFrame
        window.windowLevel = UIWindow.Level(rawValue: hudLevel)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.alpha = initiallyHidden ? 0.0 : 1.0
        window.isHidden = false

        let rootVC = UIHostingController(rootView: GlobalHUDBallView(ballSize: ballSize))
        rootVC.view.backgroundColor = .clear
        rootVC.view.frame = CGRect(origin: .zero, size: winFrame.size)
        window.rootViewController = rootVC

        let pan = UIPanGestureRecognizer(target: self, action: #selector(self.handlePan(_:)))
        window.addGestureRecognizer(pan)

        window.makeKeyAndVisible()
        window.layoutIfNeeded()

        let sbsPath = "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices"
        _ = dlopen(sbsPath, RTLD_LAZY)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.registerIfNeeded(window: window, attempt: 1)
        }

        self.hudWindow = window
        self.isShowing = !initiallyHidden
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

    private func registerIfNeeded(window: UIWindow, attempt: Int = 1) {
        let ctxID = extractContextID(from: window)
        if ctxID != 0 {
            register(contextID: ctxID, level: hudLevel)
        } else if attempt < 4 {
            let delay = Double(attempt) * 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                self.registerIfNeeded(window: window, attempt: attempt + 1)
            }
        } else {
            lastStatus = "未获取到 CAContextID"
            DiagnosticLog.shared.add("GlobalHUD: 重试 \(attempt) 次均未获取到 contextId")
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
            // 保留已注册的全局 contextID，仅透明隐藏，下次通话零延迟瞬间弹出
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.hudWindow?.alpha = 0.0
            self.hudWindow?.layer.opacity = 0.0
            CATransaction.commit()
            CATransaction.flush()
            self.isShowing = false
            self.lastStatus = self.registeredContextID != 0 ? "已就绪隐藏 (ctx:\(self.registeredContextID))" : "已隐藏"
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
