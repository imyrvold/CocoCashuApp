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
            MainActor.assumeIsolated { PrivacyShield.shared.uncover(scene) }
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
        window.rootViewController = UIHostingController(rootView: PrivacyCover())
        window.isHidden = false   // shown without becoming the key window
        windows[key] = window
    }

    private func uncover(_ scene: UIWindowScene) {
        guard let window = windows.removeValue(forKey: ObjectIdentifier(scene)) else { return }
        window.isHidden = true
    }
}

private struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            Image(systemName: "bitcoinsign.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
        }
        .ignoresSafeArea()
    }
}
#endif
