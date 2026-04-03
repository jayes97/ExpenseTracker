import CoreData
import Foundation

/// Tracks which Gmail message IDs have already been processed
/// to prevent duplicate transactions across sync runs.
final class ProcessedMessageTracker {

    static let shared = ProcessedMessageTracker()
    private let stack: CoreDataStack

    init(stack: CoreDataStack = .shared) {
        self.stack = stack
    }

    // MARK: - Mark Processed

    func markProcessed(messageIDs: [String]) async throws {
        guard !messageIDs.isEmpty else { return }
        let ctx = stack.newBackgroundContext()

        try await ctx.perform {
            for id in messageIDs {
                let entity = ProcessedMessageEntity(context: ctx)
                entity.messageID   = id
                entity.processedAt = Date()
            }
            try ctx.save()
        }
    }

    // MARK: - Filter Unprocessed

    /// Returns only the message IDs from `ids` that have NOT been processed yet.
    func filterUnprocessed(from ids: [String]) async throws -> [String] {
        guard !ids.isEmpty else { return [] }
        let ctx = stack.newBackgroundContext()

        return try await ctx.perform {
            let request = NSFetchRequest<ProcessedMessageEntity>(
                entityName: "ProcessedMessageEntity"
            )
            request.predicate = NSPredicate(format: "messageID IN %@", ids)
            request.propertiesToFetch = ["messageID"]

            let existing = try ctx.fetch(request).compactMap { $0.messageID }
            let existingSet = Set(existing)
            return ids.filter { !existingSet.contains($0) }
        }
    }

    func hasProcessed(messageID: String) async -> Bool {
        let ctx = stack.newBackgroundContext()
        return await ctx.perform {
            let request = NSFetchRequest<ProcessedMessageEntity>(
                entityName: "ProcessedMessageEntity"
            )
            request.predicate = NSPredicate(format: "messageID == %@", messageID)
            request.fetchLimit = 1
            return (try? ctx.fetch(request).count) ?? 0 > 0
        }
    }

    // MARK: - Unmark (used when a card is deleted so emails can be re-synced)

    func unmarkProcessed(messageIDs: [String]) async throws {
        guard !messageIDs.isEmpty else { return }
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSFetchRequest<ProcessedMessageEntity>(
                entityName: "ProcessedMessageEntity"
            )
            request.predicate = NSPredicate(format: "messageID IN %@", messageIDs)
            let entities = try ctx.fetch(request)
            entities.forEach { ctx.delete($0) }
            if !entities.isEmpty { try ctx.save() }
        }
    }

    func deleteAll() async throws {
        let ctx = stack.newBackgroundContext()
        try await ctx.perform {
            let request = NSBatchDeleteRequest(
                fetchRequest: NSFetchRequest(entityName: "ProcessedMessageEntity")
            )
            try ctx.execute(request)
            try ctx.save()
        }
    }

    // MARK: - Cleanup (optional: prune records older than N days)

    func pruneRecords(olderThan days: Int = 90) async throws {
        let ctx = stack.newBackgroundContext()
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date())!

        try await ctx.perform {
            let request = NSFetchRequest<ProcessedMessageEntity>(
                entityName: "ProcessedMessageEntity"
            )
            request.predicate = NSPredicate(format: "processedAt < %@", cutoff as NSDate)
            let old = try ctx.fetch(request)
            old.forEach { ctx.delete($0) }
            if ctx.hasChanges { try ctx.save() }
        }
    }
}
