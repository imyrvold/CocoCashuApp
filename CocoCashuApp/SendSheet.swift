import SwiftUI
import CocoCashuCore
import CocoCashuUI

/// Send ecash: an amount form, or, while a created token has not been handed
/// over yet, that token (QR, copy, NFC card) with the ways to finish with it.
/// One token is dealt with at a time.
struct SendSheet: View {
    let wallet: ObservableWallet
    /// A created token that could not be written to disk. Normally nil: tokens
    /// are saved by the library and read back through `wallet.outgoingTokens`.
    @Binding var unsavedToken: String?

    @Environment(\.dismiss) private var dismiss
    // Send gets its OWN amount state: sharing the deposit field pre-filled this
    // sheet with the last deposit amount, one tap away from an irreversible
    // over-sized bearer token.
    @State private var amountString = ""
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var confirmShared = false
    // nil = automatic (largest-balance mint covering the amount); otherwise the
    // chosen mint's URL string, to send from a specific mint.
    @State private var selectedMintURL: String?
#if os(iOS)
    @State private var nfc = NFCService()
    /// What the last write to an NFC card did, shown under the token.
    @State private var nfcNote: String?
#endif

    /// The saved token still waiting to be handed over, if any. It survives the
    /// sheet being closed and the app being closed.
    private var outstandingToken: OutgoingToken? { wallet.outgoingTokens.first }
    private var tokenToShare: String? { outstandingToken?.token ?? unsavedToken }

