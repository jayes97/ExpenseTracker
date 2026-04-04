import Charts
import SwiftUI

/// Donut chart showing spend distribution across categories.
/// Uses Swift Charts (iOS 16+) — all data is local.
struct CategoryChartView: View {

    let spendByCategory: [(TransactionCategory, Decimal)]

    private var chartData: [(category: String, amount: Double, emoji: String)] {
        spendByCategory.prefix(6).map { cat, amount in
            (category: cat.rawValue, amount: NSDecimalNumber(decimal: amount).doubleValue, emoji: cat.emoji)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spending by Category")
                .font(.headline)

            if chartData.isEmpty {
                Text("No data for selected period")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            } else {
                HStack(alignment: .center, spacing: 24) {
                    // Donut Chart
                    Chart(chartData, id: \.category) { item in
                        SectorMark(
                            angle: .value("Amount", item.amount),
                            innerRadius: .ratio(0.55),
                            angularInset: 2
                        )
                        .foregroundStyle(by: .value("Category", item.category))
                        .cornerRadius(4)
                    }
                    .id(chartData.map { "\($0.category):\($0.amount)" }.joined())
                    .frame(width: 140, height: 140)
                    .chartLegend(.hidden)

                    // Legend
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(chartData, id: \.category) { item in
                            HStack(spacing: 6) {
                                Text(item.emoji)
                                    .font(.caption)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.category)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Text(formatAmount(item.amount))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .background(.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16))
    }

    private func formatAmount(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? "₹\(Int(value))"
    }
}

// MARK: - Color extension for background

extension ShapeStyle where Self == Color {
    static var secondarySystemBackground: Color {
        Color(UIColor.secondarySystemBackground)
    }
}
