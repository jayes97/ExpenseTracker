import SwiftUI

struct CardDetailView: View {

    let card: CreditCard
    @ObservedObject var viewModel: CardViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var transactions: [Transaction] = []
    @State private var showDeleteConfirmation = false

    var body: some View {
        List {
            // MARK: Card Info
            Section("Card") {
                LabeledContent("Card Name", value: card.cardName)
                LabeledContent("Last 4 Digits", value: card.last4Digits)
                LabeledContent("Sender", value: card.senderEmail)
                LabeledContent("Billing Date", value: "\(card.billingDate) of each month")
            }

            // MARK: Billing Cycle
            Section("Current Billing Cycle") {
                let cycleStart = viewModel.currentCycleStart(for: card)
                let cycleEnd = viewModel.currentCycleEnd(for: card)
                LabeledContent("From", value: formatDate(cycleStart))
                LabeledContent("To", value: formatDate(cycleEnd))

                let spend = viewModel.cardSpends[card.id] ?? .zero
                LabeledContent("Cycle Spend") {
                    Text(formatDecimal(spend))
                        .font(.headline)
                        .foregroundStyle(spend > 0 ? .red : .secondary)
                }
            }

            // MARK: Sync
            Section("Sync") {
                if let lastSynced = card.lastSyncedDate {
                    LabeledContent("Last Synced", value: formatDateTime(lastSynced))
                } else {
                    LabeledContent("Last Synced", value: "Never")
                }

                Button {
                    Task { await viewModel.syncCard(card) }
                } label: {
                    if viewModel.isSyncing {
                        ProgressView()
                    } else {
                        Label("Sync Now", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(viewModel.isSyncing)
            }

            // MARK: Transactions
            Section("Transactions This Cycle") {
                if transactions.isEmpty {
                    Text("No transactions in this billing cycle.")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                } else {
                    ForEach(transactions) { tx in
                        NavigationLink {
                            TransactionDetailView(transaction: tx)
                        } label: {
                            TransactionRowView(transaction: tx)
                        }
                    }
                }
            }

            // MARK: Delete
            Section {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    HStack {
                        Spacer()
                        Label("Delete Card", systemImage: "trash")
                        Spacer()
                    }
                }
            }
        }
        .navigationTitle(card.cardName)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete Card?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteCard(card)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will remove \"\(card.cardName)\" and unlink its transactions. This cannot be undone.")
        }
        .task {
            await viewModel.loadCardSpends()
            transactions = await viewModel.currentCycleTransactions(for: card)
        }
    }

    private func formatDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }

    private func formatDateTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f.string(from: date)
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        return formatter.string(from: value as NSDecimalNumber) ?? "$0.00"
    }
}