    var body: some View {
        // Scrollable: on the Mac a sheet is no taller than its window, and the
        // token view (QR, token text, buttons) is taller than a small window.
        ScrollView {
            VStack(spacing: 20) {
                Text("Send Ecash").font(.headline)
                if let token = tokenToShare {
                    tokenView(token)
                } else {
                    amountForm
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 300, minHeight: 300)
#if os(iOS)
        .presentationDetents(tokenToShare == nil ? [.height(300)] : [.large])
#endif
        .interactiveDismissDisabled(isProcessing)
    }

    // MARK: - Amount form

    @ViewBuilder
    private var amountForm: some View {
        Text("Enter amount to convert to token.")
            .foregroundStyle(.secondary)

        TextField("Amount", text: $amountString)
#if os(iOS)
            .keyboardType(.numberPad)
#endif
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 150)
            .accessibilityLabel("Amount in sats")

        // Mint picker: a token spends from ONE mint. Default "Automatic"
        // uses the largest-balance mint that covers the amount; pick a
        // specific one to match a recipient who only trusts that mint.
        let mints = wallet.mintBalances
        if mints.count > 1 {
            Picker("From mint", selection: $selectedMintURL) {
                Text("Automatic").tag(String?.none)
                ForEach(mints) { m in
                    Text("\(m.host) (\(m.balance))").tag(String?.some(m.url))
                }
            }
            .pickerStyle(.menu)
        }

        if isProcessing { ProgressView() }
        if let errorMessage {
            Text(errorMessage).foregroundStyle(.red).font(.caption)
        }

        Button("Create Token") { createToken() }
            .buttonStyle(.borderedProminent)
            .disabled(isProcessing || WalletInput.positiveAmount(amountString) == nil)
    }

    // MARK: - Token

    @ViewBuilder
    private func tokenView(_ token: String) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
            .accessibilityHidden(true)
        Text("Token Created!").font(.headline)
        if let record = outstandingToken {
            Text("\(record.amount) sats · \(record.createdAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            // Could not be written to disk: it exists only on this screen.
            Text("This token could not be saved on the device. Share it or take it back before closing the app.")
                .font(.caption)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        }

        // QR is the iPhone-to-iPhone hand-off: the recipient scans it
        // with their wallet camera. Static when compact (V4/cashuB
        // usually is); automatically animated (BC-UR) when too dense
        // for a single code.
        TokenQRDisplay(content: token, size: 200)
            .privacySensitive()
            .accessibilityLabel("QR code of the token")

        Text(token)
            .font(.caption2)
            .monospaced()
            .lineLimit(2)
            .truncationMode(.middle)
            .padding(8)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(8)
            .privacySensitive()
            .accessibilityLabel("Token text")

#if os(iOS)
        if NFCService.isAvailable {
            Button {
                writeToCard(token)
            } label: {
                Label("Write to NFC card", systemImage: "wave.3.right")
            }
            if let nfcNote {
                Text(nfcNote)
                    .font(.caption)
                    .foregroundStyle(.green)
                    .multilineTextAlignment(.center)
            }
        }
#endif

        Button("Copy to Clipboard") {
            // The token is live money until the recipient claims it, so it
            // leaves the clipboard after 5 minutes. It may travel over
            // Universal Clipboard: pasting on another of the user's own
            // devices is a legitimate way to share a token.
            Clipboard.copy(token, expiresAfter: 300)
        }
        .buttonStyle(.borderedProminent)

        if isProcessing { ProgressView() }
        if let errorMessage {
            Text(errorMessage).foregroundStyle(.red).font(.caption).multilineTextAlignment(.center)
        }

        Text("The token stays saved in the wallet until you mark it as shared or take it back.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

        // Three explicit buttons. The token is the ONLY handle on money
        // already swapped away at the mint, so none of them loses it by
        // accident: the one that stops keeping it asks first.
        VStack(spacing: 10) {
            Button("I've Shared It") { confirmShared = true }
                .buttonStyle(.bordered)
            Button("Take It Back Into My Wallet") { takeBack(token) }
                .buttonStyle(.bordered)
            Button("Keep for Later") { dismiss() }
                .buttonStyle(.bordered)
        }
        .disabled(isProcessing)
        .alert("Has the recipient got this token?", isPresented: $confirmShared) {
            Button("Yes, Remove It", role: .destructive) { forget(token) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("After this the wallet no longer keeps a copy. If the recipient does not have the token, the money is lost.")
        }
    }

    // MARK: - Actions

    private func createToken() {
        guard let amount = WalletInput.positiveAmount(amountString) else { return }
        isProcessing = true
        errorMessage = nil

        // A choice left over from an earlier send only counts while that mint
        // still holds funds: the picker is hidden when one mint is left, so a
        // stale choice could otherwise never be changed and every send failed.
        if let selected = selectedMintURL, !wallet.mintBalances.contains(where: { $0.url == selected }) {
            selectedMintURL = nil
        }
        let chosenMintURL = selectedMintURL

        Task {
            do {
                // 1. Pick the mint. A Cashu token spends proofs from ONE mint. If
                // the user chose a specific mint, honor it (and check it covers the
                // amount); otherwise auto-pick the largest-balance covering mint.
                let mint: URL
                if let chosen = chosenMintURL, let chosenURL = URL(string: chosen) {
                    let balance = wallet.mintBalances.first { $0.url == chosen }?.balance ?? 0
                    guard balance >= amount else {
                        throw SendError("That mint only holds \(balance) sats, not enough for \(amount).")
                    }
                    mint = chosenURL
                } else {
                    do {
                        mint = try await wallet.manager.selectMint(covering: amount)
                    } catch {
                        throw SendError("No single mint holds enough balance for \(amount) sats. Tokens can only be created from one mint at a time.")
                    }
                }

                // 2. Create the token. `createToken` picks and reserves only the
                // proofs it needs from the repository (not from this view's cached
                // copy), and handles a refused or lost swap safely: refused or
                // unreachable releases the inputs, an unknown outcome parks them
                // for reconciliation. Emit V4 (cashuB): compact for QR codes and
                // NFC cards; modern wallets read it.
                let token = try await wallet.manager.mintService.createToken(amount: amount, from: mint, tokenVersion: .v4)

                // The library has already saved it; if that save failed it is
                // held in memory instead, so it is shown either way.
                await wallet.refreshOutgoingTokens()
                if !wallet.outgoingTokens.contains(where: { $0.token == token }) {
                    unsavedToken = token
                }
#if os(iOS)
                nfcNote = nil   // belongs to the previous token
#endif
                amountString = ""
                selectedMintURL = nil
                isProcessing = false
            } catch {
                errorMessage = error.localizedDescription
                isProcessing = false
            }
        }
    }

    /// The user confirmed the token was handed over: stop keeping it.
    private func forget(_ token: String) {
        Task {
            do {
                if let record = wallet.outgoingTokens.first(where: { $0.token == token }) {
                    try await wallet.manager.mintService.removeOutgoingToken(id: record.id)
                    await wallet.refreshOutgoingTokens()
                }
                if unsavedToken == token { unsavedToken = nil }
                errorMessage = nil
                if tokenToShare == nil { dismiss() }
            } catch {
                errorMessage = "The token could not be removed: \(error.localizedDescription)"
            }
        }
    }

    /// Redeem our own token back into the wallet, for a token that was never
    /// handed over. The saved copy is only removed once the mint has answered.
    private func takeBack(_ token: String) {
        guard !isProcessing else { return }
        isProcessing = true
        errorMessage = nil

        Task {
            let manager = wallet.manager
            var message: String?
            do {
                try await manager.receive(token: token)
            } catch where error.mintErrorCode == 11001 {
                // Already redeemed: the saved copy is worth nothing any more.
                message = "The mint says this token has already been claimed, so it has been removed. If nobody else had it, run a restore scan from Settings to recover the funds."
            } catch {
                // Unknown outcome or refused for another reason: keep the token.
                errorMessage = error.localizedDescription
                isProcessing = false
                return
            }

            if let record = wallet.outgoingTokens.first(where: { $0.token == token }) {
                try? await manager.mintService.removeOutgoingToken(id: record.id)
                await wallet.refreshOutgoingTokens()
            }
            if unsavedToken == token { unsavedToken = nil }
            isProcessing = false
            errorMessage = message
            if message == nil, tokenToShare == nil { dismiss() }
        }
    }

#if os(iOS)
    /// Write the token onto a writable NFC card (an offline bearer card).
    private func writeToCard(_ token: String) {
        errorMessage = nil
        nfcNote = nil
        nfc.writeToken(
            token,
            onSuccess: {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                nfcNote = "Written to the card and read back. The card now carries this token: mark it as shared once you have handed the card over."
            },
            onError: { message in
                errorMessage = message
            }
        )
    }
#endif
}

private struct SendError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
