//
//  PrivacyShield.swift
//  CocoCashuApp
//

#if os(iOS)
import SwiftUI
import UIKit

/// Covers the whole screen whenever a scene stops being active, so the picture
/// iOS takes for the app switcher never shows a balance, a token QR code or a
/// seed phrase.
///
/// With the app lock turned on (`AppLock`), the same cover stays up after the
/// scene is active again, with an Unlock button, until the owner authenticates.
///
/// The cover is its own window above everything else. An overlay on the root
/// view (what the app had before) sits BELOW sheets, and the token, seed and
/// invoice screens are all sheets.
@MainActor
final class PrivacyShield {
    static let shared = PrivacyShield()

    private var windows: [ObjectIdentifier: UIWindow] = [:]
    private var observers: [NSObjectProtocol] = []

    /// Start watching scenes. Safe to call more than once.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyShield.shared.cover(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyShield.shared.sceneBecameActive(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppLock.shared.lockIfEnabled() }
        })
        observers.append(center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyShield.shared.uncover(scene) }
        })
    }

    private func cover(_ scene: UIWindowScene) {
        let key = ObjectIdentifier(scene)
        guard windows[key] == nil else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: PrivacyCover())
        // VoiceOver stays on the cover too, and does not read what is under it.
        host.view.accessibilityViewIsModal = true
        window.rootViewController = host
        window.isHidden = false   // shown without becoming the key window
        windows[key] = window
    }

    private func sceneBecameActive(_ scene: UIWindowScene) {
        guard AppLock.shared.isLocked else {
            uncover(scene)
            return
        }
        // Locked: the cover stays (at launch it is put up here), and shows
        // the system prompt once.
        cover(scene)
        AppLock.shared.promptIfDue()
    }

    /// The owner authenticated: take every cover down.
    func unlocked() {
        for window in windows.values { window.isHidden = true }
        windows.removeAll()
    }

    private func uncover(_ scene: UIWindowScene) {
        guard let window = windows.removeValue(forKey: ObjectIdentifier(scene)) else { return }
        window.isHidden = true
    }
}

private struct PrivacyCover: View {
    private var lock: AppLock { AppLock.shared }

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            LockedContent()
        }
        .ignoresSafeArea()
        .onChange(of: lock.isLocked) { _, locked in
            if !locked { PrivacyShield.shared.unlocked() }
        }
    }
}
#endif
