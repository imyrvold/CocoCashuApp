import Foundation
import Observation

/// Optional lock on the whole app: when turned on in settings, the wallet is
/// covered until the device owner authenticates, at launch and each time the
/// app comes back from the background.
///
/// Off by default. A phone already has a lock screen, and the things that can
/// lose money for good (showing the recovery phrase, resetting, importing) ask
/// for authentication either way.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    private static let key = "requireAuthenticationToOpen"

    /// Whether the lock is turned on. Changed only through `setEnabled`.
    private(set) var isEnabled: Bool
    /// True while the wallet must stay covered.
    private(set) var isLocked: Bool
    private(set) var isAuthenticating = false
    /// The system prompt is shown once by itself each time the app locks;
    /// after a cancelled prompt the user asks for it with the Unlock button.
    private var promptIsDue: Bool

    private init() {
        let enabled = !CashuBootstrap.isUITest && UserDefaults.standard.bool(forKey: Self.key)
        isEnabled = enabled
        isLocked = enabled
        promptIsDue = enabled
    }

    /// Turn the lock on or off. Either way the owner authenticates first, so
    /// nobody else holding the unlocked phone can switch it, and it cannot be
    /// turned on where authentication does not work. Returns the new setting.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard enabled != isEnabled else { return isEnabled }
        let reason = enabled ? "Authenticate to turn on the app lock" : "Authenticate to turn off the app lock"
        guard await DeviceAuth.confirm(reason: reason) else { return isEnabled }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.key)
        return isEnabled
    }

    /// The app went to the background: lock again.
    func lockIfEnabled() {
        guard isEnabled, !isLocked else { return }
        isLocked = true
        promptIsDue = true
    }

    /// The app is on screen: show the system prompt if one is due.
    func promptIfDue() {
        guard isLocked, promptIsDue else { return }
        promptIsDue = false
        Task { await unlock() }
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        let passed = await DeviceAuth.confirm(reason: "Unlock your wallet")
        isAuthenticating = false
        if passed { isLocked = false }
    }
}
