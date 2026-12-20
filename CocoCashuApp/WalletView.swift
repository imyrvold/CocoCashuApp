// WalletView.swift
import SwiftUI
import Observation
import CocoCashuUI
import CocoCashuCore

struct WalletView: View {
    @Bindable var wallet: ObservableWallet
    
    // The Lightning deposit whose invoice is on screen. The deposit itself lives
    // on disk in the library (wallet.manager.deposits); this is only "which one
    // is being shown", so closing the sheet or the app never loses a paid invoice.
    @State private var activeDeposit: Deposit? = nil
    @State private var depositToDiscard: Deposit? = nil
    @Environment(\.scenePhase) private var scenePhase

    // Minting State
    @State private var showMintSheet = false
    @State private var mintAmountString = "100"
    @State private var isRequestingQuote = false
    @State private var mintError: String? = nil

    // Payment tracking state
    @State private var isCheckingDeposit = false
    @State private var paymentStatus: String? = nil
    @State private var paymentStatusIsError = false

    /// The mint Lightning deposits go to (chosen on the Mints screen).
    private var activeMint: URL { WalletSession.shared.depositMint }

    // Ecash State
    @State private var showSendSheet = false
    @State private var showReceiveSheet = false
    // A created token that could not be written to disk. Normally nil: tokens
    // are saved by the library and read back through `wallet.outgoingTokens`.
    @State private var unsavedToken: String? = nil
    @State private var tokenInput = ""
    @State private var ecashError: String? = nil
    @State private var isProcessingEcash = false
    // Send gets its OWN amount state — reusing mintAmountString pre-filled the
    // send sheet with the last Mint amount, one tap away from an irreversible
    // over-sized bearer token.
    @State private var sendAmountString = ""
    @State private var showDiscardTokenConfirm = false
    @State private var showTokenScanner = false
    @State private var showRequestCreator = false
    // A scanned or pasted NUT-18 payment request waiting for the user to approve
    // it. Paying is never automatic: a request is someone asking for money.
    @State private var pendingRequest: PaymentRequest?
    /// A pasted or scanned token from a mint the wallet has not used, waiting
    /// for the user to accept or decline it.
    @State private var unfamiliarMintToken: MintCoordinator.TokenSummary?
    // nil = automatic (largest-balance mint covering the amount); otherwise the
    // chosen mint's URL string, to send from a specific mint.
    @State private var selectedMintURL: String?
    // BC-UR animated-QR reassembly for the receive scanner (Cashu app shows
    // large tokens as multi-frame fountain-coded QR streams).
    @State private var urDecoder = URDecoder()
    @State private var urProgress: Double?
#if os(iOS)
    @State private var nfc = NFCService()
    /// What the last write to an NFC card did, shown under the token.
    @State private var nfcNote: String?
#endif
    
    @State private var showingMelt = false
    @State private var showBackup = false
    
    /// The saved token still waiting to be handed over, if any. It survives the
    /// sheet being closed and the app being closed.
    private var outstandingToken: OutgoingToken? { wallet.outgoingTokens.first }

