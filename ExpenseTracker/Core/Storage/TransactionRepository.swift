import CoreData
import Foundation

/// CRUD operations for Transaction objects. Thread-safe via background contexts.
final class TransactionRepository {

    static let shared = TransactionRepository()
    private let stack: CoreDataStack

    init(stack: CoreDataStack = .shared) {
        self.stack = stack
    }

    // MARK: - Write

    func save(_ transactions: [Transaction]) async throws {
        guard !transactions.isEmpty else { return }
        let ctx = stack.newBackgroundContext()

        try await ctx.perform {
            for tx in transactions {
                let entity = TransactionEntity(context: ctx)
                entity.id             = tx.id
                entity.gmailMessageID = tx.gmailMessageID
                entity.amount         = tx.amount as NSDecimalNumber
                entity.currency       = tx.currency
                entity.merchant       = tx.merchant
                entity.date           = tx.date
                entity.type           = tx.type.rawValue
                entity.category       = tx.category.rawValue
                entity.maskedCard     = tx.maskedCard
                entity.bank           = tx.bank
                entity.notes          = tx.notes
                entity.cardID         = tx.cardID
                entity.senderEmail    = tx.senderEmail
                entity.createdAt      = tx.createdAt
            }
            // NSMergeByPropertyObjectTrumpMergePolicy handles unique constraint conflicts
            try ctx.save()
        }
    }

    // MARK: - Read

