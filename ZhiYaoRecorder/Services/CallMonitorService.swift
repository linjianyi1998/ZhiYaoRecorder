import Foundation
import CallKit
import Darwin

/// 来去电状态监听服务：
/// 结合公开 CallKit (CXCallObserver) 与运行时动态加载 TelephonyUtilities (TUCallCenter)
/// 无需私有 SDK 头文件即可编译，在 TrollStore 权限下可获取通话方向与号码。
final class CallMonitorService: NSObject, ObservableObject {
    static let shared = CallMonitorService()

    @Published var isInCall: Bool = false
    @Published var currentNumber: String = ""
    @Published var currentDirection: RecordingSource = .incoming
    @Published var statusDescription: String = "监听待命中"

    var onCallDialing: ((RecordingSource, String) -> Void)?
    var onCallConnected: ((RecordingSource, String) -> Void)?
    var onCallEnded: ((RecordingSource, String) -> Void)?

    private let callObserver = CXCallObserver()
    private var tuCallCenterObj: AnyObject?
    private var tuObserverToken: NSObjectProtocol?
    private var activeCallUUIDs: Set<UUID> = []

    private override init() {
        super.init()
    }

    func startMonitoring() {
        callObserver.setDelegate(self, queue: DispatchQueue.main)
        setupTelephonyUtilitiesObserver()
        statusDescription = "通话监听已开启"
    }

    func stopMonitoring() {
        if let token = tuObserverToken {
            NotificationCenter.default.removeObserver(token)
            tuObserverToken = nil
        }
        statusDescription = "通话监听已停止"
    }

    private func setupTelephonyUtilitiesObserver() {
        let path = "/System/Library/PrivateFrameworks/TelephonyUtilities.framework/TelephonyUtilities"
        guard dlopen(path, RTLD_LAZY) != nil,
              let cls = NSClassFromString("TUCallCenter") as? NSObject.Type else {
            return
        }
        let sharedSel = NSSelectorFromString("sharedInstance")
        guard cls.responds(to: sharedSel),
              let unmanaged = cls.perform(sharedSel) else {
            return
        }
        tuCallCenterObj = unmanaged.takeUnretainedValue() as AnyObject

        let notifName = Notification.Name("TUCallCenterCallStatusChangedNotification")
        tuObserverToken = NotificationCenter.default.addObserver(forName: notifName, object: nil, queue: .main) { [weak self] note in
            guard let self = self, let callObj = note.object as AnyObject? else { return }
            self.handleTUCallObject(callObj)
        }
    }

    private func handleTUCallObject(_ call: AnyObject) {
        // 尝试读取对方号码 / 显示名
        if let handle = safePerformString(call, selectorName: "displayName"), !handle.isEmpty {
            currentNumber = handle
        } else if let dest = safePerformString(call, selectorName: "destinationID"), !dest.isEmpty {
            currentNumber = dest
        } else if let caller = safePerformString(call, selectorName: "callerNameFromNetwork"), !caller.isEmpty {
            currentNumber = caller
        }

        // 判断方向
        let outgoingSel = NSSelectorFromString("isOutgoing")
        if call.responds(to: outgoingSel) {
            let isOut = safePerformBool(call, selectorName: "isOutgoing")
            currentDirection = isOut ? .outgoing : .incoming
        }
    }

    private func safePerformString(_ obj: AnyObject, selectorName: String) -> String? {
        let sel = NSSelectorFromString(selectorName)
        guard obj.responds(to: sel),
              let res = obj.perform(sel)?.takeUnretainedValue() else {
            return nil
        }
        return res as? String
    }

    private func safePerformBool(_ obj: AnyObject, selectorName: String) -> Bool {
        let sel = NSSelectorFromString(selectorName)
        guard let method = class_getInstanceMethod(type(of: obj), sel) else {
            return false
        }
        typealias BoolGetter = @convention(c) (AnyObject, Selector) -> Bool
        let impl = unsafeBitCast(method_getImplementation(method), to: BoolGetter.self)
        return impl(obj, sel)
    }
}

extension CallMonitorService: CXCallObserverDelegate {
    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        let dir: RecordingSource = call.isOutgoing ? .outgoing : .incoming
        currentDirection = dir
        let label = currentNumber.isEmpty ? dir.displayName : currentNumber
        DiagnosticLog.shared.add("CallKit 状态: out=\(call.isOutgoing) conn=\(call.hasConnected) end=\(call.hasEnded) num=\(label)")

        if call.hasConnected && !call.hasEnded {
            if !activeCallUUIDs.contains(call.uuid) {
                activeCallUUIDs.insert(call.uuid)
                isInCall = true
                statusDescription = "通话已接通"
                onCallConnected?(dir, label)
            }
        } else if call.hasEnded {
            if activeCallUUIDs.remove(call.uuid) != nil {
                isInCall = !activeCallUUIDs.isEmpty
                statusDescription = isInCall ? "通话进行中" : "监听待命中"
                onCallEnded?(dir, label)
                if !isInCall {
                    currentNumber = ""
                }
            } else {
                // 即使未接通就挂断，也通知收起悬浮球
                onCallEnded?(dir, label)
            }
        } else if !call.hasConnected && !call.hasEnded {
            statusDescription = call.isOutgoing ? "正在拨出..." : "来电响铃中..."
            onCallDialing?(dir, label)
        }
    }
}
