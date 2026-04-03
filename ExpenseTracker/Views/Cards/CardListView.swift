import SwiftUI

struct CardListView: View {

    @StateObject private var viewModel = CardViewModel()
    @State private var showAddCard = false

    var body: some View {
        List {
            if viewModel.cards.isEmpty {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "creditcard")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No Cards Added")
                            .font(.headline)
                        Text("Add a credit card to track per-card spending and billing cycles.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            }

            ForEach(viewModel.cards) { card in
                NavigationLink {
                    CardDetailView(card: card, viewModel: viewModel)
                } label: {
                    cardRow(card)
                }
            }
            .onDelete { indexSet in
                for index in indexSet {
                    let card = viewModel.cards[index]
                    Task { await viewModel.deleteCard(card) }
                }
            }
        }
        .navigationTitle("Credit Cards")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddCard = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddCard) {
            AddCardView(viewModel: viewModel)
        }
        .task {
            await viewModel.loadCards()
        }
    }

    private func cardRow(_ card: CreditCard) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(card.cardName)
                    .font(.headline)
                Text("xxxx \(card.last4Digits)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                let spend = viewModel.cardSpends[card.id] ?? .zero
                Text(formatDecimal(spend))
                    .font(.subheadline.weight(.semibold))
                Text("Cycle: \(card.billingDate)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter.string(from: value as NSDecimalNumber) ?? "$0.00"
    }
}
