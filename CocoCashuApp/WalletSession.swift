import Foundation
import Observation
import CocoCashuCore
import CocoCashuUI

/// The wallet the app is showing, for every window, and the only place that
/// replaces it.
///
/// Reset, Clear Balance and Import used to change the files and then end the
/// process with `exit(0)`. They now close the running wallet, change the files
/// and open a new wallet in the same process. Closing first matters: work the
/// old wallet still has in flight (a reconcile pass started when Face ID
/// returned, a deposit check) can no longer write the old proofs or counters
/// over the new wallet's files.
@MainActor
@Observable
final class WalletSession {
    static let shared = WalletSession()

    struct Notice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    private(set) var wallet: ObservableWallet?
    private(set) var error: Error?
    /// Shown while there is no wallet on screen.
    private(set) var status = "Loading wallet…"
    /// The outcome of a reset or import, shown once the new wallet is open.
    var notice: Notice?

    /// The mint new Lightning deposits go to. Starts as the built-in default;
    /// changed on the Mints screen.
    var depositMint: URL {
        didSet {
            guard !CashuBootstrap.isUITest else { return }
            UserDefaults.standard.set(depositMint.absoluteString, forKey: Self.depositMintKey)
        }
    }

    private static let depositMintKey = "depositMint"

    private init() {
        let saved = CashuBootstrap.isUITest
            ? nil
            : UserDefaults.standard.string(forKey: Self.depositMintKey).flatMap(URL.init(string:))
        depositMint = saved ?? CashuBootstrap.startingMint
    }

    /// Open the wallet if it is not open. Safe to call from every window.
    func open() async {
        guard wallet == nil else { return }
        error = nil
        do {
            wallet = try await CashuBootstrap.sharedWallet(startingMint: depositMint)
        } catch {
            // Fail closed, but visibly: no new seed, no empty store, and no
            // crash loop either. The user sees why and can retry.
            self.error = error
        }
    }

    // MARK: - Replacing the wallet

    /// Remove the tokens stored on this device. The seed and its derivation
    /// counters stay, so a scan can find the tokens again.
    func clearBalance() async {
        await replaceWallet(status: "Removing local tokens…") {
            CashuBootstrap.clearBalance()
        }
        if wallet != nil {
            notice = Notice(title: "Local tokens removed",
                            message: "The recovery phrase is unchanged. Scan for Lost Funds in settings looks for the tokens again at your mints.")
        }
    }

    /// Delete the seed and every wallet file, and start a new wallet.
    func resetWithNewSeed() async {
        await replaceWallet(status: "Creating a new wallet…") {
            CashuBootstrap.resetWalletNewSeed()
        }
        if wallet != nil {
            notice = Notice(title: "New wallet created",
                            message: "This wallet has a new recovery phrase. Write it down (settings, Tap to Reveal Seed) before you receive funds.")
        }
    }

    /// Replace the wallet with the one belonging to `words`, then look for its
    /// funds at the mints this device knows.
    func importSeed(_ words: [String]) async {
        var saveError: Error?
        await replaceWallet(status: "Importing wallet and scanning mints…") {
            // Asks the next open to scan the mints from the seed. Set first, so
            // an interruption anywhere below still ends in a scan.
            guard !CashuBootstrap.isUITest else { return }
            CashuBootstrap.storage.markNeedsScan()
            do {
                try SeedManager.shared.saveToKeychain(phrase: words)
            } catch {
                // The old seed is still in place and its files are untouched.
                saveError = error
                return
            }
            CashuBootstrap.resetStateForImportedSeed()
        }
        if let saveError {
            notice = Notice(title: "Import failed",
                            message: "The recovery phrase could not be saved (\(saveError.localizedDescription)). Your existing wallet has not been changed.")
            return
        }
        guard let wallet else { return }   // could not reopen: the error screen says why
        var message = "Found \(wallet.totalBalance) sats at the mints this device knows."
        if CashuBootstrap.storage.needsScan {
            message += "\n\nNot every mint could be reached. The scan is repeated the next time the app starts, or run Scan for Lost Funds in settings."
        } else {
            message += "\n\nIf you used other mints with this recovery phrase, enter them under Scan for Lost Funds in settings."
        }
        notice = Notice(title: "Wallet imported", message: message)
    }

    private func replaceWallet(status: String, _ change: () -> Void) async {
        self.status = status
        // Taking the wallet away first removes the wallet screens, which
        // cancels their polling tasks.
        wallet = nil
        error = nil
        await CashuBootstrap.closeWallet()
        change()
        await open()
        self.status = "Loading wallet…"
    }
}
