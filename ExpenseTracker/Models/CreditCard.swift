import Foundation

/// Represents a registered credit card for per-card billing cycle tracking.
/// Uniqueness: composite (last4Digits, senderEmail) — same sender can have multiple cards.
struct CreditCard: Identifiable, Equatable, Codable {

    let id: UUID
    let cardName: String                        // e.g. "Live+", "Amazon Pay"
    let last4Digits: String                     // e.g. "5108" (String — leading zeros matter)
    let senderEmail: String                     // primary sender, e.g. "alerts@icicibank.com"
    let additionalSenderEmails: [String]        // secondary senders (e.g. auto-pay address)
    let billingDate: Int                        // day of month (1–31)
    var lastSyncedDate: Date?                   // nil until first sync completes
    let createdAt: Date

    /// All sender addresses that should route transactions to this card.
    var allSenderEmails: [String] {
        [senderEmail] + additionalSenderEmails
    }

    init(
        id: UUID = UUID(),
        cardName: String,
        last4Digits: String,
        senderEmail: String,
        additionalSenderEmails: [String] = [],
        billingDate: Int,
        lastSyncedDate: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.cardName = cardName
        self.last4Digits = last4Digits
        self.senderEmail = senderEmail
        self.additionalSenderEmails = additionalSenderEmails
        self.billingDate = billingDate
        self.lastSyncedDate = lastSyncedDate
        self.createdAt = createdAt
    }
}
