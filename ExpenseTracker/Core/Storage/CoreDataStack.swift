import CoreData
import Foundation

/// Sets up Core Data stack using an in-code NSManagedObjectModel
/// (no .xcdatamodeld file required — model is defined programmatically).
final class CoreDataStack {

    static let shared = CoreDataStack()

    /// Creates an in-memory store — use in unit tests only.
    static func makeInMemory() -> CoreDataStack { CoreDataStack(inMemory: true) }

    private init(inMemory: Bool = false) {
        container = NSPersistentContainer(
            name: "ExpenseTracker",
            managedObjectModel: CoreDataStack.makeModel()
        )
        if inMemory {
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        } else {
            let description = container.persistentStoreDescriptions.first
            description?.shouldMigrateStoreAutomatically = true
            description?.shouldInferMappingModelAutomatically = true
            if let url = description?.url {
                try? (url as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
            }
        }
        container.loadPersistentStores { _, error in
            if let error { fatalError("CoreData store failed to load: \(error)") }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
        // StoreTrump: persisted value wins on conflict — preserves user-edited categories
        // if the same email is accidentally re-ingested.
        container.viewContext.mergePolicy = NSMergeByPropertyStoreTrumpMergePolicy
    }

    let container: NSPersistentContainer

    var viewContext: NSManagedObjectContext { container.viewContext }

    func newBackgroundContext() -> NSManagedObjectContext {
        let ctx = container.newBackgroundContext()
        // StoreTrump: existing DB record wins — user-modified categories are never clobbered.
        ctx.mergePolicy = NSMergeByPropertyStoreTrumpMergePolicy
        return ctx
    }

    // MARK: - Model Definition

    private static func makeModel() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()

        // MARK: TransactionEntity
        let transactionEntity = NSEntityDescription()
        transactionEntity.name = "TransactionEntity"
        transactionEntity.managedObjectClassName = "TransactionEntity"

        func attr(_ name: String, _ type: NSAttributeType, optional: Bool = true) -> NSAttributeDescription {
            let a = NSAttributeDescription()
            a.name = name
            a.attributeType = type
            a.isOptional = optional
            return a
        }

        transactionEntity.properties = [
            attr("id",              .UUIDAttributeType,    optional: false),
            attr("gmailMessageID",  .stringAttributeType,  optional: false),
            attr("amount",          .decimalAttributeType, optional: false),
            attr("currency",        .stringAttributeType),
            attr("merchant",        .stringAttributeType),
            attr("date",            .dateAttributeType),
            attr("type",            .stringAttributeType),
            attr("category",        .stringAttributeType),
            attr("maskedCard",      .stringAttributeType),
            attr("bank",            .stringAttributeType),
            attr("notes",           .stringAttributeType),
            attr("cardID",          .UUIDAttributeType),
            attr("senderEmail",     .stringAttributeType),  // bank sender; used for card disambiguation
            attr("createdAt",       .dateAttributeType),
        ]

        // Unique constraint on gmailMessageID (prevents duplicates)
        transactionEntity.uniquenessConstraints = [["gmailMessageID"]]

        // MARK: ProcessedMessageEntity
        let processedEntity = NSEntityDescription()
        processedEntity.name = "ProcessedMessageEntity"
        processedEntity.managedObjectClassName = "ProcessedMessageEntity"

        processedEntity.properties = [
            attr("messageID",   .stringAttributeType, optional: false),
            attr("processedAt", .dateAttributeType,   optional: false),
        ]
        processedEntity.uniquenessConstraints = [["messageID"]]

        // MARK: CreditCardEntity
        let creditCardEntity = NSEntityDescription()
        creditCardEntity.name = "CreditCardEntity"
        creditCardEntity.managedObjectClassName = "CreditCardEntity"

        creditCardEntity.properties = [
            attr("id",                     .UUIDAttributeType,      optional: false),
            attr("cardName",               .stringAttributeType,    optional: false),
            attr("last4Digits",            .stringAttributeType,    optional: false),
            attr("senderEmail",            .stringAttributeType,    optional: false),
            attr("additionalSenderEmails", .stringAttributeType),   // comma-separated; nil = none
            attr("billingDate",            .integer16AttributeType, optional: false),
            attr("lastSyncedDate",         .dateAttributeType),
            attr("createdAt",              .dateAttributeType,      optional: false),
            attr("deletedAt",              .dateAttributeType),     // soft-delete timestamp; nil = active
        ]
        creditCardEntity.uniquenessConstraints = [["last4Digits", "senderEmail"]]

        model.entities = [transactionEntity, processedEntity, creditCardEntity]
        return model
    }
}

// MARK: - NSManagedObject Subclasses (dynamic)

@objc(TransactionEntity)
public class TransactionEntity: NSManagedObject {
    @NSManaged public var id: UUID?
    @NSManaged public var gmailMessageID: String?
    @NSManaged public var amount: NSDecimalNumber?
    @NSManaged public var currency: String?
    @NSManaged public var merchant: String?
    @NSManaged public var date: Date?
    @NSManaged public var type: String?
    @NSManaged public var category: String?
    @NSManaged public var maskedCard: String?
    @NSManaged public var bank: String?
    @NSManaged public var notes: String?
    @NSManaged public var cardID: UUID?
    @NSManaged public var senderEmail: String?
    @NSManaged public var createdAt: Date?
}

@objc(ProcessedMessageEntity)
public class ProcessedMessageEntity: NSManagedObject {
    @NSManaged public var messageID: String?
    @NSManaged public var processedAt: Date?
}

@objc(CreditCardEntity)
public class CreditCardEntity: NSManagedObject {
    @NSManaged public var id: UUID?
    @NSManaged public var cardName: String?
    @NSManaged public var last4Digits: String?
    @NSManaged public var senderEmail: String?
    @NSManaged public var additionalSenderEmails: String?  // comma-separated; nil = none
    @NSManaged public var billingDate: Int16
    @NSManaged public var lastSyncedDate: Date?
    @NSManaged public var createdAt: Date?
    @NSManaged public var deletedAt: Date?
}
