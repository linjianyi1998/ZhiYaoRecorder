import Foundation
import Darwin

enum SystemControlService {
    /// TrollStore 环境下安全尝试重启 SpringBoard（妙手回春）
    static func respring() -> (ok: Bool, message: String) {
        let candidates = [
            "/usr/bin/killall",
            "/var/jb/usr/bin/killall",
            "/bin/killall"
        ]
        guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return (false, "未找到 killall 二进制，请确认通过 TrollStore 安装或直接从多任务上滑重启。")
        }

        var pid: pid_t = 0
        let args: [String] = [bin, "-9", "SpringBoard"]
        var cArgs = args.map { strdup($0) }
        cArgs.append(nil)
        defer {
            for ptr in cArgs {
                if let ptr = ptr { free(ptr) }
            }
        }

        let status = posix_spawn(&pid, bin, nil, nil, &cArgs, nil)
        if status == 0 {
            return (true, "已发送 SpringBoard 重启指令。")
        } else {
            return (false, "发送失败（错误码 \(status)），当前权限可能受限。")
        }
    }
}
