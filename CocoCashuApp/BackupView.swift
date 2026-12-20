import SwiftUI
import CocoCashuUI
import CocoCashuCore

struct BackupView: View {
    @State private var words: [String] = []
    @State private var isRevealed = false
    @State private var copied = false
    @State private var isScanning = false
    @State private var showAlert = false
    @State private var alertTitle = "Scan Complete"
    @State private var alertMessage = ""
    @State private var showImportSheet = false
    @State private var showResetConfirm = false
    @State private var showClearConfirm = false
    @State private var customMintURL = ""
    @Environment(\.scenePhase) private var scenePhase
    let wallet: ObservableWallet

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Secret Recovery Phrase")
                        .font(.headline)
                    Text("Write down these 12 words on paper and store them safely. If you lose your phone, this is the ONLY way to recover your funds.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 5)
            }
            
            Section {
                if isRevealed {
                    // Grid Layout for Words
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                        ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                            HStack {
                                Text("\(index + 1).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20, alignment: .trailing)
                                Text(word)
                                    .font(.system(.body, design: .monospaced))
                                    .bold()
                            }
                            .padding(8)
                            .background(Color.gray.opacity(0.1))
                            .cornerRadius(6)
                        }
                    }
                    .padding(.vertical)
                    .privacySensitive()

                    Button {
                        let string = words.joined(separator: " ")
                        #if os(iOS)
                        // The seed is total wallet control. Keep it off Universal
                        // Clipboard (.localOnly) and auto-purge it (.expirationDate)
                        // so it can't linger for other apps or sync to nearby devices.
                        UIPasteboard.general.setItems(
                            [["public.utf8-plain-text": string]],
                            options: [
                                .localOnly: true,
                                .expirationDate: Date().addingTimeInterval(60)
                            ]
                        )
                        #elseif os(macOS)
                        // macOS has no per-item expiry, but mark the item "concealed"
                        // so clipboard-history managers skip persisting the seed.
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(string, forType: .string)
                        NSPasteboard.general.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
                        #endif
                        copied = true
                        
                        // Haptic Feedback
                        #if os(iOS)
                        let generator = UINotificationFeedbackGenerator()
                        generator.notificationOccurred(.success)
                        #endif
                        
                        // Reset "Copied" text after 2s
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    } label: {
                        HStack {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "Copied!" : "Copy to Clipboard")
                        }
                    }
                } else {
                    Button {
                        revealSeed()
                    } label: {
                        HStack {
                            Image(systemName: "eye")
                            Text("Tap to Reveal Seed")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                }
            } footer: {
                if isRevealed {
                    Text("Never share these words with anyone.")
                        .foregroundStyle(.red)
                }
            }
            
            Section {
                Text("Scan for Lost Funds")
                    .font(.headline)
                    .padding(.vertical, 5)
            }
            
            Section {
                TextField("Extra mint URL to scan (optional)", text: $customMintURL)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif

                Button {
                    startScan() // Call helper function
                } label: {
                    HStack {
                        if isScanning {
                            ProgressView()
                                .padding(.trailing, 5)
                        } else {
                            Image(systemName: "square.and.arrow.down.fill")
                        }
                        Text(isScanning ? "Scanning..." : "Scan for Lost Funds")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                }
                .disabled(isScanning)
            } header: {
                Text("Recovery")
            } footer: {
                Text("Scans every mint this wallet knows (the default mint and any mint you hold funds at) for tokens derived from your seed that are not on this device. If you held funds at another mint before restoring, enter its URL above so it gets scanned too.")
            }
            
            Section {
                NavigationLink {
                    MintsView(wallet: wallet)
                } label: {
                    Label("Mints", systemImage: "building.columns")
                }
            } footer: {
                Text("Add a mint, or choose the mint that Lightning deposits go to.")
            }

            Section {
                Button {
                    showImportSheet = true
                } label: {
                    Label("Import / Recover Wallet", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.red)
                }

                Button {
                    showClearConfirm = true
                } label: {
                    Label("Clear Balance (Keep Recovery Phrase)", systemImage: "trash")
                        .foregroundStyle(.red)
                }

                Button {
                    showResetConfirm = true
                } label: {
                    Label("Reset Wallet (New Seed)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Danger Zone")
            } footer: {
                Text("Clear Balance deletes the tokens stored on this device but keeps your recovery phrase, so a scan can usually find them again. Reset Wallet also deletes the recovery phrase: funds that are not backed up are lost for good. Each of these asks for Face ID or your passcode.")
            }
            // A scan that is still writing restored tokens must finish first.
            .disabled(isScanning)
        }
        .navigationTitle("Backup")
        // Don't leave the 12 words sitting in view/state once the user navigates
        // away or the app backgrounds — the reveal is a deliberate, momentary act.
        .onDisappear { hideSeed() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { hideSeed() }
        }
        .sheet(isPresented: $showImportSheet) {
            ImportWalletView(stake: stake)
        }
        .alert(alertTitle, isPresented: $showAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(alertMessage)
        }
        .alert("Clear the balance on this device?", isPresented: $showClearConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Clear Balance", role: .destructive) {
                afterAuthentication("Authenticate to clear the wallet balance") {
                    await WalletSession.shared.clearBalance()
                }
            }
        } message: {
            Text("\(stake)\n\nThe tokens are deleted from this device. Your recovery phrase is kept, and Scan for Lost Funds can usually find them again at your mints.")
        }
        .alert("Reset this wallet?", isPresented: $showResetConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Delete Wallet", role: .destructive) {
                afterAuthentication("Authenticate to delete this wallet") {
                    await WalletSession.shared.resetWithNewSeed()
                }
            }
        } message: {
            Text("\(stake)\n\nReset deletes the recovery phrase, the tokens, the history and any deposit in progress from this device, and starts a new, empty wallet. Unless you have written down the 12 words, these funds cannot be recovered.")
        }
    }

    /// What a destructive action puts at risk, in plain numbers.
    private var stake: String {
        var lines = ["This wallet holds \(wallet.totalBalance) sats."]
        let deposits = wallet.openDeposits.count
        if deposits > 0 {
            lines.append(deposits == 1 ? "1 deposit is still in progress." : "\(deposits) deposits are still in progress.")
        }
        let unshared = wallet.outgoingTokens.map(\.amount).reduce(0, +)
        if unshared > 0 {
            lines.append("An unshared token holds another \(unshared) sats.")
        }
        return lines.joined(separator: " ")
    }

    /// Run `action` only once the device owner has authenticated.
    private func afterAuthentication(_ reason: String, _ action: @escaping @MainActor () async -> Void) {
        Task {
            guard await DeviceAuth.confirm(reason: reason) else { return }
            await action()
        }
    }

    private func revealSeed() {
        // The seed is total wallet control: require the device owner before
        // showing it. Without this, anyone holding the unlocked phone reads the
        // 12 words in two taps.
        afterAuthentication("Authenticate to reveal your recovery phrase") {
            loadAndShowSeed()
        }
    }

    private func hideSeed() {
        isRevealed = false
        words = []
    }

    private func loadAndShowSeed() {
        // (try? is safe here: a keychain error just means nothing is revealed.)
        if let phrase = (try? SeedManager.shared.retrieveFromKeychain()) ?? nil {
            self.words = phrase
            withAnimation {
                isRevealed = true
            }
        }
    }
    
    private func startScan() {
        isScanning = true
        Task {
            do {
                // The library scans every known mint (registry + mints holding
                // proofs) plus the optional user-entered URL, with per-mint
                // failure isolation. This view only renders the outcomes.
                let outcomes = try await wallet.scanAllMints(extraMintString: customMintURL)
                let total = outcomes.compactMap(\.restored).reduce(0, +)
                let lines = outcomes.map { o in
                    let label = o.mint.host ?? o.mint.absoluteString
                    if let count = o.restored {
                        return "\(label): \(count) restored"
                    }
                    return "\(label): scan failed (\(o.errorDescription ?? "unknown error"))"
                }
                let failed = outcomes.filter { $0.restored == nil }.count
                alertTitle = failed == 0 ? "Scan Complete" : (failed == outcomes.count ? "Scan Failed" : "Scan Incomplete")
                alertMessage = "Restored \(total) token(s) across \(outcomes.count) mint(s).\n\n" + lines.joined(separator: "\n")
            } catch {
                alertTitle = "Scan Failed"
                alertMessage = error.localizedDescription
            }
            showAlert = true
            isScanning = false
        }
    }
}
