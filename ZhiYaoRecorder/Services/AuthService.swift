import Foundation
import LocalAuthentication

final class AuthService: ObservableObject {
    static let shared = AuthService()
    @Published var isLocked: Bool = false
    private var isAuthenticating: Bool = false

    private init() {}

    var biometryDisplayName: String {
        let ctx = LAContext()
        var err: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        switch ctx.biometryType {
        case .faceID: return "面容 ID"
        case .touchID: return "触控 ID"
        default: return "设备密码"
        }
    }

    func authenticate(reason: String = "解锁知遥录音以查看本地录音文件", completion: @escaping (Bool, String?) -> Void) {
        guard !isAuthenticating else { return }
        let context = LAContext()
        context.localizedCancelTitle = "取消"
        var error: NSError?
        // 优先使用 Face ID / Touch ID，失败时可回退设备密码
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            isAuthenticating = true
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, evalError in
                DispatchQueue.main.async {
                    self?.isAuthenticating = false
                    if success {
                        self?.isLocked = false
                        completion(true, nil)
                    } else {
                        completion(false, evalError?.localizedDescription)
                    }
                }
            }
        } else {
            DispatchQueue.main.async {
                self.isLocked = false
                completion(false, error?.localizedDescription ?? "当前设备未启用面容 ID 或密码")
            }
        }
    }
}
