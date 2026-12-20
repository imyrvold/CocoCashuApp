import SwiftUI
import CocoCashuCore
import CocoCashuUI

/// Receive ecash: paste, scan or tap a token and it is swapped into the wallet.
///
/// The same input also accepts a payment request (`creqA…`), which is the
/// opposite of a token: someone asking this wallet to pay. That is shown as a
/// confirmation in place of the form, and nothing is paid until it is approved.
struct ReceiveSheet: View {
    let wallet: ObservableWallet
    /// True while a created token has not been dealt with. A request cannot be
    /// paid then: the Send sheet shows one token at a time.
    let hasOutstandingToken: Bool
    /// A payment request was paid: the caller shows the token that pays it.
    let onRequestPaid: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tokenInput = ""
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var showScanner = false
    @State private var showRequestCreator = false
    /// A scanned or pasted NUT-18 payment request waiting for the user to
    /// approve it. Paying is never automatic.
    @State private var pendingRequest: PaymentRequest?
    /// A token from a mint the wallet has not used, waiting for the user to
    /// accept or decline it.
    @State private var unfamiliarMintToken: TokenSummary?
    // BC-UR animated-QR reassembly for the scanner (large tokens are shown as
    // multi-frame fountain-coded QR streams).
    @State private var urDecoder = URDecoder()
    @State private var urProgress: Double?
#if os(iOS)
    @State private var nfc = NFCService()
#endif

    var body: some View {
        Group {
            if let request = pendingRequest {
                requestConfirmation(request)
            } else {
                form
            }
        }
        .frame(minWidth: 300, minHeight: 300)
#if os(iOS)
        .presentationDetents([.height(400)])
#endif
        .interactiveDismissDisabled(isProcessing)
    }

    // MARK: - Form

    private var form: some View {
        VStack(spacing: 20) {
            Text("Receive Ecash").font(.headline)
            Text("Paste a Cashu token, or tap an NFC card.")
                .foregroundStyle(.secondary)

            TextEditor(text: $tokenInput)
                .frame(height: 100)
                .border(Color.gray.opacity(0.2))
                .padding(.horizontal)
                .autocorrectionDisabled()
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .accessibilityLabel("Token")

            if isProcessing { ProgressView() }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).font(.caption)
                    .multilineTextAlignment(.center)
            }

#if os(iOS)
            HStack {
                Button {
                    showScanner = true
                } label: {
                    Label("Scan QR", systemImage: "qrcode.viewfinder")
                }
                .disabled(isProcessing)

                if NFCService.isAvailable {
                    Spacer()
                    Button {
                        receiveViaNFC()
                    } label: {
                        Label("Receive via NFC", systemImage: "wave.3.right")
                    }
                    .disabled(isProcessing)
                }
            }
#endif

            Button("Claim Token") { claim() }
                .buttonStyle(.borderedProminent)
                .disabled(WalletInput.withoutCashuScheme(tokenInput).isEmpty || isProcessing)

            Button {
                showRequestCreator = true
            } label: {
                Label("Request Payment (QR)", systemImage: "arrow.down.circle")
            }
            .font(.footnote)
        }
        .padding()
        .alert("Token from a mint you have not used",
               isPresented: Binding(get: { unfamiliarMintToken != nil },
                                    set: { if !$0 { unfamiliarMintToken = nil } }),
               presenting: unfamiliarMintToken) { _ in
            Button("Receive") { claim(mintApproved: true) }
            Button("Cancel", role: .cancel) { }
        } message: { summary in
            Text("This token is for \(summary.amount) sats at \(summary.mint.host ?? summary.mint.absoluteString). Ecash is only worth something if its mint honours it, so receive it only if you trust this mint.")
        }
        .sheet(isPresented: $showRequestCreator) {
            RequestPaymentView(wallet: wallet)
        }
#if os(iOS)
        .sheet(isPresented: $showScanner) {
            ZStack(alignment: .bottom) {
                QRScannerView(isPresenting: $showScanner, foundCode: { _ in }) { scanned in
                    handleScannedFrame(scanned)
                }
                if let progress = urProgress {
                    // Animated (multi-part) QR in progress: keep the camera on it.
                    VStack(spacing: 6) {
                        ProgressView(value: progress)
                            .frame(maxWidth: 220)
                        Text("Animated QR: \(Int(progress * 100))% received. Keep the camera on it.")
                            .font(.caption)
                            .foregroundStyle(.white)
                    }
                    .padding()
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.bottom, 40)
                }
            }
            .onAppear {
                urDecoder = URDecoder()
                urProgress = nil
            }
        }
