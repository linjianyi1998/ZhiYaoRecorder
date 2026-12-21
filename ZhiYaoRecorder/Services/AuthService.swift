import Foundation
import LocalAuthentication

final class AuthService: ObservableObject {
    static let shared = AuthService()
    @Published var isLocked: Bool = false

    private init() {}

    func authenticate(reason: String = "解锁知遥录音以查看本地录音文件", completion: @escaping (Bool, String?) -> Void) {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, evalError in
                DispatchQueue.main.async {
                    if success {
                        self.isLocked = false
                        completion(true, nil)
                    } else {
                        completion(false, evalError?.localizedDescription)
                    }
                }
            }
        } else {
            DispatchQueue.main.async {
                self.isLocked = false
                completion(true, nil)
            }
        }
    }
}
