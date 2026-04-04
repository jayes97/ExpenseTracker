import SwiftUI

struct DashboardView: View {

    @StateObject private var viewModel = DashboardViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {

                    // MARK: Period Picker
                    periodPicker

                    // MARK: Total Spend Card
                    totalSpendCard

                    // MARK: Cards Carousel
                    if !viewModel.cards.isEmpty {
                        cardsSection
                    }

                    // MARK: Category Chart
                    CategoryChartView(spendByCategory: viewModel.spendByCategory)
                        .padding(.horizontal)

                    // MARK: Recent Transactions
                    recentTransactionsSection
                }
                .padding(.vertical)
            }
            .navigationTitle("Dashboard")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    syncButton
                }
            }
            .refreshable {
                await viewModel.syncNow()
            }
            .overlay {
                if viewModel.isLoading {
                    ProgressView("Loading…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .alert("Sync Error", isPresented: .constant(viewModel.errorMessage != nil)) {
                Button("OK") { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .task {
            viewModel.observeSyncNotifications()
            await viewModel.loadAll()
        }
        .onChange(of: viewModel.selectedPeriod) {
            // Cards are already loaded; only re-fetch transactions for the new period
            Task { await viewModel.loadTransactions() }
        }
    }

    // MARK: - Sub-Views

    private var periodPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DashboardViewModel.Period.allCases, id: \.self) { period in
                    Button(period.rawValue) {
                        viewModel.selectedPeriod = period
                    }
                    .buttonStyle(PeriodButtonStyle(isSelected: viewModel.selectedPeriod == period))
                }
            }
            .padding(.horizontal)
        }
    }

    private var totalSpendCard: some View {
        VStack(spacing: 8) {
            Text("Total Spend")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text(formatDecimal(viewModel.totalSpend))
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)

            Text(viewModel.selectedPeriod.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            LinearGradient(
                colors: [Color(hex: "0f3460"), Color(hex: "16213e")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .foregroundStyle(.white)
        .padding(.horizontal)
    }

    private var recentTransactionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Transactions")
                    .font(.headline)
                Spacer()
                NavigationLink("See all") {
                    TransactionListView()
                }
                .font(.subheadline)
            }
            .padding(.horizontal)

            if viewModel.recentTransactions.isEmpty {
                Text("No transactions yet. Tap ↻ to sync.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.recentTransactions) { tx in
                        NavigationLink {
                            TransactionDetailView(transaction: tx)
                        } label: {
                            TransactionRowView(transaction: tx)
                                .padding(.horizontal)
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.leading, 74)
                    }
                }
                .background(.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal)
            }
        }
    }

    private var cardsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cards")
                    .font(.headline)
                Spacer()
                NavigationLink("Manage") {
                    CardListView()
                }
                .font(.subheadline)
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(viewModel.cards) { card in
                        NavigationLink {
                            CardDetailView(
                                card: card,
                                viewModel: CardViewModel()
                            )
                        } label: {
                            CardSummaryView(
                                card: card,
                                spend: viewModel.cardSpends[card.id] ?? .zero
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var syncButton: some View {
        Button {
            Task { await viewModel.syncNow() }
        } label: {
            if viewModel.isSyncing {
                ProgressView()
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .disabled(viewModel.isSyncing)
    }

    private func formatDecimal(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        return formatter.string(from: value as NSDecimalNumber) ?? "₹0.00"
    }
}

// MARK: - Period Button Style

struct PeriodButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                isSelected ? Color(hex: "0f3460") : Color(UIColor.tertiarySystemBackground),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? .white : .primary)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
