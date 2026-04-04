import BackgroundTasks
import Foundation
import UIKit

/// Registers and handles BGAppRefreshTask for periodic Gmail sync.
/// Runs entirely on-device with no external data egress.
final class BackgroundSyncManager {

    static let shared = BackgroundSyncManager()
    private init() {}

    static let taskIdentifier = "com.expensetracker.gmailsync"

    // MARK: - Registration (call from AppDelegate or @main)

    func registerBackgroundTask() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.taskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let self, let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self.handleBackgroundSync(task: refreshTask)
        }
    }

    // MARK: - Scheduling

    func scheduleNextSync() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)   // earliest 15 min

        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // BGTaskScheduler can fail in simulators; safe to ignore in production
            print("[BackgroundSync] Schedule failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Handle Task

    private func handleBackgroundSync(task: BGAppRefreshTask) {
        // Schedule the next run before doing work (in case app is killed mid-task)
        scheduleNextSync()

        let syncTask = Task {
            do {
                try await SyncEngine.shared.sync()
                task.setTaskCompleted(success: true)
            } catch {
                print("[BackgroundSync] Sync error: \(error.localizedDescription)")
                task.setTaskCompleted(success: false)
            }
        }

        // Cancel work if OS reclaims time budget
        task.expirationHandler = {
            syncTask.cancel()
        }
    }

    // MARK: - Foreground Sync Trigger

    func syncNow() async throws {
        try await SyncEngine.shared.sync()
    }
}

// MARK: - SyncEngine

/// Orchestrates the full Gmail → Parse → Store pipeline.
/// Supports both per-card sync (with date ranges) and general sender-based sync.
actor SyncEngine {

    static let shared = SyncEngine()

    private var isSyncing = false

    func sync() async throws {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        // 1. Per-card sync (date-range based)
        try await syncCards()

        // 2. General sender sync (existing flow — catches non-card transactions)
        //    ProcessedMessageTracker deduplicates any overlap.
        try await syncGeneralSenders()

        // 3. Cleanup
        try await ProcessedMessageTracker.shared.pruneRecords(olderThan: 90)

        await notifyUI()
    }

    /// Syncs a single card immediately (used after card onboarding).
    func syncSingleCard(_ card: CreditCard) async throws {
        try await performCardSync(card)
        await notifyUI()
    }

    // MARK: - Per-Card Sync

    private func syncCards() async throws {
        let cards = try await CreditCardRepository.shared.fetchAll()
        guard !cards.isEmpty else { return }

        // Group cards by sender to minimize API calls
        let grouped = Dictionary(grouping: cards, by: \.senderEmail)

        for (senderEmail, senderCards) in grouped {
            try Task.checkCancellation()
            try await syncCardGroup(senderEmail: senderEmail, cards: senderCards)
        }
    }

    private func syncCardGroup(senderEmail: String, cards: [CreditCard]) async throws {
        let now = Date()

        // Compute the broadest date range across all cards sharing this sender
        var earliestStart = now
        for card in cards {
            let startDate: Date
            if let lastSynced = card.lastSyncedDate {
                startDate = lastSynced
            } else {
                startDate = BillingCycleCalculator.initialSyncStartDate(
                    billingDate: card.billingDate,
                    referenceDate: now
                )
            }
            if startDate < earliestStart {
                earliestStart = startDate
            }
        }

        // Collect all unique sender addresses for this group (primary + additional),
        // preserving order so the primary sender is always first.
        var seenSenders = Set<String>()
        var allSenders: [String] = []
        for email in ([senderEmail] + cards.flatMap { $0.additionalSenderEmails }) {
            if seenSenders.insert(email).inserted { allSenders.append(email) }
        }

        let query = GmailAPIClient.buildCardSyncQuery(
            senderEmails: allSenders,
            after: earliestStart,
            before: now
        )

        // Paginate through messages
        var pageToken: String? = nil
        var allIDs: [String] = []
        repeat {
            let list = try await GmailAPIClient.shared.listMessageIDs(
                query: query, pageToken: pageToken
            )
            allIDs.append(contentsOf: list.messages?.map { $0.id } ?? [])
            pageToken = list.nextPageToken
        } while pageToken != nil

        // Filter already-processed and fetch
        let unprocessedIDs = try await ProcessedMessageTracker.shared.filterUnprocessed(from: allIDs)

        if !unprocessedIDs.isEmpty {
            let messages = try await GmailAPIClient.shared.fetchMessages(ids: unprocessedIDs)
            let capturedMessages = messages
            var transactions = await Task.detached {
                EmailParser.parseAll(messages: capturedMessages)
            }.value

            // Match each transaction to a card by last4 digits
            transactions = transactions.map { tx in
                guard let maskedCard = tx.maskedCard else { return tx }
                if let matchedCard = cards.first(where: { maskedCard.hasSuffix($0.last4Digits) }) {
                    return Transaction(
                        id: tx.id,
                        gmailMessageID: tx.gmailMessageID,
                        amount: tx.amount,
                        currency: tx.currency,
                        merchant: tx.merchant,
                        date: tx.date,
                        type: tx.type,
                        category: tx.category,
                        maskedCard: tx.maskedCard,
                        bank: matchedCard.cardName,
                        notes: tx.notes,
                        cardID: matchedCard.id,
                        createdAt: tx.createdAt
                    )
                }
                return tx
            }

            try await TransactionRepository.shared.save(transactions)
            try await ProcessedMessageTracker.shared.markProcessed(messageIDs: unprocessedIDs)
        }

        // Update lastSyncedDate for each card in the group
        for card in cards {
            try await CreditCardRepository.shared.updateLastSyncedDate(cardID: card.id, date: now)
        }
    }

    private func performCardSync(_ card: CreditCard) async throws {
        try await syncCardGroup(senderEmail: card.senderEmail, cards: [card])
    }

    // MARK: - General Sender Sync (existing flow)

    private func syncGeneralSenders() async throws {
        var pageToken: String? = nil
        var allNewIDs: [String] = []

        repeat {
            let list = try await GmailAPIClient.shared.listTransactionMessageIDs(pageToken: pageToken)
            let ids = list.messages?.map { $0.id } ?? []
            allNewIDs.append(contentsOf: ids)
            pageToken = list.nextPageToken
        } while pageToken != nil

        guard !allNewIDs.isEmpty else { return }

        let unprocessedIDs = try await ProcessedMessageTracker.shared.filterUnprocessed(from: allNewIDs)
        guard !unprocessedIDs.isEmpty else { return }

        let messages = try await GmailAPIClient.shared.fetchMessages(ids: unprocessedIDs)
        let capturedMessages = messages
        let transactions = await Task.detached {
            EmailParser.parseAll(messages: capturedMessages)
        }.value

        try await TransactionRepository.shared.save(transactions)
        try await ProcessedMessageTracker.shared.markProcessed(messageIDs: unprocessedIDs)
    }

    // MARK: - UI Notification

    @MainActor
    private func notifyUI() {
        NotificationCenter.default.post(name: .transactionsSynced, object: nil)
    }
}

// MARK: - Notification Name

extension Notification.Name {
    static let transactionsSynced  = Notification.Name("com.expensetracker.transactionsSynced")
    static let transactionDeleted  = Notification.Name("com.expensetracker.transactionDeleted")
}
