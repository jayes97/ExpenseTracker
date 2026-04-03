import Foundation

/// Immutable value type representing a single parsed card transaction.
/// Only structured fields are stored — raw email bodies are never persisted.
struct Transaction: Identifiable, Equatable, Codable {

    let id: UUID
    let gmailMessageID: String      // Used for deduplication
    let amount: Decimal
    let currency: String            // ISO 4217, e.g. "USD"
    let merchant: String
    let date: Date
    let type: TransactionType
    let category: TransactionCategory
    let maskedCard: String?         // e.g. "xxxx 1234"
    let bank: String
    let notes: String?              // Short extracted context (≤ 120 chars), never full body
    let cardID: UUID?               // Linked credit card (nil for unlinked transactions)
    let senderEmail: String?        // Lowercased From: header — used for card disambiguation
    let createdAt: Date

    init(
        id: UUID = UUID(),
        gmailMessageID: String,
        amount: Decimal,
        currency: String = "USD",
        merchant: String,
        date: Date,
        type: TransactionType,
        category: TransactionCategory,
        maskedCard: String? = nil,
        bank: String,
        notes: String? = nil,
        cardID: UUID? = nil,
        senderEmail: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.gmailMessageID = gmailMessageID
        self.amount = amount
        self.currency = currency
        self.merchant = merchant
        self.date = date
        self.type = type
        self.category = category
        self.maskedCard = maskedCard
        self.bank = bank
        self.notes = notes
        self.cardID = cardID
        self.senderEmail = senderEmail
        self.createdAt = createdAt
    }

    // MARK: - Formatted Helpers

    var formattedAmount: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: amount as NSDecimalNumber) ?? "\(currency) \(amount)"
    }

    var formattedDate: String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: date)
    }
}

// MARK: - Transaction Type

enum TransactionType: String, Codable, CaseIterable {
    case debit   = "Debit"
    case credit  = "Credit"
    case refund  = "Refund"
    case payment = "Payment"
    case unknown = "Unknown"

    var isExpense: Bool {
        self == .debit || self == .payment || self == .unknown
    }
}
