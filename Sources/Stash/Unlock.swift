import Foundation
import LocalAuthentication

/// Touch ID in front of private pins. Macs without Touch ID, or with the lid closed, ask for
/// the login password instead.
enum Unlock {
    /// Runs `action` on the main thread once the user is verified. Does nothing if they cancel.
    /// macOS shows `reason` as "Stash is trying to <reason>."
    static func run(reason: String, _ action: @escaping () -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            log.error("unlock: unavailable, code=\(error?.code ?? 0, privacy: .public)")
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, error in
            guard ok else {
                log.info("unlock: not verified, code=\((error as NSError?)?.code ?? 0, privacy: .public)")
                return
            }
            DispatchQueue.main.async(execute: action)
        }
    }
}
