import Foundation
import Darwin

enum SystemControlService {
    /// 无越狱 TrollStore 环境下重启 SpringBoard（妙手回春）
    /// 优先使用 FrontBoardServices + SpringBoardServices 的 SBSRelaunchAction 原生私有 API，
    /// 无需依赖外部 /usr/bin/killall 二进制。
    static func respring() -> (ok: Bool, message: String) {
        // 方案 1：尝试 sbreload / killall（兼容越狱机）
        let candidates = [
            "/var/jb/usr/bin/sbreload",
            "/usr/bin/sbreload",
            "/var/jb/usr/bin/killall",
            "/usr/bin/killall"
        ]
        if let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            var pid: pid_t = 0
            let isKillall = bin.hasSuffix("killall")
            let args: [String] = isKillall ? [bin, "-9", "SpringBoard"] : [bin]
            var cArgs = args.map { strdup($0) }
            cArgs.append(nil)
            defer { for ptr in cArgs { if let ptr = ptr { free(ptr) } } }
            if posix_spawn(&pid, bin, nil, nil, &cArgs, nil) == 0 {
                return (true, "已通过 \(bin) 发送重启指令。")
            }
        }

        // 方案 2：纯 TrollStore 原生私有 API（FBSSystemService + SBSRelaunchAction）
        let fbsPath = "/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices"
        let sbsPath = "/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices"
        _ = dlopen(fbsPath, RTLD_LAZY)
        _ = dlopen(sbsPath, RTLD_LAZY)

        if let actionCls = NSClassFromString("SBSRelaunchAction") as? NSObject.Type,
           let sysCls = NSClassFromString("FBSSystemService") as? NSObject.Type {
            let sharedSel = NSSelectorFromString("sharedService")
            let initSel = NSSelectorFromString("actionWithReason:options:targetURL:")
            let sendSel = NSSelectorFromString("sendActions:withResult:")

            if sysCls.responds(to: sharedSel),
               actionCls.responds(to: initSel),
               let sysObj = sysCls.perform(sharedSel)?.takeUnretainedValue() as? NSObject {
                // options: 4 = SBSRelaunchActionOptionsRestartRenderServer
                typealias InitFn = @convention(c) (AnyClass, Selector, NSString, UInt, NSURL?) -> Unmanaged<NSObject>?
                if let m = class_getClassMethod(actionCls, initSel) {
                    let impl = unsafeBitCast(method_getImplementation(m), to: InitFn.self)
                    if let action = impl(actionCls, initSel, "respring", 4, nil)?.takeRetainedValue(),
                       sysObj.responds(to: sendSel) {
                        let actions = NSSet(object: action)
                        typealias SendFn = @convention(c) (AnyObject, Selector, NSSet, AnyObject?) -> Void
                        if let sm = class_getInstanceMethod(type(of: sysObj), sendSel) {
                            let sendImpl = unsafeBitCast(method_getImplementation(sm), to: SendFn.self)
                            sendImpl(sysObj, sendSel, actions, nil)
                            return (true, "已通过 SBSRelaunchAction 触发 SpringBoard 重启。")
                        }
                    }
                }
            }
        }

        return (false, "当前环境未允许触发 SpringBoard 重启，可尝试在 TrollStore 内执行 Rebuild Icon Cache 或上滑重启。")
    }
}
