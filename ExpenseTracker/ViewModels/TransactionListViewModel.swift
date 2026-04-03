import Combine
import Foundation

@MainActor
final class TransactionListViewModel: ObservableObject {

    @Published var transactions: [Transaction] = []
    @Published var isLoading = false
    @Published var searchText = ""
    @Published var selectedCategory: TransactionCategory?
    @Published var errorMessage: String?

    private let repository = TransactionRepository.shared
    private var allTransactions: [Transaction] = []

    var filteredTransactions: [Transaction] {
        var result = allTransactions

        if let category = selectedCategory {
            result = result.filter { $0.category == category }
        }

        if !searchText.isEmpty {
            let lower = searchText.lowercased()
            result = result.filter {
                $0.merchant.lowercased().contains(lower)
                || $0.bank.lowercased().contains(lower)
                || $0.category.rawValue.lowercased().contains(lower)
            }
        }

        return result
    }

    var groupedByDate: [(String, [Transaction])] {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium

        var groups: [(String, [Transaction])] = []
        var currentKey = ""
        var currentGroup: [Transaction] = []

        for tx in filteredTransactions {
            let key = formatter.string(from: tx.date)
            if key != currentKey {
                if !currentGroup.isEmpty {
                    groups.append((currentKey, currentGroup))
                }
                currentKey = key
                currentGroup = [tx]
            } else {
                currentGroup.append(tx)
            }
        }
        if !currentGroup.isEmpty {
            groups.append((currentKey, currentGroup))
        }
        return groups
    }

    func loadAll() async {
        isLoading = true
        do {
            allTransactions = try await repository.fetchAll()
            transactions = allTransactions
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func delete(transaction: Transaction) async {
        do {
            try await repository.delete(transactionID: transaction.id)
            allTransactions.removeAll { $0.id == transaction.id }
            transactions = allTransactions
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
