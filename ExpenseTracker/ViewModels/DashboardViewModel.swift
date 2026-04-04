import Combine
import Foundation
import SwiftUI

@MainActor
final class DashboardViewModel: ObservableObject {

    @Published var transactions: [Transaction] = []
    @Published var recentTransactions: [Transaction] = []
    @Published var spendByCategory: [(TransactionCategory, Decimal)] = []
    @Published var cards: [CreditCard] = []
    @Published var cardSpends: [UUID: Decimal] = [:]
    @Published var isLoading: Bool = false
    @Published var isSyncing: Bool = false
    @Published var errorMessage: String?
    @Published var selectedPeriod: Period = .thisCycle

    enum Period: String, CaseIterable {
        case today     = "Today"
        case thisCycle = "This Cycle"
    }

    private let repository = TransactionRepository.shared
    private let cardRepo   = CreditCardRepository.shared

    // MARK: - Computed

    var totalSpend: Decimal {
        switch selectedPeriod {
        case .today:
            // Sum today's expense transactions directly
            return transactions
                .filter { $0.type.isExpense }
                .reduce(.zero) { $0 + $1.amount }
        case .thisCycle:
            // Each card has its own billing date, so use per-card cycle totals
            // rather than a single date-range query (which would be wrong for mixed billing dates)
            return cardSpends.values.reduce(.zero, +)
        }
    }

    // MARK: - Load

    /// Load everything in the correct order: cards first (needed for cycle dates), then transactions.
    func loadAll() async {
        isLoading = true
        errorMessage = nil
        await loadCards()
        await loadTransactions()
        await loadRecentTransactions()
        isLoading = false
    }

    /// Always fetches the 5 most recent transactions that are linked to an added card.
    func loadRecentTransactions() async {
        do {
            let cardIDs = Set(cards.map { $0.id })
            let cardNames = Dictionary(cards.map { ($0.id, $0.cardName) }, uniquingKeysWith: { $1 })
            recentTransactions = try await repository
                .fetchAll(sortedBy: "date", ascending: false)
                .filter { tx in
                    guard let id = tx.cardID else { return false }
                    return cardIDs.contains(id)
                }
                .prefix(5)
                .map { tx in
                    guard let cardID = tx.cardID, let name = cardNames[cardID] else { return tx }
                    return Transaction(id: tx.id, gmailMessageID: tx.gmailMessageID, amount: tx.amount, currency: tx.currency, merchant: tx.merchant, date: tx.date, type: tx.type, category: tx.category, maskedCard: tx.maskedCard, bank: name, notes: tx.notes, cardID: tx.cardID, senderEmail: tx.senderEmail, createdAt: tx.createdAt)
                }
        } catch {
            // Non-critical — recent list just stays as-is
            print("[Dashboard] Failed to load recent transactions: \(error.localizedDescription)")
        }
    }

    func loadTransactions() async {
        let now      = Date()
        let calendar = Calendar.current
        let start: Date
        let end: Date = now

        switch selectedPeriod {
        case .today:
            start = calendar.startOfDay(for: now)

        case .thisCycle:
            guard !cards.isEmpty else {
                transactions = []
                spendByCategory = []
                return
            }
            // Use the earliest cycle start across all cards so the chart and
            // recent list reflect the full combined cycle window.
            start = cards
                .map { BillingCycleCalculator.currentCycleStart(billingDate: $0.billingDate, referenceDate: now) }
                .min() ?? now
        }

        do {
            let cardNames = Dictionary(cards.map { ($0.id, $0.cardName) }, uniquingKeysWith: { $1 })
            let raw = try await repository.fetchTransactions(from: start, to: end)
            transactions = raw.map { tx in
                guard let cardID = tx.cardID, let name = cardNames[cardID] else { return tx }
                return Transaction(id: tx.id, gmailMessageID: tx.gmailMessageID, amount: tx.amount, currency: tx.currency, merchant: tx.merchant, date: tx.date, type: tx.type, category: tx.category, maskedCard: tx.maskedCard, bank: name, notes: tx.notes, cardID: tx.cardID, senderEmail: tx.senderEmail, createdAt: tx.createdAt)
            }
            // Recompute category breakdown from the freshly fetched transactions
            var map: [TransactionCategory: Decimal] = [:]
            for tx in transactions where tx.type.isExpense {
                map[tx.category, default: .zero] += tx.amount
            }
            spendByCategory = map.sorted { $0.value > $1.value }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadCards() async {
        do {
            cards = try await cardRepo.fetchAll()
            let now = Date()
            var spends: [UUID: Decimal] = [:]
            for card in cards {
                let cycleStart = BillingCycleCalculator.currentCycleStart(
                    billingDate: card.billingDate, referenceDate: now
                )
                spends[card.id] = (try? await repository.totalSpend(
                    forCardID: card.id, from: cycleStart, to: now
                )) ?? .zero
            }
            cardSpends = spends
        } catch {
            print("[Dashboard] Failed to load cards: \(error.localizedDescription)")
        }
    }

    // MARK: - Sync

    func syncNow() async {
        guard !isSyncing else { return }
        isSyncing = true
        errorMessage = nil
        do {
            try await BackgroundSyncManager.shared.syncNow()
            await loadAll()
        } catch let error as GmailAPIError where error == .unauthorized {
            errorMessage = "Session expired — please sign in again."
        } catch {
            errorMessage = error.localizedDescription
        }
        isSyncing = false
    }

    // MARK: - Observe Background Sync

    func observeSyncNotifications() {
        NotificationCenter.default.addObserver(
            forName: .transactionsSynced,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.loadAll() }
        }
        NotificationCenter.default.addObserver(
            forName: .transactionDeleted,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.loadAll() }
        }
    }
}

// MARK: - GmailAPIError Equatable

extension GmailAPIError: Equatable {
    public static func == (lhs: GmailAPIError, rhs: GmailAPIError) -> Bool {
        lhs.localizedDescription == rhs.localizedDescription
    }
}
