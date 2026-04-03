import SwiftUI

/// Compact card tile used in the dashboard carousel.
struct CardSummaryView: View {

    let card: CreditCard
    let spend: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(card.cardName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "creditcard.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("xxxx \(card.last4Digits)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Text(formatDecimal(spend))
                .font(.title3.weight(.bold))

            Text("Cycle: \(card.billingDate)th")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 160, height: 120)
        .background(
            LinearGradient(
                colors: [Color(hex: "16213e"), Color(hex: "0f3460")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .foregroundStyle(.white)
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter.string(from: value as NSDecimalNumber) ?? "$0.00"
    }
}
