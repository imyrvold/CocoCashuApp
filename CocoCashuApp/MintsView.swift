import SwiftUI
import CocoCashuCore
import CocoCashuUI

/// The mints this wallet knows: what each holds, which one Lightning deposits
/// go to, and adding or removing one.
struct MintsView: View {
    let wallet: ObservableWallet

    @State private var mints: [URL] = []
    @State private var newMint = ""
    @State private var isAdding = false
    @State private var addError: String?
    @State private var removeError: String?

    private var session: WalletSession { WalletSession.shared }

    var body: some View {
        List {
            Section {
                ForEach(mints, id: \.absoluteString) { mint in
                    row(for: mint)
                }
                if let removeError {
                    Text(removeError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Your Mints")
            } footer: {
                Text("Lightning deposits go to the mint with the checkmark. Tap another mint to deposit there instead. A mint can be removed once it holds nothing of yours.")
            }

            Section {
                TextField("mint.example.com", text: $newMint)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .onSubmit(add)

                Button(action: add) {
                    HStack {
                        if isAdding { ProgressView().padding(.trailing, 4) }
                        Text(isAdding ? "Contacting the mint…" : "Add Mint")
                    }
                }
                .disabled(isAdding || newMint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let addError {
                    Text(addError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Add a Mint")
            } footer: {
                Text("A mint holds the bitcoin behind your ecash and can lose or keep it. Only add a mint you trust, and keep amounts small.")
            }
        }
        .navigationTitle("Mints")
        .task { await reload() }
    }

    private func row(for mint: URL) -> some View {
        let isDepositMint = MintSelection.key(mint) == MintSelection.key(session.depositMint)
        let balance = wallet.mintBalances.first { $0.url == mint.absoluteString }?.balance ?? 0
        return Button {
            session.depositMint = mint
            removeError = nil
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mint.host ?? mint.absoluteString)
                    Text(mint.absoluteString)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text("\(balance) sats")
                    .foregroundStyle(.secondary)
                    .privacySensitive()
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .opacity(isDepositMint ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mint.host ?? mint.absoluteString), \(balance) sats\(isDepositMint ? ", used for deposits" : "")")
        .accessibilityHint(isDepositMint ? "" : "Use this mint for deposits")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Remove", role: .destructive) { remove(mint) }
        }
        .contextMenu {
            Button("Remove Mint", role: .destructive) { remove(mint) }
        }
    }

    private func reload() async {
        mints = await wallet.manager.knownMints()
            .sorted { ($0.host ?? "") < ($1.host ?? "") }
    }

    private func add() {
        guard !isAdding else { return }
        isAdding = true
        addError = nil
        Task {
            do {
                // Stored only if it answers as a mint with a usable sat keyset.
                try await wallet.manager.addMint(newMint)
                newMint = ""
            } catch CashuError.mintRejected, CashuError.noResponse {
                // The server answered, but not as a mint (a web page, say).
                // Its reply is not worth showing.
                addError = "That address did not answer as a Cashu mint. Check the spelling."
            } catch {
                addError = error.localizedDescription
            }
            await reload()
            isAdding = false
        }
    }

    private func remove(_ mint: URL) {
        removeError = nil
        guard MintSelection.key(mint) != MintSelection.key(session.depositMint) else {
            removeError = "This is the mint for deposits. Choose another mint for deposits first."
            return
        }
        Task {
            do {
                try await wallet.manager.forgetMint(mint)
            } catch {
                removeError = error.localizedDescription
            }
            await reload()
        }
    }
}
