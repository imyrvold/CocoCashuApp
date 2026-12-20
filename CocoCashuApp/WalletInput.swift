import Foundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Tidying what the user types, pastes or scans, in one place for every screen.
enum WalletInput {
    /// The whole number of sats in an amount field, or nil for anything that is
    /// not a positive whole number ("0", "-5", "1.5", "abc", empty).
    static func positiveAmount(_ text: String) -> Int64? {
        guard let amount = Int64(text.trimmingCharacters(in: .whitespaces)), amount > 0 else { return nil }
        return amount
    }

    /// A token or payment request without the surrounding space and the
    /// `cashu:` / `web+cashu://` link prefix some wallets put in front.
    static func withoutCashuScheme(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["web+cashu://", "cashu://", "cashu:"] where value.lowercased().hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
            break
        }
        return value
    }

    /// One form for every way a Lightning invoice arrives: no surrounding
    /// space, no `lightning:` prefix (most wallets' QR codes carry it, this
    /// app's included), and lower case (QR codes are often upper case).
    static func invoice(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["lightning://", "lightning:"] where text.lowercased().hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        if text.lowercased().hasPrefix("ln") { text = text.lowercased() }
        return text
    }
}

/// The system clipboard, with the care a wallet needs.
enum Clipboard {
    /// Copy `text`. On iOS it leaves the clipboard again after `seconds`, and
    /// with `thisDeviceOnly` it stays off Universal Clipboard (for the recovery
    /// phrase). macOS has no expiry; the item is marked concealed there so
    /// clipboard-history tools skip it.
    static func copy(_ text: String, expiresAfter seconds: TimeInterval, thisDeviceOnly: Bool = false) {
        #if os(iOS)
        var options: [UIPasteboard.OptionsKey: Any] = [.expirationDate: Date().addingTimeInterval(seconds)]
        if thisDeviceOnly { options[.localOnly] = true }
        UIPasteboard.general.setItems([["public.utf8-plain-text": text]], options: options)
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        NSPasteboard.general.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        #endif
    }

    static func text() -> String? {
        #if os(iOS)
        return UIPasteboard.general.string
        #elseif os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #else
        return nil
        #endif
    }
}
