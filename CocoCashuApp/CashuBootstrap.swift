// CashuBootstrap.swift
import Foundation
import CocoCashuCore
import CocoCashuUI

/// The app's composition root, reduced to the two genuinely app-level choices:
/// which mint is the default and where wallet files live. All wiring
/// (repositories, seed handling, engine, launch reconciliation) is done by the
/// library's `CashuWalletFactory`.
@MainActor
enum CashuBootstrap {
  static let defaultMint = URL(string: "https://cashu.cz")!
  static let storage = WalletStorage.standard()

  private static var walletTask: Task<ObservableWallet, Error>?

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
  static func sharedWallet() async throws -> ObservableWallet {
    if let walletTask { return try await walletTask.value }
    let task = Task { try await CashuWalletFactory.makeWallet(defaultMint: defaultMint, storage: storage) }
    walletTask = task
    do {
      return try await task.value
    } catch {
      walletTask = nil
      throw error
    }
  }

  /// Move an unreadable wallet file out of the way (it is renamed, not deleted)
  /// so the wallet can open without it. For the proofs and counters files the
  /// library then rescans the mints from the seed at the next open.
  static func setAsideDamagedFile(_ file: URL) throws {
    try storage.setAside(file)
  }

  // MARK: - Reset

  /// Clears the stored balance only. Keeps the seed AND the NUT-13 counter, so
  /// future derivations continue forward and never reuse blinded outputs.
  static func clearBalance() {
    storage.clearBalance()
  }

  /// Full wallet reset: wipes all wallet files and the seed from the Keychain.
  /// On next launch a brand-new seed is generated with a fresh counter.
  static func resetWalletNewSeed() {
    storage.resetForNewSeed()
    SeedManager.shared.deleteFromKeychain()
  }

  /// Called after a DIFFERENT seed was imported into the Keychain: wipe the old
  /// seed's state but keep the newly saved seed (and the mint registry — see
  /// WalletStorage.resetForImportedSeed).
  static func resetStateForImportedSeed() {
    storage.resetForImportedSeed()
  }
}
