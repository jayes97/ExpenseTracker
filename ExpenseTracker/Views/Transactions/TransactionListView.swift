import SwiftUI

struct TransactionListView: View {

    @StateObject private var viewModel = TransactionListViewModel()

    var body: some View {
        List {
            // MARK: Category Filter
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(nil, label: "All")
                    ForEach(TransactionCategory.allCases, id: \.self) { cat in
                        categoryChip(cat, label: "\(cat.emoji) \(cat.rawValue)")
                    }
                }
                .padding(.horizontal, 4)
            }
            .listRowInsets(.init())
            .listRowBackground(Color.clear)
            .padding(.vertical, 8)

            // MARK: Grouped Transaction Rows
            if viewModel.filteredTransactions.isEmpty && !viewModel.isLoading {
                ContentUnavailableView(
                    "No Transactions",
                    systemImage: "creditcard",
                    description: Text("Sync your Gmail to import transactions.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.groupedByDate, id: \.0) { date, transactions in
                    Section(date) {
                        ForEach(transactions) { tx in
                            NavigationLink {
                                TransactionDetailView(transaction: tx)
                            } label: {
                                TransactionRowView(transaction: tx)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    Task { await viewModel.delete(transaction: tx) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $viewModel.searchText, prompt: "Search merchant, bank…")
        .navigationTitle("Transactions")
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            }
        }
        .task { await viewModel.loadAll() }
    }

    private func categoryChip(_ category: TransactionCategory?, label: String) -> some View {
        Button(label) {
            viewModel.selectedCategory = viewModel.selectedCategory == category ? nil : category
        }
        .buttonStyle(PeriodButtonStyle(
            isSelected: viewModel.selectedCategory == category
        ))
        .font(.caption)
    }
}
