import SwiftUI
import CocoCashuCore

struct ImportWalletView: View {
    @Environment(\.dismiss) var dismiss
    /// What replacing the wallet puts at risk (balance, deposits, tokens).
    let stake: String
    @State private var wordsInput: String = ""
    @State private var errorMessage: String = ""
    @State private var showingConfirmation = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Recovery Phrase") {
                    // Text Editor for pasting words easily
                    TextEditor(text: $wordsInput)
                        .frame(height: 100)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                        .overlay(alignment: .topLeading) {
                            Text("Enter your 12 words separated by spaces...")
                                .foregroundStyle(.gray.opacity(wordsInput.isEmpty ? 0.5 : 0))
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }
                    
                    Text("This replaces the wallet on this device. \(stake) Make sure its recovery phrase is written down first.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                
                Section {
                    Button("Restore Wallet") {
                        validateAndConfirm()
                    }
                    .disabled(words.count != 12)
                }
                
                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Import Wallet")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Replace this wallet?", isPresented: $showingConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Replace", role: .destructive) {
                    performImport()
                }
            } message: {
                Text("\(stake)\n\nThe current recovery phrase, tokens and history are deleted from this device and replaced by the imported wallet. Unless the current 12 words are written down, these funds cannot be recovered. The imported wallet's mints are then scanned for its funds.")
            }
        }
    }
    
    private var words: [String] {
        wordsInput.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
    }

    private func validateAndConfirm() {
        guard words.count == 12 else {
            errorMessage = "Please enter exactly 12 words."
            return
        }

        if SeedManager.shared.isValid(words) {
            errorMessage = ""
            showingConfirmation = true
        } else {
            errorMessage = "Invalid seed phrase. Checksum failed."
        }
    }

    private func performImport() {
        let words = self.words
        Task {
            guard await DeviceAuth.confirm(reason: "Authenticate to replace this wallet") else { return }
            // The session closes the running wallet, swaps the seed and the
            // files, opens the imported wallet and scans its mints. This sheet
            // goes away with the old wallet's screens; the result is shown on
            // the new wallet.
            dismiss()
            await WalletSession.shared.importSeed(words)
        }
    }
}
