import CoreData
import Foundation

/// CRUD operations for CreditCard objects. Thread-safe via background contexts.
final class CreditCardRepository {

    static let shared = CreditCardRepository()
    private let stack: CoreDataStack

    init(stack: CoreDataStack = .shared) {
        self.stack = stack
    }

    // MARK: - Write

    func save(_ card: CreditCard) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let entity = CreditCardEntity(context: ctx)
            entity.id                     = card.id
            entity.cardName               = card.cardName
            entity.last4Digits            = card.last4Digits
            entity.senderEmail            = card.senderEmail
            entity.additionalSenderEmails = card.additionalSenderEmails.isEmpty
                ? nil
                : card.additionalSenderEmails.joined(separator: ",")
            entity.billingDate            = Int16(card.billingDate)
            entity.lastSyncedDate         = card.lastSyncedDate
            entity.createdAt              = card.createdAt
            try ctx.save()
        }
    }

    func updateAdditionalSenders(cardID: UUID, emails: [String]) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "id == %@", cardID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                entity.additionalSenderEmails = emails.isEmpty ? nil : emails.joined(separator: ",")
                try ctx.save()
            }
        }
    }

    func updateLastSyncedDate(cardID: UUID, date: Date) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "id == %@", cardID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                entity.lastSyncedDate = date
                try ctx.save()
            }
        }
    }

    // MARK: - Read

    /// Returns only active (non-soft-deleted) cards.
    func fetchAll() async throws -> [CreditCard] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "deletedAt == nil")
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
            return try ctx.fetch(request).compactMap { CreditCard(entity: $0) }
        }
    }

    func fetchCards(forSender senderEmail: String) async throws -> [CreditCard] {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "senderEmail == %@", senderEmail)
            return try ctx.fetch(request).compactMap { CreditCard(entity: $0) }
        }
    }

    /// Returns true only if an ACTIVE (non-deleted) card with the same key exists.
    func exists(last4: String, senderEmail: String) async throws -> Bool {
        let ctx = stack.newBackgroundContext()
        return try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(
                format: "last4Digits == %@ AND senderEmail == %@ AND deletedAt == nil",
                last4, senderEmail
            )
            request.fetchLimit = 1
            return try ctx.count(for: request) > 0
        }
    }

    // MARK: - Delete

    /// Soft-delete: marks the card as deleted without removing data.
    /// Transactions are preserved; the card vanishes from all active queries.
    func softDelete(cardID: UUID) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "id == %@", cardID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                entity.deletedAt = Date()
                try ctx.save()
            }
        }
    }

    /// Hard-delete: permanently removes the card record.
    /// Caller is responsible for cleaning up transactions and processed-message records first.
    func hardDelete(cardID: UUID) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(format: "id == %@", cardID as CVarArg)
            if let entity = try ctx.fetch(request).first {
                ctx.delete(entity)
                try ctx.save()
            }
        }
    }

    func deleteAll() async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSBatchDeleteRequest(
                fetchRequest: NSFetchRequest(entityName: "CreditCardEntity")
            )
            try ctx.execute(request)
            try ctx.save()
        }
    }

    /// Purges any soft-deleted card with the same (last4, senderEmail) key.
    /// Call this before re-adding a card that was previously soft-deleted,
    /// to satisfy the CoreData uniqueness constraint.
    func purgeDeleted(last4: String, senderEmail: String) async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<CreditCardEntity>(entityName: "CreditCardEntity")
            request.predicate = NSPredicate(
                format: "last4Digits == %@ AND senderEmail == %@ AND deletedAt != nil",
                last4, senderEmail
            )
            let entities = try ctx.fetch(request)
            entities.forEach { ctx.delete($0) }
            if !entities.isEmpty { try ctx.save() }
        }
    }

}

// MARK: - CreditCard + CoreData Mapping

private extension CreditCard {
    init?(entity: CreditCardEntity) {
        guard
            let id          = entity.id,
            let cardName    = entity.cardName,
            let last4Digits = entity.last4Digits,
            let senderEmail = entity.senderEmail,
            let createdAt   = entity.createdAt
        else { return nil }

        let additional = entity.additionalSenderEmails
            .flatMap { $0.split(separator: ",").map { String($0) } } ?? []

        self.init(
            id                    : id,
            cardName              : cardName,
            last4Digits           : last4Digits,
            senderEmail           : senderEmail,
            additionalSenderEmails: additional,
            billingDate           : Int(entity.billingDate),
            lastSyncedDate        : entity.lastSyncedDate,
            createdAt             : createdAt
        )
    }
}
