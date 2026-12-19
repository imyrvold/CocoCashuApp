import SwiftUI
import CocoCashuCore

/// Shown instead of the wallet when it cannot be opened safely. The wallet does
/// not guess: it never starts with a fresh seed or an empty store because the
/// real one could not be read.
struct WalletLoadErrorView: View {
    let error: Error
    let retry: () -> Void

    @State private var confirmSetAside = false
    @State private var setAsideError: String?

    private var damagedFile: URL? { (error as? WalletStorageError)?.file }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                Text("The wallet could not be opened")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)

                Text(error.localizedDescription)
                    .font(.callout)
                    .multilineTextAlignment(.center)

                Text("Nothing has been changed or deleted. If the phone was locked or just restarted, unlock it and try again.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("Try Again", action: retry)
                    .buttonStyle(.borderedProminent)

                if let damagedFile {
                    Divider().padding(.vertical, 8)

                    Text(explanation(for: damagedFile))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Set the Damaged File Aside…", role: .destructive) {
                        confirmSetAside = true
                    }
                    .buttonStyle(.bordered)

                    if let setAsideError {
                        Text(setAsideError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 480)
        }
        .confirmationDialog(
            "Set the damaged file aside?",
            isPresented: $confirmSetAside,
            titleVisibility: .visible
        ) {
            Button("Set Aside and Continue", role: .destructive) { setAside() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Only do this if Try Again keeps failing. The file is renamed and kept, not deleted.")
        }
    }

    private func explanation(for file: URL) -> String {
        switch file.lastPathComponent {
        case CashuBootstrap.storage.depositsURL.lastPathComponent:
            return "If this keeps failing, the file can be set aside so the wallet opens without it. Your balance is not affected, but Lightning deposits that were still in progress will be forgotten. An invoice you already paid and have not received would then need help from the mint."
        case CashuBootstrap.storage.outgoingTokensURL.lastPathComponent:
            return "If this keeps failing, the file can be set aside so the wallet opens without it. Your balance is not affected. The file holds tokens you created and had not yet marked as shared; the wallet would no longer show them, though the renamed file still contains them."
        default:
            return "If this keeps failing, the file can be set aside so the wallet opens without it. The wallet then rebuilds your balance by scanning your mints with your seed phrase. That needs a network connection and finds funds at mints the wallet already knows."
        }
    }

    private func setAside() {
        guard let damagedFile else { return }
        do {
            try CashuBootstrap.setAsideDamagedFile(damagedFile)
            setAsideError = nil
            retry()
        } catch {
            setAsideError = "The file could not be moved: \(error.localizedDescription)"
        }
    }
}