    /// What the Send sheet shows instead of the amount form. While this is set no
    /// new token can be created, so one token is dealt with at a time.
    private var tokenToShare: String? { outstandingToken?.token ?? unsavedToken }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                
                // MARK: - Balance Card
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: .blue.opacity(0.3), radius: 10, y: 5)
                    
                    VStack(spacing: 8) {
                        Text("Total Balance")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                            .textCase(.uppercase)

                        // Sum across ALL mints — receiving a token from another
                        // mint (e.g. Minibits) stores its proofs under that mint,
                        // and showing only the default mint made those funds
                        // invisible even though they were safely received.
                        let amount = Text("\(wallet.totalBalance)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        let unit = Text(" sats")
                            .font(.title2)
                            .foregroundStyle(.white.opacity(0.9))
                        Text("\(amount)\(unit)")
                            .privacySensitive()

                        // Per-mint breakdown, always: ecash is a claim on one
                        // particular mint, so it should be clear which.
                        let breakdown = wallet.mintBalances
                        if !breakdown.isEmpty {
                            VStack(spacing: 2) {
                                ForEach(breakdown) { entry in
                                    Text("\(entry.host): \(entry.balance) sats")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.8))
                                }
                            }
                            .privacySensitive()
                        }
                    }
                    .padding(.vertical, 30)
                }
                .frame(height: 160)
                .padding(.horizontal)
                
                // MARK: - Action Buttons
                HStack(spacing: 20) {
                    ActionButton(icon: "plus", label: "Mint", color: .blue) {
                        showMintSheet = true
                    }
                    .sheet(isPresented: $showMintSheet) { mintInputSheet }
                    
                    ActionButton(icon: "paperplane", label: "Send", color: .orange) {
                        showSendSheet = true // Re-use or make new sheet
                    }
                    .sheet(isPresented: $showSendSheet) { sendEcashSheet }
                    
                    ActionButton(icon: "arrow.down.doc", label: "Receive", color: .green) {
                        showReceiveSheet = true
                    }
                    .sheet(isPresented: $showReceiveSheet, onDismiss: { pendingRequest = nil }) { receiveEcashSheet }
                    
                    ActionButton(icon: "bolt.fill", label: "Pay", color: .purple) {
                        showingMelt = true
                    }
                    .sheet(isPresented: $showingMelt) {
                        MeltView(wallet: wallet)
                    }
                }
                .padding(.horizontal)
                
                // MARK: - Token not yet handed over
                if tokenToShare != nil {
                    Button {
                        showSendSheet = true
                    } label: {
                        HStack {
                            Image(systemName: "paperplane.circle.fill")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading) {
                                Text(outstandingToken.map { "Unshared token: \($0.amount) sats" } ?? "Unshared token")
                                    .font(.body.weight(.medium))
                                Text("Tap to show it, mark it as shared, or take it back")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }

                // MARK: - Deposits in progress
                if !wallet.openDeposits.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Deposits in progress")
                            .font(.headline)
                            .padding(.horizontal)
                        ForEach(wallet.openDeposits) { deposit in
                            HStack {
                                Button {
                                    paymentStatus = nil
                                    paymentStatusIsError = false
                                    activeDeposit = deposit
                                } label: {
                                    HStack {
                                        Image(systemName: deposit.status == .paid ? "hourglass" : "qrcode")
                                        VStack(alignment: .leading) {
                                            Text("\(deposit.amount) sats")
                                                .font(.body.weight(.medium))
                                            Text(deposit.status == .paid ? "Paid — collecting tokens" : "Waiting for payment")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Deposit of \(deposit.amount) sats, \(deposit.status == .paid ? "paid, collecting tokens" : "waiting for payment")")

                                // Only an unpaid invoice can be discarded.
                                if deposit.status == .awaitingPayment {
                                    Button {
                                        depositToDiscard = deposit
                                    } label: {
                                        Image(systemName: "xmark.circle")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Discard invoice")
                                }
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 4)
                        }
                    }
                }

                // MARK: - Transaction History
                VStack(alignment: .leading) {
                    Text("History")
                        .font(.headline)
                        .padding(.horizontal)
                    
                    if wallet.transactions.isEmpty {
                        ContentUnavailableView("No Transactions", systemImage: "clock", description: Text("Your recent activity will appear here."))
                    } else {
                        List {
                            ForEach(wallet.transactions) { tx in
                                TransactionRow(tx: tx)
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showBackup = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .navigationDestination(isPresented: $showBackup) {
                BackupView(wallet: wallet)
            }
        }
        // Invoice sheet for the deposit being shown.
        .sheet(item: $activeDeposit) { deposit in
            paymentSheet(for: deposit)
        }
        .confirmationDialog(
            "Discard this invoice?",
            isPresented: Binding(get: { depositToDiscard != nil }, set: { if !$0 { depositToDiscard = nil } }),
            titleVisibility: .visible,
            presenting: depositToDiscard
        ) { deposit in
            Button("Discard Invoice", role: .destructive) { discard(deposit) }
            Button("Keep", role: .cancel) { }
        } message: { deposit in
            Text("Only discard an invoice you have NOT paid. If you paid these \(deposit.amount) sats, keep it — the wallet needs it to collect them.")
        }
        // Coming back from a Lightning wallet: claim anything that was paid
        // while this app was in the background.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                // Settle anything whose outcome was unknown (a send or payment
                // interrupted mid-flight), then collect paid deposits.
                await wallet.manager.reconcileAllPending()
                await wallet.manager.deposits.resumeAll()
            }
        }
    }
    
    // MARK: - Helper Views
    
    private var mintInputSheet: some View {
        VStack(spacing: 20) {
            Text("Mint Tokens").font(.headline)
            Text("Enter the amount you want to receive.")
                .foregroundStyle(.secondary)
            Text("Deposit to \(activeMint.host ?? activeMint.absoluteString)")
                .font(.caption)
                .foregroundStyle(.secondary)
            
            TextField("Amount", text: $mintAmountString)
#if os(iOS)
                .keyboardType(.numberPad)
#endif
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 150)
            
            if let err = mintError {
                Text(err).foregroundStyle(.red).font(.caption)
            }
            
            if isRequestingQuote {
                ProgressView("Requesting Invoice…")
            } else {
                HStack {
                    Button("Cancel") { showMintSheet = false }
                        .buttonStyle(.bordered)
                    Button("Get Invoice") {
                        startMintingProcess()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(Self.positiveAmount(mintAmountString) == nil)
                }
            }
        }
        .padding()
        .frame(minWidth: 300, minHeight: 200)
#if os(iOS)
        .presentationDetents([.height(280)])
#endif
    }
    
    private func paymentSheet(for deposit: Deposit) -> some View {
        VStack(spacing: 16) {
            Text("Deposit \(deposit.amount) sats")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            InvoiceSheet(invoice: deposit.invoice)

            if let status = paymentStatus {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(paymentStatusIsError ? .red : .secondary)
                    .multilineTextAlignment(.center)
            }

            HStack {
                if isCheckingDeposit { ProgressView().controlSize(.small) }
                Spacer()
                Button("I’ve paid – Check now") {
                    Task { _ = await checkDeposit(deposit) }
                }
                .disabled(isCheckingDeposit)
            }
            .padding(.horizontal)

            Text("You can close this sheet or the app. The invoice is saved, and the tokens are collected as soon as the payment is seen.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(minWidth: 360)
        // Polls for as long as THIS deposit's sheet is on screen, and is cancelled
        // with it. There is no deadline: a slow payment is still collected, here
        // or at the next launch / return to the foreground.
        .task(id: deposit.quoteId) {
            await pollDeposit(deposit)
        }
    }
    
    // MARK: - Logic
    
    private func startMintingProcess() {
        guard let amount = Self.positiveAmount(mintAmountString) else { return }
        isRequestingQuote = true
        mintError = nil
        
        Task {
            do {
                // The library saves the deposit to disk BEFORE returning the
                // invoice; if it cannot be saved this throws and no invoice is
                // shown.
                let deposit = try await wallet.manager.deposits.create(amount: amount, mint: activeMint)
                await MainActor.run {
                    self.isRequestingQuote = false
                    self.showMintSheet = false
                    self.paymentStatus = "Waiting for payment…"
                    self.paymentStatusIsError = false
                    self.activeDeposit = deposit
                }
            } catch {
                await MainActor.run {
                    self.isRequestingQuote = false
                    self.mintError = error.localizedDescription
                }
            }
        }
    }

    /// Check the deposit every few seconds until it reaches an end state or the
    /// sheet goes away (which cancels this task).
    private func pollDeposit(_ deposit: Deposit) async {
        while !Task.isCancelled {
            if await checkDeposit(deposit) { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
    }

    /// One check. Returns true when there is nothing more to wait for. The
    /// library joins concurrent checks of the same deposit, so this racing the
    /// poll loop cannot mint twice.
    @MainActor
    @discardableResult
    private func checkDeposit(_ deposit: Deposit) async -> Bool {
        isCheckingDeposit = true
        defer { isCheckingDeposit = false }

        let result: Result<DepositOutcome, Error>
        do {
            result = .success(try await wallet.manager.deposits.checkAndMint(quoteId: deposit.quoteId))
        } catch {
            result = .failure(error)
        }
        // The sheet may now be showing a different deposit, or none.
        guard activeDeposit?.quoteId == deposit.quoteId else { return true }

        switch result {
        case .success(.awaitingPayment):
            paymentStatus = "Waiting for payment…"
            paymentStatusIsError = false
            return false
        case .success(.completed(let amount)):
            paymentStatus = "Received \(amount) sats."
            paymentStatusIsError = false
            activeDeposit = nil
            return true
        case .success(.expired):
            paymentStatus = "This invoice expired without being paid."
            paymentStatusIsError = true
            return true
        case .success(.issuedElsewhere):
            paymentStatus = "The mint has already issued the tokens for this invoice, but not to this device. Use Scan for Lost Funds in settings to find them."
            paymentStatusIsError = true
            return true
        case .failure(let error):
            // Not an end state: the deposit is saved and the next check resumes it.
            paymentStatus = "\(error.localizedDescription)\nThe invoice is saved; still trying."
            paymentStatusIsError = true
            return false
        }
    }

    private func discard(_ deposit: Deposit) {
        Task {
            do {
                try await wallet.manager.deposits.discard(quoteId: deposit.quoteId)
            } catch {
                // Refused (for instance it turned out to be paid): show the
                // deposit with the reason instead of failing silently.
                await MainActor.run {
                    paymentStatus = error.localizedDescription
                    paymentStatusIsError = true
                    activeDeposit = deposit
                }
            }
        }
    }
    
    /// The whole number of sats in an amount field, or nil for anything that is
    /// not a positive whole number ("0", "-5", "1.5", "abc", empty).
    static func positiveAmount(_ text: String) -> Int64? {
        guard let amount = Int64(text.trimmingCharacters(in: .whitespaces)), amount > 0 else { return nil }
        return amount
    }

    /// A token or payment request as typed, pasted or scanned, without the
    /// surrounding space and the `cashu:` / `web+cashu://` link prefix some
    /// wallets put in front.
    static func withoutCashuScheme(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["web+cashu://", "cashu://", "cashu:"] where value.lowercased().hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
            break
        }
        return value
    }

    // Balance math and per-mint breakdown live in ObservableWallet
    // (wallet.totalBalance / wallet.mintBalances); this view only renders them.
    
    private var sendEcashSheet: some View {
        // Scrollable: on the Mac a sheet is no taller than its window, and the
        // token view (QR, token text, buttons) is taller than a small window —
        // without this the Copy and Done buttons were cut off and unreachable.
        ScrollView {
        VStack(spacing: 20) {
            Text("Send Ecash").font(.headline)
            
            if let token = tokenToShare {
                // Result State
                Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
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

                Text(token)
                    .font(.caption2)
                    .monospaced()
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(8)
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(8)
                    .privacySensitive()

#if os(iOS)
                if NFCService.isAvailable {
                    Button {
                        writeTokenToCard(token)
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
#if os(macOS)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(token, forType: .string)
#else
                    // The token is live money until the recipient claims it. Expire
                    // it from the pasteboard after 5 minutes so it can't be scooped
                    // up later by another app. (Not .localOnly — pasting on another
                    // of the user's own devices via Universal Clipboard is a
                    // legitimate way to share a token.)
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": token]],
                        options: [.expirationDate: Date().addingTimeInterval(300)]
                    )
#endif
                }
                .buttonStyle(.borderedProminent)
                
                if isProcessingEcash { ProgressView() }
                if let err = ecashError {
                    Text(err).foregroundStyle(.red).font(.caption).multilineTextAlignment(.center)
                }

                Button("Done") {
                    // The token string is the ONLY handle on money already swapped
                    // away at the mint — never discard it silently.
                    showDiscardTokenConfirm = true
                }
                .disabled(isProcessingEcash)
                .confirmationDialog(
                    "Finished with this token?",
                    isPresented: $showDiscardTokenConfirm,
                    titleVisibility: .visible
                ) {
                    Button("I've Shared It", role: .destructive) {
                        forgetToken(token)
                    }
                    Button("Take It Back Into My Wallet") {
                        takeBackToken(token)
                    }
                    Button("Keep for Later", role: .cancel) {
                        showSendSheet = false
                    }
                } message: {
                    Text("The token stays saved in the wallet until you mark it as shared or take it back. Only mark it as shared once the recipient has it: after that the wallet no longer keeps a copy.")
                }
            } else {
                // Input State
                Text("Enter amount to convert to token.")
                    .foregroundStyle(.secondary)

                TextField("Amount", text: $sendAmountString)
#if os(iOS)
                    .keyboardType(.numberPad)
#endif
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 150)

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

                if isProcessingEcash { ProgressView() }
                if let err = ecashError {
                    Text(err).foregroundStyle(.red).font(.caption)
                }

                Button("Create Token") {
                    createToken()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isProcessingEcash || Self.positiveAmount(sendAmountString) == nil)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 300, minHeight: 300)
#if os(iOS)
        .presentationDetents(tokenToShare == nil ? [.height(300)] : [.large])
#endif
    }

    /// Shown in place of the receive form when what was scanned or pasted is a
    /// payment request. The user sees who gets what before anything is spent.
    private func paymentRequestConfirmation(_ request: PaymentRequest) -> some View {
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

            if isProcessingEcash { ProgressView() }
            if let err = ecashError {
                Text(err).foregroundStyle(.red).font(.caption).multilineTextAlignment(.center)
            }

            HStack {
                Button("Cancel") {
                    pendingRequest = nil
                    ecashError = nil
                }
                .buttonStyle(.bordered)
                .disabled(isProcessingEcash)

                if let amount = request.amount, amount > 0 {
                    Button("Pay \(amount) sats") {
                        payPaymentRequest(request)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isProcessingEcash)
                }
            }

            Text("Paying creates an ecash token for the requester. It cannot be taken back once they claim it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }

    @ViewBuilder
    private var receiveEcashSheet: some View {
        if let request = pendingRequest {
            paymentRequestConfirmation(request)
                .frame(minWidth: 300, minHeight: 300)
#if os(iOS)
                .presentationDetents([.height(400)])
#endif
        } else {
            receiveEcashForm
        }
    }

    private var receiveEcashForm: some View {
        VStack(spacing: 20) {
            Text("Receive Ecash").font(.headline)
            Text("Paste a Cashu token, or tap an NFC card.")
                .foregroundStyle(.secondary)

            TextEditor(text: $tokenInput)
                .frame(height: 100)
                .border(Color.gray.opacity(0.2))
                .padding(.horizontal)

            if isProcessingEcash { ProgressView() }
            if let err = ecashError {
                Text(err).foregroundStyle(.red).font(.caption)
            }

#if os(iOS)
            HStack {
                Button {
                    showTokenScanner = true
                } label: {
                    Label("Scan QR", systemImage: "qrcode.viewfinder")
                }
                .disabled(isProcessingEcash)

                if NFCService.isAvailable {
                    Spacer()
                    Button {
                        receiveViaNFC()
                    } label: {
                        Label("Receive via NFC", systemImage: "wave.3.right")
                    }
                    .disabled(isProcessingEcash)
                }
            }
#endif

            Button("Claim Token") {
                claimToken()
            }
            .buttonStyle(.borderedProminent)
            .disabled(tokenInput.isEmpty || isProcessingEcash)

            Button {
                showRequestCreator = true
            } label: {
                Label("Request Payment (QR)", systemImage: "arrow.down.circle")
            }
            .font(.footnote)
        }
        .padding()
        .frame(minWidth: 300, minHeight: 300)
        .alert("Token from a mint you have not used",
               isPresented: Binding(get: { unfamiliarMintToken != nil },
                                    set: { if !$0 { unfamiliarMintToken = nil } }),
               presenting: unfamiliarMintToken) { _ in
            Button("Receive") { claimToken(mintApproved: true) }
            Button("Cancel", role: .cancel) { }
        } message: { summary in
            Text("This token is for \(summary.amount) sats at \(summary.mint.host ?? summary.mint.absoluteString). Ecash is only worth something if its mint honours it, so receive it only if you trust this mint.")
        }
        .sheet(isPresented: $showRequestCreator) {
            RequestPaymentView(wallet: wallet)
        }
#if os(iOS)
        .presentationDetents([.height(400)])
        .sheet(isPresented: $showTokenScanner) {
            ZStack(alignment: .bottom) {
                QRScannerView(isPresenting: $showTokenScanner, foundCode: { _ in }) { scanned in
                    handleScannedFrame(scanned)
                }
                if let progress = urProgress {
                    // Animated (multi-part) QR in progress: keep the camera on it.
                    VStack(spacing: 6) {
                        ProgressView(value: progress)
                            .frame(maxWidth: 220)
                        Text("Animated QR — \(Int(progress * 100))% received. Keep the camera on it.")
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

#if os(iOS)
    /// One camera frame from the receive scanner. Returns true when scanning
    /// should stop (complete token/request captured).
    private func handleScannedFrame(_ scanned: String) -> Bool {
        let value = Self.withoutCashuScheme(scanned)

        if URDecoder.isUR(value) {
            // Multi-part animated QR: accumulate frames until the fountain
            // decoder completes. Bad/foreign frames are skipped, not fatal.
            do {
                try urDecoder.receivePart(value)
            } catch {
                return false
            }
            urProgress = urDecoder.progress
            guard let payload = urDecoder.result else { return false }
            guard let token = String(data: payload, encoding: .utf8), !token.isEmpty else {
                ecashError = "Animated QR decoded, but its contents aren't a Cashu token."
                return true
            }
            tokenInput = Self.withoutCashuScheme(token)
            claimToken()
            return true
        }

        // Static QR: token or creqA payment request, handled by claimToken.
        tokenInput = value
        claimToken()
        return true
    }
#endif
    
    private func createToken() {
        guard let amt = Self.positiveAmount(sendAmountString) else { return }
        
        isProcessingEcash = true
        ecashError = nil
        
        // Capture the picker choice before hopping to the background task. A
        // choice left over from an earlier send only counts while that mint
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
                    let balance = wallet.proofsByMint[chosen]?.filter { $0.state == .unspent }.map(\.amount).reduce(0, +) ?? 0
                    guard balance >= amt else {
                        throw NSError(domain: "Wallet", code: -1, userInfo: [NSLocalizedDescriptionKey: "That mint only holds \(balance) sats — not enough for \(amt)."])
                    }
                    mint = chosenURL
                } else {
                    do {
                        mint = try await wallet.manager.selectMint(covering: amt)
                    } catch {
                        throw NSError(domain: "Wallet", code: -1, userInfo: [NSLocalizedDescriptionKey: "No single mint holds enough balance for \(amt) sats. Tokens can only be created from one mint at a time."])
                    }
                }

                // 2. Create the token. `createToken` picks and reserves only the
                // proofs it needs from the repository (not from this view's cached
                // copy), and handles a refused or lost swap safely: refused or
                // unreachable releases the inputs, an unknown outcome parks them
                // for reconciliation. Emit V4 (cashuB) — compact for QR codes and
                // NFC cards; modern wallets read it.
                let token = try await wallet.manager.mintService.createToken(amount: amt, from: mint, tokenVersion: .v4)

                await showCreatedToken(token)
                await MainActor.run {
                    self.sendAmountString = ""
                    self.selectedMintURL = nil
                    self.isProcessingEcash = false
                }
            } catch {
                await MainActor.run {
                    self.ecashError = error.localizedDescription
                    self.isProcessingEcash = false
                }
            }
        }
    }
    
    /// Make a just-created token the one the Send sheet shows. The library has
    /// already saved it; if that save failed it is held in memory instead, so it
    /// is shown either way.
    private func showCreatedToken(_ token: String) async {
#if os(iOS)
        nfcNote = nil   // belongs to the previous token
#endif
        await wallet.refreshOutgoingTokens()
        if !wallet.outgoingTokens.contains(where: { $0.token == token }) {
            unsavedToken = token
        }
    }

    /// The user confirmed the token was handed over: stop keeping it.
    private func forgetToken(_ token: String) {
        Task {
            do {
                if let record = wallet.outgoingTokens.first(where: { $0.token == token }) {
                    try await wallet.manager.mintService.removeOutgoingToken(id: record.id)
                    await wallet.refreshOutgoingTokens()
                }
                if unsavedToken == token { unsavedToken = nil }
                ecashError = nil
                if tokenToShare == nil { showSendSheet = false }
            } catch {
                ecashError = "The token could not be removed: \(error.localizedDescription)"
            }
        }
    }

    /// Redeem our own token back into the wallet, for a token that was never
    /// handed over. The saved copy is only removed once the mint has answered.
    private func takeBackToken(_ token: String) {
        guard !isProcessingEcash else { return }
        isProcessingEcash = true
        ecashError = nil

        Task {
            let manager = wallet.manager
            let flow = MintCoordinator(manager: manager, api: RealMintAPI(baseURL: activeMint), blinding: manager.blinding)
            var message: String?
            do {
                try await flow.receive(token: token)
            } catch where error.mintErrorCode == 11001 {
                // Already redeemed: the saved copy is worth nothing any more.
                message = "The mint says this token has already been claimed, so it has been removed. If nobody else had it, run a restore scan from Settings to recover the funds."
            } catch {
                // Unknown outcome or refused for another reason: keep the token.
                ecashError = error.localizedDescription
                isProcessingEcash = false
                return
            }

            if let record = wallet.outgoingTokens.first(where: { $0.token == token }) {
                try? await manager.mintService.removeOutgoingToken(id: record.id)
                await wallet.refreshOutgoingTokens()
            }
            if unsavedToken == token { unsavedToken = nil }
            isProcessingEcash = false
            ecashError = message
            if message == nil, tokenToShare == nil { showSendSheet = false }
        }
    }

    /// `mintApproved`: the user has agreed to accept ecash from a mint this
    /// wallet has not used before.
    private func claimToken(mintApproved: Bool = false) {
        // Re-entrancy guard: the QR scanner and NFC callbacks call this directly
        // (bypassing the button's disabled state), so a rapid double-fire could
        // otherwise launch two claims of the same token — the second races the
        // first and fails with "already spent" once the first swap lands.
        guard !isProcessingEcash else { return }

        // A pasted `cashu:` link is the same thing as a scanned one.
        var cleanToken = Self.withoutCashuScheme(tokenInput)
        guard !cleanToken.isEmpty else { return }

        // Pasted UR strings: a single-part `ur:bytes/…` unwraps to the token
        // inside; one frame of an ANIMATED stream (`ur:bytes/N-M/…`) can never be
        // decoded alone — surface the "use Scan QR" guidance instead of a vague
        // invalid-token error.
        if URDecoder.isUR(cleanToken) {
            do {
                let payload = try URDecoder.decodeSinglePart(cleanToken)
                guard let inner = String(data: payload, encoding: .utf8), !inner.isEmpty else {
                    ecashError = "This UR doesn't contain a Cashu token."
                    return
                }
                cleanToken = Self.withoutCashuScheme(inner)
            } catch {
                ecashError = (error as? BCURError)?.errorDescription ?? error.localizedDescription
                return
            }
        }

        // A NUT-18 payment request (`creqA…`) is the OPPOSITE of a token: someone
        // is asking US to pay them. Fulfil it and present the resulting token for
        // the requester to claim — reusing the Send result QR view.
        if cleanToken.hasPrefix("creqA") {
            // Decode only. Nothing is paid until the user approves the amount on
            // the confirmation shown in place of this form.
            do {
                pendingRequest = try PaymentRequest.decode(cleanToken)
                ecashError = nil
                tokenInput = ""
            } catch {
                ecashError = "This payment request could not be read."
            }
            return
        }

        isProcessingEcash = true
        ecashError = nil

        Task {
            do {
                // 1. Init Coordinator
                // Note: We initialize with activeMint, but the receive(token:) method
                // extracts the *actual* Mint URL from the token string itself.
                let manager = wallet.manager
                let api = RealMintAPI(baseURL: activeMint)
                let flow = MintCoordinator(manager: manager, api: api, blinding: manager.blinding)

                // Ecash is a claim on the mint that issued it. A token from a
                // mint this wallet has never used is not swapped until the user
                // has seen which mint it is and agreed.
                if !mintApproved, let summary = try? flow.summary(ofToken: cleanToken),
                   !(await manager.hasUsedMint(summary.mint)) {
                    await MainActor.run {
                        self.isProcessingEcash = false
                        self.unfamiliarMintToken = summary
                    }
                    return
                }

                // 2. Call the new Receive Logic
                try await flow.receive(token: cleanToken)

                // 3. Success UI Update
                await MainActor.run {
                    self.isProcessingEcash = false
                    self.showReceiveSheet = false
                    self.tokenInput = ""
                    // Optional: Trigger a haptic feedback
#if os(iOS)
                    let generator = UINotificationFeedbackGenerator()
                    generator.notificationOccurred(.success)
#endif
                }
            } catch {
                await MainActor.run {
                    self.ecashError = error.localizedDescription
                    self.isProcessingEcash = false
                }
            }
        }
    }

    /// Pay a scanned/pasted NUT-18 payment request: decode it, create a token
    /// that satisfies it, and present that token (QR + copy) via the Send result
    /// view so the requester can claim it. This is the QR-based tap-to-pay path —
    /// the only one that works iPhone-to-iPhone.
    private func payPaymentRequest(_ request: PaymentRequest) {
        guard !isProcessingEcash else { return }
        // The Send result view holds one token. Creating another would replace
        // a token that may not have been handed over yet, and it lives only in
        // memory.
        guard tokenToShare == nil else {
            ecashError = "You still have a token that has not been marked as shared. Open Send, finish with that token, then pay this request."
            return
        }
        isProcessingEcash = true
        ecashError = nil

        Task {
            do {
                let token = try await wallet.manager.fulfillPaymentRequest(request, tokenVersion: .v4)
                await showCreatedToken(token)
                await MainActor.run {
                    self.isProcessingEcash = false
                    self.pendingRequest = nil
                    self.tokenInput = ""
                    // The Send result view now shows the fulfilling token (QR + copy).
                    self.showReceiveSheet = false
                    self.showSendSheet = true
                }
            } catch {
                await MainActor.run {
                    self.ecashError = error.localizedDescription
                    self.isProcessingEcash = false
                }
            }
        }
    }

#if os(iOS)
    /// Read a token from an NFC card (or an Android wallet acting as a tag) into
    /// the input field, then run the normal claim path.
    private func receiveViaNFC() {
        ecashError = nil
        nfc.readToken(
            onToken: { token in
                tokenInput = token
                claimToken()
            },
            onError: { message in
                ecashError = message
            }
        )
    }

    /// Write the created token onto a writable NFC card (an offline bearer card).
    private func writeTokenToCard(_ token: String) {
        ecashError = nil
        nfcNote = nil
        nfc.writeToken(
            token,
            onSuccess: {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
                nfcNote = "Written to the card and read back. The card now carries this token: mark it as shared once you have handed the card over."
            },
            onError: { message in
                ecashError = message
            }
        )
    }
#endif
}

// MARK: - Subviews & Structs

struct ActionButton: View {
    let icon: String
    let label: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack {
                Image(systemName: icon)
                    .font(.title2)
                    .frame(width: 50, height: 50)
                    .background(color.opacity(0.15))
                    .foregroundStyle(color)
                    .clipShape(Circle())
                Text(label)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct TransactionRow: View {
    let tx: CashuTransaction
    
    private var isIncoming: Bool {
        tx.type == .mint || tx.type == .receiveEcash
    }
    
    private var iconName: String {
        switch tx.type {
        case .mint:         return "arrow.down.left"
        case .melt:         return "arrow.up.right"
        case .sendEcash:    return "paperplane"
        case .receiveEcash: return "arrow.down.doc"
        }
    }
    
    private var iconColor: Color {
        switch tx.type {
        case .mint:         return .green
        case .melt:         return .purple
        case .sendEcash:    return .orange
        case .receiveEcash: return .green
        }
    }
    
    private var label: String {
        switch tx.type {
        case .mint:         return "Minted"
        case .melt:         return "Sent Lightning"
        case .sendEcash:    return "Sent Ecash"
        case .receiveEcash: return "Received Ecash"
        }
    }
    
    var body: some View {
        HStack {
            ZStack {
                Circle().fill(iconColor.opacity(0.1))
                    .frame(width: 40, height: 40)
                Image(systemName: iconName)
                    .foregroundStyle(iconColor)
            }
            
            VStack(alignment: .leading) {
                Text(label)
                    .font(.body.weight(.medium))
                Text(tx.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing) {
                Text((isIncoming ? "+" : "-") + "\(tx.amount)")
                    .font(.body.monospacedDigit().weight(.semibold))
                    .foregroundStyle(isIncoming ? .green : .primary)
                
                if tx.status == .failed {
                    Text("Failed").font(.caption).foregroundStyle(.red)
                } else if tx.status == .pending {
                    Text("Pending").font(.caption).foregroundStyle(.orange)
                } else if tx.fee > 0 {
                    Text("fee: \(tx.fee)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
