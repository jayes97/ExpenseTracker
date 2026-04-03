import SwiftUI

struct TransactionRowView: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 14) {
            // Category Icon
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(categoryColor.opacity(0.15))
                    .frame(width: 44, height: 44)
                Text(transaction.category.emoji)
                    .font(.title3)
            }

            // Merchant + Details
            VStack(alignment: .leading, spacing: 3) {
                Text(transaction.merchant)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(transaction.bank)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let card = transaction.maskedCard {
                        Text("·")
                            .foregroundStyle(.secondary)
                        Text(card)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            // Amount + Type
            VStack(alignment: .trailing, spacing: 3) {
                Text(transaction.formattedAmount)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(amountColor)

                Text(transaction.type.rawValue)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var categoryColor: Color {
        switch transaction.category {
        case .food, .groceries:   return .orange
        case .transport, .fuel:   return .blue
        case .shopping:           return .purple
        case .health:             return .red
        case .entertainment:      return .pink
        case .travel:             return .cyan
        case .utilities:          return .yellow
        case .subscriptions:      return .indigo
        case .education:          return .green
        case .finance:            return .teal
        default:                  return .gray
        }
    }

    private var amountColor: Color {
        switch transaction.type {
        case .credit, .refund: return .green
        default:               return .primary
        }
    }
}