    func fetchAll(
        sortedBy keyPath: String = "date",
        ascending: Bool = false
    ) async throws -> [Transaction] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.sortDescriptors = [NSSortDescriptor(key: keyPath, ascending: ascending)]
            let entities = try ctx.fetch(request)
            return entities.compactMap { Transaction(entity: $0) }
        }
    }

    func fetchTransactions(
        from startDate: Date,
        to endDate: Date
    ) async throws -> [Transaction] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(
                format: "date >= %@ AND date <= %@",
                startDate as NSDate, endDate as NSDate
            )
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            return try ctx.fetch(request).compactMap { Transaction(entity: $0) }
        }
    }

    func fetchTransactions(forCategory category: TransactionCategory) async throws -> [Transaction] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "category == %@", category.rawValue)
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            return try ctx.fetch(request).compactMap { Transaction(entity: $0) }
        }
    }

    func totalSpend(from startDate: Date, to endDate: Date) async throws -> Decimal {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(
                format: "date >= %@ AND date <= %@ AND (type == %@ OR type == %@ OR type == %@)",
                startDate as NSDate, endDate as NSDate,
                TransactionType.debit.rawValue, TransactionType.payment.rawValue,
                TransactionType.unknown.rawValue
            )
            let entities = try ctx.fetch(request)
            return entities.reduce(Decimal.zero) { $0 + (($1.amount as Decimal?) ?? .zero) }
        }
    }

    // MARK: - Card-Specific Queries

    func fetchTransactions(
        forCardID cardID: UUID,
        from startDate: Date,
        to endDate: Date
    ) async throws -> [Transaction] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(
                format: "cardID == %@ AND date >= %@ AND date <= %@",
                cardID as CVarArg, startDate as NSDate, endDate as NSDate
            )
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            return try ctx.fetch(request).compactMap { Transaction(entity: $0) }
        }
    }

    func totalSpend(
        forCardID cardID: UUID,
        from startDate: Date,
        to endDate: Date
    ) async throws -> Decimal {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(
                format: "cardID == %@ AND date >= %@ AND date <= %@ AND (type == %@ OR type == %@ OR type == %@)",
                cardID as CVarArg, startDate as NSDate, endDate as NSDate,
                TransactionType.debit.rawValue, TransactionType.payment.rawValue,
                TransactionType.unknown.rawValue
            )
            let entities = try ctx.fetch(request)
            return entities.reduce(Decimal.zero) { $0 + (($1.amount as Decimal?) ?? .zero) }
        }
    }

    /// Retroactively links unlinked transactions to a newly added card.
    ///
    /// Matches on BOTH `senderEmail` AND `last4` to prevent cross-bank false positives
    /// (e.g. ICICI card 5008 must not absorb HDFC card 5008 transactions).
    /// All provided sender emails (primary + additional) are matched.
    /// Legacy transactions with nil `senderEmail` fall back to last4-only matching.
    func backfillCardID(last4: String, senderEmails: [String], cardID: UUID) async throws {
        guard !senderEmails.isEmpty else { return }
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            // Match transactions where maskedCard ends with last4 and cardID is unset,
            // and senderEmail is one of the known senders (or nil for legacy rows).
            let senderPredicates = senderEmails.map {
                NSPredicate(format: "senderEmail == %@", $0)
            }
            let anySender = NSCompoundPredicate(orPredicateWithSubpredicates: senderPredicates)
            let legacyNil  = NSPredicate(format: "senderEmail == nil")
            let senderMatch = NSCompoundPredicate(orPredicateWithSubpredicates: [anySender, legacyNil])

            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "maskedCard ENDSWITH %@", last4),
                NSPredicate(format: "cardID == nil"),
                senderMatch
            ])
            let entities = try ctx.fetch(request)
            for entity in entities { entity.cardID = cardID }
            if !entities.isEmpty { try ctx.save() }
        }
    }

    /// Convenience overload for a single sender (backwards-compatible).
    func backfillCardID(last4: String, senderEmail: String, cardID: UUID) async throws {
        try await backfillCardID(last4: last4, senderEmails: [senderEmail], cardID: cardID)
    }

    // MARK: - Update

    func updateCategory(transactionID: UUID, newCategory: TransactionCategory) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "id == %@", transactionID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                entity.category = newCategory.rawValue
                try ctx.save()
            }
        }
    }

    // MARK: - Delete

    func delete(transactionID: UUID) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "id == %@", transactionID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                ctx.delete(entity)
                try ctx.save()
            }
        }
    }

    /// Returns the Gmail message IDs of all transactions linked to a card.
    func fetchGmailMessageIDs(forCardID cardID: UUID) async throws -> [String] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "cardID == %@", cardID as CVarArg)
            request.propertiesToFetch = ["gmailMessageID"]
            return try ctx.fetch(request).compactMap { $0.gmailMessageID }
        }
    }

    /// Sets cardID to nil for all transactions belonging to a card (used for soft-delete flow).
    func unlinkTransactions(forCardID cardID: UUID) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "cardID == %@", cardID as CVarArg)
            let entities = try ctx.fetch(request)
            for entity in entities { entity.cardID = nil }
            if !entities.isEmpty { try ctx.save() }
        }
    }

    /// Deletes all transactions for a card and returns their Gmail message IDs
    /// so the caller can unmark them in ProcessedMessageTracker.
    func deleteTransactionsAndReturnMessageIDs(forCardID cardID: UUID) async throws -> [String] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<TransactionEntity>(entityName: "TransactionEntity")
            request.predicate = NSPredicate(format: "cardID == %@", cardID as CVarArg)
            let entities = try ctx.fetch(request)
            let messageIDs = entities.compactMap { $0.gmailMessageID }
            entities.forEach { ctx.delete($0) }
            if !entities.isEmpty { try ctx.save() }
            return messageIDs
        }
    }

    func deleteAll() async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSBatchDeleteRequest(
                fetchRequest: NSFetchRequest(entityName: "TransactionEntity")
            )
            try ctx.execute(request)
            try ctx.save()
        }
    }
}

// MARK: - Transaction + CoreData Mapping

private extension Transaction {
    init?(entity: TransactionEntity) {
        guard
            let id             = entity.id,
            let gmailMessageID = entity.gmailMessageID,
            let amount         = entity.amount as Decimal?,
            let merchant       = entity.merchant,
            let date           = entity.date,
            let typeRaw        = entity.type,
            let type           = TransactionType(rawValue: typeRaw),
            let categoryRaw    = entity.category,
            let category       = TransactionCategory(rawValue: categoryRaw),
            let bank           = entity.bank
        else { return nil }

        self.init(
            id            : id,
            gmailMessageID: gmailMessageID,
            amount        : amount,
            currency      : entity.currency ?? "INR",
            merchant      : merchant,
            date          : date,
            type          : type,
            category      : category,
            maskedCard    : entity.maskedCard,
            bank          : bank,
            notes         : entity.notes,
            cardID        : entity.cardID,
            senderEmail   : entity.senderEmail,
            createdAt     : entity.createdAt ?? Date()
        )
    }
}
