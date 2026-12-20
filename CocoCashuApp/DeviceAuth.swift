import Foundation
import LocalAuthentication

/// Asks for the device owner (Face ID or Touch ID, with the passcode or the Mac
/// password as fallback) before something only the owner should do: showing the
/// recovery phrase, or deleting or replacing the wallet.
enum DeviceAuth {
    /// True when the owner authenticated. Also true when the device has no
    /// passcode at all: there is nothing to check against, and the device is
    /// unprotected by the user's own choice. Any other reason authentication
    /// cannot run counts as a refusal.
    static func confirm(reason: String) async -> Bool {
        // The UI tests run on a wallet of play money and cannot answer a
        // system prompt.
        if CashuBootstrap.isUITest { return true }
        let context = LAContext()
        var unavailable: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &unavailable) else {
            return (unavailable as? LAError)?.code == .passcodeNotSet
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
