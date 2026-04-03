import Combine
import Foundation
import SwiftUI

@MainActor
final class DashboardViewModel: ObservableObject {

    @Published var transactions: [Transaction] = []
    @Published var cards: [CreditCard] = []
    @Published var cardSpends: [UUID: Decimal] = [:]
    @Published var isLoading: Bool = false
    @Published var isSyncing: Bool = false
    @Published var errorMessage: String?
    @Published var selectedPeriod: Period = .thisMonth

    enum Period: String, CaseIterable {
        case today      = "Today"
        case thisWeek   = "This Week"
        case thisMonth  = "This Month"
        case last3Months = "Last 3 Months"
        case allTime    = "All Time"

        var dateRange: (Date, Date) {
            let now = Date()
            let calendar = Calendar.current
            switch self {
            case .today:
                return (calendar.startOfDay(for: now), now)
            case .thisWeek:
                let start = calendar.date(
                    from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
                )!
                return (start, now)
            case .thisMonth:
                let comps = calendar.dateComponents([.year, .month], from: now)
                let start = calendar.date(from: comps)!
                return (start, now)
            case .last3Months:
                return (calendar.date(byAdding: .month, value: -3, to: now)!, now)
            case .allTime:
                return (Date.distantPast, now)
            }
        }
    }

    private let repository = TransactionRepository.shared
    private let cardRepo = CreditCardRepository.shared

    var totalSpend: Decimal {
        transactions
            .filter { $0.type.isExpense }
            .reduce(.zero) { $0 + $1.amount }
    }

    var spendByCategory: [(TransactionCategory, Decimal)] {
        var map: [TransactionCategory: Decimal] = [:]
        for tx in transactions where tx.type.isExpense {
            map[tx.category, default: .zero] += tx.amount
        }
        return map.sorted { $0.value > $1.value }
    }

    var recentTransactions: [Transaction] {
        Array(transactions.prefix(5))
    }

    // MARK: - Load

    func loadTransactions() async {
        isLoading = true
        errorMessage = nil
        do {
            let (start, end) = selectedPeriod.dateRange
            transactions = try await repository.fetchTransactions(from: start, to: end)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
            // Non-critical — cards section just won't show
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
            await loadTransactions()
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
            Task { await self?.loadTransactions() }
        }
    }
}

// MARK: - GmailAPIError Equatable

extension GmailAPIError: Equatable {
    public static func == (lhs: GmailAPIError, rhs: GmailAPIError) -> Bool {
        lhs.localizedDescription == rhs.localizedDescription
    }
}
