// WalletView.swift
import SwiftUI
import Observation
import CocoCashuUI
import CocoCashuCore

/// The main screen: balance, the four actions, what is still in progress
/// (an unshared token, deposits), and the history. Each action is its own
/// sheet with its own state: `DepositAmountSheet` and `DepositInvoiceSheet`,
/// `SendSheet`, `ReceiveSheet`, `MeltView`.
struct WalletView: View {
    @Bindable var wallet: ObservableWallet
    @Environment(\.scenePhase) private var scenePhase

    @State private var showMintSheet = false
    @State private var showSendSheet = false
    @State private var showReceiveSheet = false
    @State private var showingMelt = false
    @State private var showBackup = false

    // The Lightning deposit whose invoice is on screen. The deposit itself lives
    // on disk in the library (wallet.manager.deposits); this is only "which one
    // is being shown", so closing the sheet or the app never loses a paid invoice.
    @State private var activeDeposit: Deposit?
    @State private var depositToDiscard: Deposit?
    /// Why a deposit could not be discarded, shown with its invoice.
    @State private var depositError: String?

    // A created token that could not be written to disk. Normally nil: tokens
    // are saved by the library and read back through `wallet.outgoingTokens`.
    @State private var unsavedToken: String?

    /// The mint Lightning deposits go to (chosen on the Mints screen).
    private var depositMint: URL { WalletSession.shared.depositMint }

    /// The saved token still waiting to be handed over, if any. It survives the
    /// sheet being closed and the app being closed.
    private var outstandingToken: OutgoingToken? { wallet.outgoingTokens.first }

    /// While this is set no new token can be created, so one token is dealt
    /// with at a time.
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
                    .sheet(isPresented: $showMintSheet) {
                        DepositAmountSheet(wallet: wallet, mint: depositMint) { deposit in
                            showMintSheet = false
                            depositError = nil
                            activeDeposit = deposit
                        }
                    }
                    
                    ActionButton(icon: "paperplane", label: "Send", color: .orange) {
                        showSendSheet = true
                    }
                    .sheet(isPresented: $showSendSheet) {
                        SendSheet(wallet: wallet, unsavedToken: $unsavedToken)
                    }
                    
                    ActionButton(icon: "arrow.down.doc", label: "Receive", color: .green) {
                        showReceiveSheet = true
                    }
                    .sheet(isPresented: $showReceiveSheet) {
                        ReceiveSheet(wallet: wallet, hasOutstandingToken: tokenToShare != nil) { token in
                            Task { await showPaidRequestToken(token) }
                        }
                    }
                    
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
                                    depositError = nil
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
                    .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(isPresented: $showBackup) {
                BackupView(wallet: wallet)
            }
        }
        // Invoice sheet for the deposit being shown.
        .sheet(item: $activeDeposit) { deposit in
            DepositInvoiceSheet(wallet: wallet, deposit: deposit, initialError: depositError) {
                if activeDeposit?.quoteId == deposit.quoteId { activeDeposit = nil }
            }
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

    // MARK: - Actions

    private func discard(_ deposit: Deposit) {
        Task {
            do {
                try await wallet.manager.deposits.discard(quoteId: deposit.quoteId)
            } catch {
                // Refused (for instance it turned out to be paid): show the
                // deposit with the reason instead of failing silently.
                depositError = error.localizedDescription
                activeDeposit = deposit
            }
        }
    }

    /// A payment request was paid from the Receive sheet: show the token that
    /// pays it in the Send sheet, for the requester to claim. The library has
    /// already saved it; if that save failed it is held in memory instead.
    private func showPaidRequestToken(_ token: String) async {
        await wallet.refreshOutgoingTokens()
        if !wallet.outgoingTokens.contains(where: { $0.token == token }) {
            unsavedToken = token
        }
        showReceiveSheet = false
        showSendSheet = true
    }
}