#endif
    }

    // MARK: - Payment request

    /// The user sees who gets what before anything is spent.
    private func requestConfirmation(_ request: PaymentRequest) -> some View {
        VStack(spacing: 16) {
            Label("Payment Request", systemImage: "arrow.up.circle")
                .font(.headline)
            Text("This is not a token to receive. Someone is asking you to pay.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let amount = request.amount, amount > 0 {
                Text("\(amount) sats")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .privacySensitive()
            } else {
                Text("This request does not state an amount, which this wallet does not support.")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            if let note = request.description, !note.isEmpty {
                Text("“\(note)”")
                    .font(.callout)
                    .multilineTextAlignment(.center)
            }

            let hosts = request.mints.map { URL(string: $0)?.host ?? $0 }
            Text(hosts.isEmpty ? "Paid from any mint you hold funds at." : "Paid from: \(hosts.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if isProcessing { ProgressView() }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).font(.caption).multilineTextAlignment(.center)
            }

            HStack {
                Button("Cancel") {
                    pendingRequest = nil
                    errorMessage = nil
                }
                .buttonStyle(.bordered)
                .disabled(isProcessing)

                if let amount = request.amount, amount > 0 {
                    Button("Pay \(amount) sats") { pay(request) }
                        .buttonStyle(.borderedProminent)
                        .disabled(isProcessing)
                }
            }

            Text("Paying creates an ecash token for the requester. It cannot be taken back once they claim it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    // MARK: - Actions

#if os(iOS)
    /// One camera frame from the scanner. Returns true when scanning should
    /// stop (a complete token or request was captured).
    private func handleScannedFrame(_ scanned: String) -> Bool {
        let value = WalletInput.withoutCashuScheme(scanned)

        if URDecoder.isUR(value) {
            // Multi-part animated QR: accumulate frames until the fountain
            // decoder completes. Bad or foreign frames are skipped, not fatal.
            do {
                try urDecoder.receivePart(value)
            } catch {
                return false
            }
            urProgress = urDecoder.progress
            guard let payload = urDecoder.result else { return false }
            guard let token = String(data: payload, encoding: .utf8), !token.isEmpty else {
                errorMessage = "Animated QR decoded, but its contents aren't a Cashu token."
                return true
            }
            tokenInput = WalletInput.withoutCashuScheme(token)
            claim()
            return true
        }

        // Static QR: token or creqA payment request, handled by `claim`.
        tokenInput = value
        claim()
        return true
    }

    /// Read a token from an NFC card (or an Android wallet acting as a tag) into
    /// the input field, then run the normal claim path.
    private func receiveViaNFC() {
        errorMessage = nil
        nfc.readToken(
            onToken: { token in
                tokenInput = token
                claim()
            },
            onError: { message in
                errorMessage = message
            }
        )
    }
#endif

    /// `mintApproved`: the user has agreed to accept ecash from a mint this
    /// wallet has not used before.
    private func claim(mintApproved: Bool = false) {
        // Re-entrancy guard: the scanner and NFC callbacks call this directly
        // (bypassing the button's disabled state), so a rapid double-fire could
        // otherwise launch two claims of the same token. The second would race
        // the first and fail with "already spent" once the first swap lands.
        guard !isProcessing else { return }

        // A pasted `cashu:` link is the same thing as a scanned one.
        var cleanToken = WalletInput.withoutCashuScheme(tokenInput)
        guard !cleanToken.isEmpty else { return }

        // Pasted UR strings: a single-part `ur:bytes/…` unwraps to the token
        // inside; one frame of an ANIMATED stream (`ur:bytes/N-M/…`) can never be
        // decoded alone, so say "use Scan QR" instead of a vague invalid-token
        // error.
        if URDecoder.isUR(cleanToken) {
            do {
                let payload = try URDecoder.decodeSinglePart(cleanToken)
                guard let inner = String(data: payload, encoding: .utf8), !inner.isEmpty else {
                    errorMessage = "This UR doesn't contain a Cashu token."
                    return
                }
                cleanToken = WalletInput.withoutCashuScheme(inner)
            } catch {
                errorMessage = (error as? BCURError)?.errorDescription ?? error.localizedDescription
                return
            }
        }

        if cleanToken.hasPrefix("creqA") {
            // Decode only. Nothing is paid until the user approves the amount on
            // the confirmation shown in place of this form.
            do {
                pendingRequest = try PaymentRequest.decode(cleanToken)
                errorMessage = nil
                tokenInput = ""
            } catch {
                errorMessage = "This payment request could not be read."
            }
            return
        }

        isProcessing = true
        errorMessage = nil
        let token = cleanToken

        Task {
            do {
                let manager = wallet.manager

                // Ecash is a claim on the mint that issued it. A token from a
                // mint this wallet has never used is not swapped until the user
                // has seen which mint it is and agreed.
                if !mintApproved, let summary = try? manager.summary(ofToken: token),
                   !(await manager.hasUsedMint(summary.mint)) {
                    isProcessing = false
                    unfamiliarMintToken = summary
                    return
                }

                // The token is swapped at its own mint, named in the token.
                try await manager.receive(token: token)

                isProcessing = false
                tokenInput = ""
#if os(iOS)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
#endif
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isProcessing = false
            }
        }
    }

    /// Pay a payment request: create a token that satisfies it and hand it to
    /// the caller, which shows it (QR and copy) for the requester to claim.
    /// This is the QR-based tap-to-pay path, the only one that works iPhone to
    /// iPhone.
    private func pay(_ request: PaymentRequest) {
        guard !isProcessing else { return }
        guard !hasOutstandingToken else {
            errorMessage = "You still have a token that has not been marked as shared. Open Send, finish with that token, then pay this request."
            return
        }
        isProcessing = true
        errorMessage = nil

        Task {
            do {
                let token = try await wallet.manager.fulfillPaymentRequest(request, tokenVersion: .v4)
                isProcessing = false
                pendingRequest = nil
                tokenInput = ""
                onRequestPaid(token)
            } catch {
                errorMessage = error.localizedDescription
                isProcessing = false
            }
        }
    }
}
