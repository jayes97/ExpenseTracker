import Combine
import Foundation
import SwiftUI

@MainActor
final class CardViewModel: ObservableObject {

    @Published var cards: [CreditCard] = []
    @Published var cardSpends: [UUID: Decimal] = [:]
    @Published var isLoading = false
    @Published var isSyncing = false
    @Published var errorMessage: String?

    private let cardRepo = CreditCardRepository.shared
    private let txRepo = TransactionRepository.shared

    // MARK: - Load

    func loadCards() async {
        isLoading = true
        do {
            cards = try await cardRepo.fetchAll()
            await loadCardSpends()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func loadCardSpends() async {
        let now = Date()
        for card in cards {
            let cycleStart = BillingCycleCalculator.currentCycleStart(
                billingDate: card.billingDate, referenceDate: now
            )
            let spend = (try? await txRepo.totalSpend(
                forCardID: card.id, from: cycleStart, to: now
            )) ?? .zero
            cardSpends[card.id] = spend
        }
    }

    // MARK: - Add Card

    func addCard(
        cardName: String,
        last4Digits: String,
        senderEmail: String,
        billingDate: Int
    ) async throws {
        // Validate
        guard !cardName.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw CardError.emptyName
        }
        guard last4Digits.count == 4, last4Digits.allSatisfy(\.isNumber) else {
            throw CardError.invalidLast4
        }
        let trimmedEmail = senderEmail.trimmingCharacters(in: .whitespaces).lowercased()
        guard trimmedEmail.contains("@"), trimmedEmail.contains(".") else {
            throw CardError.invalidEmail
        }
        guard (1...31).contains(billingDate) else {
            throw CardError.invalidBillingDate
        }

        // Check uniqueness
        if try await cardRepo.exists(last4: last4Digits, senderEmail: trimmedEmail) {
            throw CardError.duplicate
        }

        let card = CreditCard(
            cardName: cardName.trimmingCharacters(in: .whitespaces),
            last4Digits: last4Digits,
            senderEmail: trimmedEmail,
            billingDate: billingDate
        )

        // Purge any lingering soft-deleted card with the same key so the
        // CoreData uniqueness constraint (last4, senderEmail) doesn't block the insert.
        try await cardRepo.purgeDeleted(last4: last4Digits, senderEmail: trimmedEmail)

        try await cardRepo.save(card)

        // Auto-add sender to SenderAddressStore if not already present
        if !SenderAddressStore.shared.senders.contains(trimmedEmail) {
            try? SenderAddressStore.shared.add(trimmedEmail)
        }

        // Backfill existing unlinked transactions using (senderEmail, last4) to avoid
        // cross-bank false matches (two banks can both issue cards ending in the same 4 digits).
        try await txRepo.backfillCardID(last4: last4Digits, senderEmail: trimmedEmail, cardID: card.id)

        // Trigger initial sync for this card
        isSyncing = true
        do {
            try await SyncEngine.shared.syncSingleCard(card)
        } catch {
            print("[CardVM] Initial sync failed: \(error.localizedDescription)")
        }
        isSyncing = false

        await loadCards()
    }

    // MARK: - Delete

    /// Soft delete: card disappears from the UI, but transactions are preserved on device.
    /// Re-adding the card later will re-sync emails from scratch.
    func deleteCard(_ card: CreditCard) async {
        do {
            // Unlink transactions so they become "orphaned" (no cardID) rather than deleted.
            // This preserves spending history even after the card is removed.
            try await txRepo.unlinkTransactions(forCardID: card.id)

            // Unmark processed messages so emails can be re-ingested if card is re-added.
            let messageIDs = try await txRepo.fetchGmailMessageIDs(forCardID: card.id)
            try await ProcessedMessageTracker.shared.unmarkProcessed(messageIDs: messageIDs)

            // Remove sender from SenderAddressStore only if no other active card uses it.
            let remainingCards = try await cardRepo.fetchCards(forSender: card.senderEmail)
            if remainingCards.allSatisfy({ $0.id == card.id }) {
                SenderAddressStore.shared.remove(card.senderEmail)
            }

            // Soft-delete: card is hidden from all active queries but data is retained.
            try await cardRepo.softDelete(cardID: card.id)

            await loadCards()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Hard delete: permanently removes the card AND its transactions from the device.
    /// Use this when the user explicitly wants all data wiped (e.g. "Remove & clear history").
    func permanentlyDeleteCard(_ card: CreditCard) async {
        do {
            // 1. Delete transactions + collect message IDs for tracker cleanup
            let messageIDs = try await txRepo.deleteTransactionsAndReturnMessageIDs(forCardID: card.id)

            // 2. Unmark so emails can be re-synced if card is re-added
            try await ProcessedMessageTracker.shared.unmarkProcessed(messageIDs: messageIDs)

            // 3. Remove sender from SenderAddressStore if no other active card shares it
            let remainingCards = try await cardRepo.fetchCards(forSender: card.senderEmail)
            if remainingCards.allSatisfy({ $0.id == card.id }) {
                SenderAddressStore.shared.remove(card.senderEmail)
            }

            // 4. Hard-delete the card record
            try await cardRepo.hardDelete(cardID: card.id)

            await loadCards()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Sync Single Card

    func syncCard(_ card: CreditCard) async {
        isSyncing = true
        do {
            try await SyncEngine.shared.syncSingleCard(card)
            await loadCards()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSyncing = false
    }

    // MARK: - Helpers

    func currentCycleStart(for card: CreditCard) -> Date {
        BillingCycleCalculator.currentCycleStart(billingDate: card.billingDate)
    }

    func currentCycleEnd(for card: CreditCard) -> Date {
        BillingCycleCalculator.currentCycleEnd(billingDate: card.billingDate)
    }

    func currentCycleTransactions(for card: CreditCard) async -> [Transaction] {
        let start = currentCycleStart(for: card)
        return (try? await txRepo.fetchTransactions(
            forCardID: card.id, from: start, to: Date()
        )) ?? []
    }
}

// MARK: - Errors

enum CardError: LocalizedError {
    case emptyName
    case invalidLast4
    case invalidEmail
    case invalidBillingDate
    case duplicate

    var errorDescription: String? {
        switch self {
        case .emptyName:          return "Card name cannot be empty."
        case .invalidLast4:       return "Last 4 digits must be exactly 4 numbers."
        case .invalidEmail:       return "Please enter a valid email address."
        case .invalidBillingDate: return "Billing date must be between 1 and 31."
        case .duplicate:          return "A card with these last 4 digits and sender already exists."
        }
    }
}
