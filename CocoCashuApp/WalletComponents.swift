import SwiftUI
import CocoCashuCore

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
