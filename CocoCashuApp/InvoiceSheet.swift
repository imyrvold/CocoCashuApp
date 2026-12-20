import SwiftUI
import CoreImage.CIFilterBuiltins

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct InvoiceSheet: View {
    let invoice: String
    @State private var copiedFormat: String? = nil
    
    var body: some View {
        VStack(spacing: 16) {
            Text("Pay this invoice")
                .font(.headline)
            
            let cleaned = WalletInput.invoice(invoice)
            
            let qrPayload = cleaned.isEmpty ? nil : "lightning:\(cleaned)"
            
            if let payload = qrPayload, let img = TokenQRView.qrImage(from: payload) {
                // SwiftUI Image wrapper that handles platform differences
                Image(platformImage: img)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .accessibilityLabel("QR code of the Lightning invoice")
            } else {
                Text("Invoice missing or invalid")
                    .foregroundStyle(.red)
            }
            
            // Scrollable text for the invoice string
            ScrollView {
                Text(cleaned)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .multilineTextAlignment(.center)
            }
            .frame(maxHeight: 100)
            
            // Copy Buttons
            HStack {
                CopyButton(label: "Copy bolt11", format: "bolt11", copiedFormat: $copiedFormat) {
                    copyToClipboard(cleaned)
                }
                
                CopyButton(label: "Copy lightning:", format: "lightning", copiedFormat: $copiedFormat) {
                    copyToClipboard("lightning:\(cleaned)")
                }
            }
            
            if copiedFormat != nil {
                Text("Invoice copied to clipboard")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: copiedFormat)
        .padding()
        // Limit frame size only on macOS to look like a dialog
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 420)
        #endif
    }
    
    /// Invoices only route payment TOWARD this wallet, but they still reveal
    /// activity, so they leave the clipboard again after five minutes.
    private func copyToClipboard(_ text: String) {
        Clipboard.copy(text, expiresAfter: 300)
    }
}

// MARK: - Copy Button with Feedback
private struct CopyButton: View {
    let label: String
    let format: String
    @Binding var copiedFormat: String?
    let action: () -> Void
    
    private var isCopied: Bool { copiedFormat == format }
    
    var body: some View {
        Button {
            action()
            copiedFormat = format
            #if os(iOS)
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
            #endif
            Task {
                try? await Task.sleep(for: .seconds(2))
                if copiedFormat == format {
                    copiedFormat = nil
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                Text(isCopied ? "Copied!" : label)
            }
        }
        .buttonStyle(.bordered)
        .tint(isCopied ? .green : nil)
    }
}

// 3. SwiftUI Image Extension for Cross-Platform Compatibility
extension Image {
    init(platformImage: PlatformImage) {
        #if os(iOS)
        self.init(uiImage: platformImage)
        #elseif os(macOS)
        self.init(nsImage: platformImage)
        #endif
    }
}

// 4. Type Alias Helper
#if os(iOS)
typealias PlatformImage = UIImage
#elseif os(macOS)
typealias PlatformImage = NSImage
#endif
