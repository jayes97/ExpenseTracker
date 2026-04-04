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
            let raw = try await repository.fetchAll()
            let cards = try await CreditCardRepository.shared.fetchAll()
            let cardNames = Dictionary(cards.map { ($0.id, $0.cardName) }, uniquingKeysWith: { $1 })
            allTransactions = raw.map { tx in
                guard let cardID = tx.cardID, let name = cardNames[cardID] else { return tx }
                return Transaction(id: tx.id, gmailMessageID: tx.gmailMessageID, amount: tx.amount, currency: tx.currency, merchant: tx.merchant, date: tx.date, type: tx.type, category: tx.category, maskedCard: tx.maskedCard, bank: name, notes: tx.notes, cardID: tx.cardID, senderEmail: tx.senderEmail, createdAt: tx.createdAt)
            }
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
            NotificationCenter.default.post(name: .transactionDeleted, object: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
