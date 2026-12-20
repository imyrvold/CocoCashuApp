//
//  MeltView.swift
//  CocoCashuApp
//
//  Created by Ivan C Myrvold on 26/12/2025.
//

import SwiftUI
import CocoCashuCore
import CocoCashuUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct MeltView: View {
    @Bindable var wallet: ObservableWallet
    @Environment(\.dismiss) var dismiss
    
    @State private var invoice: String = ""
    @State private var statusMessage: String = ""
    @State private var isProcessing = false
    @State private var amountToPay: Int64? = nil
    @State private var showingScanner = false
    /// The Lightning fee the mint reserves for this invoice, once it has been asked.
    @State private var feeReserve: Int64? = nil
    /// Set once a payment has been handed to the mint and is still settling:
    /// the form is locked so the same invoice cannot be paid a second time.
    @State private var awaitingSettlement = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Lightning Invoice") {
                    TextField("lnbc...", text: $invoice, axis: .vertical)
                        .lineLimit(3...6)
                        .disabled(isProcessing || awaitingSettlement)
                        .onChange(of: invoice) { _, newValue in
                            // Scanned, pasted and typed text all pass through
                            // here, so this is the one place that tidies it.
                            let tidy = Self.normalized(newValue)
                            if tidy != newValue {
                                invoice = tidy
                                return
                            }
                            feeReserve = nil
                            // Auto-detect amount when user pastes
                            if let amt = decodeAmount(from: newValue) {
                                amountToPay = amt
                                statusMessage = "Invoice for \(amt) sats"
                            } else if !newValue.isEmpty {
                                statusMessage = "Could not detect amount (Is this a valid BOLT11?)"
                                amountToPay = nil
                            } else {
                                statusMessage = ""
                                amountToPay = nil
                            }
                        }
                    
                    HStack {
                        Button("Paste") { pasteFromClipboard() }
                            .buttonStyle(.borderless)
                            .disabled(isProcessing || awaitingSettlement)
                        
                        Spacer()
                        
                        #if os(iOS)
                        Button {
                            showingScanner = true
                        } label: {
                            Label("Scan QR", systemImage: "qrcode.viewfinder")
                        }
                        .buttonStyle(.borderless)
                        #endif
                    }
                }
                
                if let amt = amountToPay {
                    Section {
                        Text("Amount: \(amt) sats")
                            .font(.headline)
                        if let feeReserve, feeReserve > 0 {
                            Text("Lightning fee: up to \(feeReserve) sats")
                            Text("The mint sets this aside for routing. Whatever is not used comes back to your wallet.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if feeReserve != nil {
                            Text("Lightning fee: none")
                        }
                    }
                }
                
                if !statusMessage.isEmpty {
                    Section {
                        Text(statusMessage)
                            .foregroundStyle(statusMessage.contains("Success") ? .green : .orange)
                    }
                }
                
                Section {
                    if isProcessing {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Paying… A Lightning payment can take a couple of minutes. Please keep this open.")
                                .font(.callout)
                        }
                    } else if awaitingSettlement {
                        Button("Done") { dismiss() }
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Pay Invoice") { Task { await payInvoice() } }
                            .disabled(invoice.isEmpty || amountToPay == nil)
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Pay Invoice")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isProcessing)
                }
            }
            // Closing the sheet mid-payment would hide how it ended.
            .interactiveDismissDisabled(isProcessing)
            // Ask the mint what it will reserve for fees, so the cost is on
            // screen before Pay is tapped. Restarts whenever the invoice changes.
            .task(id: invoice) { await loadFeeReserve() }
            #if os(iOS)
            .sheet(isPresented: $showingScanner) {
                QRScannerView(isPresenting: $showingScanner) { code in
                    self.invoice = code // This triggers the onChange logic automatically!
                }
            }
            #endif
            // Form size on macOS
            #if os(macOS)
            .frame(minWidth: 400, minHeight: 400)
            #endif

            .padding(.horizontal)
        }
    }
    
    // MARK: - Logic
    
    /// One form for every way an invoice arrives: no surrounding space, no
    /// `lightning:` prefix (most wallets' QR codes carry it, this app's included),
    /// and lower case (QR codes are often upper case).
    static func normalized(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("lightning:") {
            text = String(text.dropFirst("lightning:".count))
        }
        if text.lowercased().hasPrefix("ln") { text = text.lowercased() }
        return text
    }

    private func loadFeeReserve() async {
        // Wait for typing to stop before asking the mint.
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard !Task.isCancelled, let amount = amountToPay, !isProcessing, !awaitingSettlement else { return }
        let destination = invoice
        guard let mint = try? await wallet.manager.selectMint(covering: amount),
              let quote = try? await wallet.manager.mintService.api.requestMeltQuote(mint: mint, amount: amount, destination: destination),
              !Task.isCancelled, destination == invoice else { return }
        feeReserve = quote.feeReserve
    }

    private func payInvoice() async {
        guard let amount = amountToPay else { return }
        
        isProcessing = true
        statusMessage = "Processing..."
        
        // 1. Find a mint with enough balance (library logic: largest balance
        // that covers the amount — a melt spends proofs from ONE mint).
        let mintURL: URL
        do {
            mintURL = try await wallet.manager.selectMint(covering: amount)
        } catch {
            statusMessage = "Insufficient funds in any single mint."
            isProcessing = false
            return
        }
        
        do {
            // 2. Execute Melt. `spend` submits the melt and, if the mint reports the
            // Lightning payment still in flight (PENDING), polls until it settles.
            let result = try await wallet.manager.mintService.spend(amount: amount, from: mintURL, to: invoice)

            switch result {
            case .paid:
                statusMessage = "Success! Payment sent."
                isProcessing = false
                // Auto-close after short delay
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                dismiss()

            case .pending:
                // Accepted but not yet settled — this is NOT a failure. The funds
                // are held aside and the payment will confirm on its own; the app
                // reconciles it automatically.
                statusMessage = "Payment is processing — the mint is still settling it. You can close this; it shows as Pending in History and confirms on its own."
                awaitingSettlement = true
                isProcessing = false
            }

        } catch {
            statusMessage = "Failed: \(error.localizedDescription)"
            isProcessing = false
        }
    }
    
    // MARK: - Cross-Platform Clipboard Helper
    
    private func pasteFromClipboard() {
        var pastedString: String?
        
        #if os(iOS)
        pastedString = UIPasteboard.general.string
        #elseif os(macOS)
        pastedString = NSPasteboard.general.string(forType: .string)
        #endif
        
        if let str = pastedString {
            self.invoice = Self.normalized(str)
        }
    }
    
    // MARK: - Simple BOLT11 Decoder Helper
    
    /// Amount preview from the invoice string. The decoder lives in
    /// CocoCashuCore (`BOLT11.amountSats`) with test vectors; MintService.spend
    /// still verifies the amount against the mint's quote and aborts on mismatch.
    private func decodeAmount(from invoice: String) -> Int64? {
        BOLT11.amountSats(from: invoice)
    }
}
