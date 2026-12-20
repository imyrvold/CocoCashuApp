//
//  CocoCashuAppApp.swift
//  CocoCashuApp
//
//  Created by Ivan C Myrvold on 18/10/2025.
//

import SwiftUI
import CocoCashuUI

@main
struct CocoCashuAppApp: App {
    // One session for every window: a second window (iPad, Mac) shows the same
    // wallet, and a reset or import replaces it in all of them.
    @State private var session = WalletSession.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if os(iOS)
        // Covers sheets too, which the overlay below cannot (see PrivacyShield).
        PrivacyShield.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let wallet = session.wallet {
                    // A new wallet gets new screens: nothing typed or shown
                    // for the old one carries over.
                    WalletView(wallet: wallet)
                        .id(ObjectIdentifier(wallet))
                } else if let error = session.error {
                    WalletLoadErrorView(error: error, retry: { Task { await session.open() } })
                } else {
                    ProgressView(session.status)
                }
            }
            .task {
                // `.task` runs once per window, so this asks for the shared
                // wallet rather than building one: a second window (iPad) must
                // not create a second wallet over the same files.
                await session.open()
            }
            .alert(session.notice?.title ?? "",
                   isPresented: Binding(get: { session.notice != nil },
                                        set: { if !$0 { session.notice = nil } }),
                   presenting: session.notice) { _ in
                Button("OK", role: .cancel) { }
            } message: { notice in
                Text(notice.message)
            }
            // Privacy screen: when the app resigns active, iOS snapshots the UI
            // for the app switcher (and writes it to disk). Cover the content so
            // balances, tokens, and a possibly-revealed seed never land in that
            // snapshot or on a mirrored/recorded screen while switching apps.
            .overlay {
                if scenePhase != .active {
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        Image(systemName: "bitcoinsign.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(.secondary)
                    }
                    .ignoresSafeArea()
                }
            }
            .animation(.easeOut(duration: 0.15), value: scenePhase)
            #if os(macOS)
            // The Mac has no cover window (see PrivacyShield): with the app
            // lock on, the wallet is covered here until the owner authenticates.
            .overlay {
                if AppLock.shared.isLocked {
                    ZStack {
                        Rectangle().fill(.regularMaterial)
                        LockedContent()
                    }
                    .ignoresSafeArea()
                    .task { AppLock.shared.promptIfDue() }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { AppLock.shared.lockIfEnabled() }
            }
            #endif
        }
        .alwaysOpenAtLaunch()
    }

}

/// What the cover shows: the app's mark, and an Unlock button while the app
/// lock is holding it closed.
struct LockedContent: View {
    private var lock: AppLock { AppLock.shared }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "bitcoinsign.circle.fill")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if lock.isLocked {
                Text("Wallet locked")
                    .font(.headline)
                Button("Unlock") {
                    Task { await lock.unlock() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(lock.isAuthenticating)
            }
        }
    }
}

private extension Scene {
    /// The Mac app has been seen launching with no window, only a menu bar
    /// (File > New Window brought one back). A wallet with nothing on screen
    /// looks broken, so ask for a window at every launch instead of leaving it
    /// to whatever window state macOS restores.
    func alwaysOpenAtLaunch() -> some Scene {
        #if os(macOS)
        return self.defaultLaunchBehavior(.presented)
        #else
        return self
        #endif
    }
}
