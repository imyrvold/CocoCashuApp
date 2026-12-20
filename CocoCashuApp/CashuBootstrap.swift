// CashuBootstrap.swift
import Foundation
import CocoCashuCore
import CocoCashuUI
#if DEBUG
import CocoCashuTestSupport
#endif

/// The app's composition root, reduced to the two genuinely app-level choices:
/// which mint a new wallet starts with and where wallet files live. All wiring
/// (repositories, seed handling, engine, launch reconciliation) is done by the
/// library's `CashuWalletFactory`.
@MainActor
enum CashuBootstrap {
  /// The mint a new wallet starts with. Only a starting value: the user picks
  /// the mint for deposits on the Mints screen (see `WalletSession.depositMint`).
  nonisolated static let defaultMint = URL(string: "https://cashu.cz")!
  static let storage = WalletStorage.standard()

  private static var walletTask: Task<ObservableWallet, Error>?

  /// True when the app was started by its UI tests (`-uiTestWallet`): the
  /// wallet is then a funded one in memory on a fake mint. The Keychain, the
  /// wallet files and the network are not touched, so the tests never create
  /// a real seed or contact a real mint. Always false in a release build.
  nonisolated static let isUITest: Bool = {
    #if DEBUG
    return ProcessInfo.processInfo.arguments.contains("-uiTestWallet")
    #else
    return false
    #endif
  }()

  /// The mint a new wallet's deposits go to.
  nonisolated static var startingMint: URL {
    #if DEBUG
    if isUITest { return DemoWallet.mintURL }
    #endif
    return defaultMint
  }

  /// The ONE wallet for this process. Every caller — every window — gets the same
  /// instance, including callers that arrive while it is still being built.
  ///
  /// Building a second wallet would put a second set of repositories on the same
  /// files: each keeps its own in-memory copy of the proofs and of the NUT-13
  /// counters, so whichever wrote last would erase the other's changes, and both
  /// could hand out the same derivation indices.
  ///
  /// Throws when the wallet cannot be opened safely: the seed could not be read
  /// from the Keychain, or a wallet file exists but is unreadable
  /// (`WalletStorageError`). Nothing is created or overwritten in that case — the
  /// caller shows the error and lets the user retry. A failed attempt is not
  /// cached, so calling again tries again.
  static func sharedWallet(startingMint: URL = defaultMint) async throws -> ObservableWallet {
    if let walletTask { return try await walletTask.value }
    let task = Task { () async throws -> ObservableWallet in
      #if DEBUG
      if isUITest {
        let wallet = ObservableWallet(manager: try await DemoWallet.make(funded: 1000).manager)
        await wallet.refreshAll()
        return wallet
      }
      #endif
      return try await CashuWalletFactory.makeWallet(defaultMint: startingMint, storage: storage)
    }
    walletTask = task
    do {
      return try await task.value
    } catch {
      walletTask = nil
      throw error
    }
  }

  /// Close the wallet for good, so its files can be reset or replaced while
  /// the app keeps running. After this returns nothing the old wallet still
  /// has in flight can write to disk, and `sharedWallet()` builds a new one.
  static func closeWallet() async {
    guard let task = walletTask else { return }
    walletTask = nil
    (try? await task.value)?.manager.close()
  }

  /// Move an unreadable wallet file out of the way (it is renamed, not deleted)
  /// so the wallet can open without it. For the proofs and counters files the
  /// library then rescans the mints from the seed at the next open.
  static func setAsideDamagedFile(_ file: URL) throws {
    try storage.setAside(file)
  }

  // MARK: - Reset
  //
  // Call these only on a closed wallet (`closeWallet()`), through
  // `WalletSession`: an open wallet would write its in-memory state back.

  /// Clears the stored balance only. Keeps the seed AND the NUT-13 counter, so
  /// future derivations continue forward and never reuse blinded outputs.
  static func clearBalance() {
    guard !isUITest else { return }
    storage.clearBalance()
  }

  /// Full wallet reset: wipes all wallet files and the seed from the Keychain.
  /// The next wallet opened generates a brand-new seed with a fresh counter.
  static func resetWalletNewSeed() {
    guard !isUITest else { return }
    storage.resetForNewSeed()
    SeedManager.shared.deleteFromKeychain()
  }

  /// Called after a DIFFERENT seed was imported into the Keychain: wipe the old
  /// seed's state but keep the newly saved seed (and the mint registry — see
  /// WalletStorage.resetForImportedSeed).
  static func resetStateForImportedSeed() {
    guard !isUITest else { return }
    storage.resetForImportedSeed()
  }
}
