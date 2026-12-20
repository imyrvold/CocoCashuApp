import SwiftUI
import CocoCashuCore
import CocoCashuUI

/// Asks for an amount and creates a Lightning deposit at the deposit mint.
struct DepositAmountSheet: View {
    let wallet: ObservableWallet
    let mint: URL
    /// Called with the saved deposit; the caller shows its invoice.
    let onCreated: (Deposit) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var amountString = "100"
    @State private var isRequesting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            Text("Mint Tokens").font(.headline)
            Text("Enter the amount you want to receive.")
                .foregroundStyle(.secondary)
            Text("Deposit to \(mint.host ?? mint.absoluteString)")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Amount", text: $amountString)
#if os(iOS)
                .keyboardType(.numberPad)
#endif
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 150)
                .accessibilityLabel("Amount in sats")

            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red).font(.caption)
            }

            if isRequesting {
                ProgressView("Requesting Invoice…")
            } else {
                HStack {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.bordered)
                    Button("Get Invoice") { requestInvoice() }
                        .buttonStyle(.borderedProminent)
                        .disabled(WalletInput.positiveAmount(amountString) == nil)
                }
            }
        }
        .padding()
        .frame(minWidth: 300, minHeight: 200)
#if os(iOS)
        .presentationDetents([.height(280)])
#endif
    }

    private func requestInvoice() {
        guard let amount = WalletInput.positiveAmount(amountString) else { return }
        isRequesting = true
        errorMessage = nil
        Task {
            do {
                // The library saves the deposit to disk BEFORE returning the
                // invoice; if it cannot be saved this throws and no invoice is
                // shown.
                let deposit = try await wallet.manager.deposits.create(amount: amount, mint: mint)
                isRequesting = false
                onCreated(deposit)
            } catch {
                isRequesting = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Shows a deposit's invoice and collects the tokens once it is paid.
struct DepositInvoiceSheet: View {
    let wallet: ObservableWallet
    let deposit: Deposit
    /// Shown at first, for instance why the deposit could not be discarded.
    var initialError: String?
    /// The tokens were collected: the caller closes this sheet. (Done through
    /// the caller's own state, which also works while the sheet is still
    /// sliding in; a deposit at a test mint is paid that quickly.)
    let onCollected: () -> Void

    @State private var isChecking = false
    @State private var status: String?
    @State private var statusIsError = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Deposit \(deposit.amount) sats")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            InvoiceSheet(invoice: deposit.invoice)

            if let status {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(statusIsError ? .red : .secondary)
                    .multilineTextAlignment(.center)
            }

            HStack {
                if isChecking { ProgressView().controlSize(.small) }
                Spacer()
                Button("I’ve paid – Check now") {
                    Task { await check() }
                }
                .disabled(isChecking)
            }
            .padding(.horizontal)

            Text("You can close this sheet or the app. The invoice is saved, and the tokens are collected as soon as the payment is seen.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(minWidth: 360)
        .onAppear {
            if let initialError {
                status = initialError
                statusIsError = true
            } else {
                status = "Waiting for payment…"
            }
        }
        // Polls for as long as THIS deposit's sheet is on screen, and is cancelled
        // with it. There is no deadline: a slow payment is still collected, here
        // or at the next launch / return to the foreground.
        .task(id: deposit.quoteId) {
            while !Task.isCancelled {
                if await check() { return }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    /// One check. Returns true when there is nothing more to wait for. The
    /// library joins concurrent checks of the same deposit, so the button
    /// racing the poll loop cannot mint twice.
    @discardableResult
    private func check() async -> Bool {
        isChecking = true
        defer { isChecking = false }

        let result: Result<DepositOutcome, Error>
        do {
            result = .success(try await wallet.manager.deposits.checkAndMint(quoteId: deposit.quoteId))
        } catch {
            result = .failure(error)
        }
        // Collected is reported even if this sheet is on its way out.
        if case .success(.completed) = result {
            onCollected()
            return true
        }
        // The sheet went away while the mint was being asked.
        guard !Task.isCancelled else { return true }

        switch result {
        case .success(.awaitingPayment):
            // Keep a reason that was shown at first until something changes.
            if !(statusIsError && status == initialError) {
                status = "Waiting for payment…"
                statusIsError = false
            }
            return false
        case .success(.completed):
            return true
        case .success(.expired):
            status = "This invoice expired without being paid."
            statusIsError = true
            return true
        case .success(.issuedElsewhere):
            status = "The mint has already issued the tokens for this invoice, but not to this device. Use Scan for Lost Funds in settings to find them."
            statusIsError = true
            return true
        case .failure(let error):
            // Not an end state: the deposit is saved and the next check resumes it.
            status = "\(error.localizedDescription)\nThe invoice is saved; still trying."
            statusIsError = true
            return false
        }
    }
}
