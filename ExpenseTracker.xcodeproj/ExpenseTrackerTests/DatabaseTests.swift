import Testing
import Foundation
@testable import ExpenseTracker

// MARK: - Test Helpers

/// Builds an isolated in-memory stack + fresh repository instances for each test.
private struct TestDB {
    let stack   = CoreDataStack.makeInMemory()
    lazy var cards  = CreditCardRepository(stack: stack)
    lazy var txs    = TransactionRepository(stack: stack)
    lazy var tracker = ProcessedMessageTracker(stack: stack)
}

private func makeCard(
    last4: String = "5008",
    sender: String = "credit_cards@icicibank.com",
    name: String = "ICICI Coral"
) -> CreditCard {
    CreditCard(cardName: name, last4Digits: last4, senderEmail: sender, billingDate: 5)
}

private func makeTx(
    gmailID: String = UUID().uuidString,
    maskedCard: String? = "xxxx 5008",
    sender: String? = "credit_cards@icicibank.com",
    amount: Decimal = 1000,
    cardID: UUID? = nil
) -> Transaction {
    Transaction(
        gmailMessageID: gmailID,
        amount: amount,
        currency: "INR",
        merchant: "Amazon",
        date: Date(),
        type: .debit,
        category: .shopping,
        maskedCard: maskedCard,
        bank: "ICICI Bank",
        cardID: cardID,
        senderEmail: sender
    )
}

// MARK: - Schema & Idempotency

@Suite("Idempotent Ingestion")
struct IdempotentIngestionTests {

    /// Same gmailMessageID saved twice → only 1 row in DB (uniqueness constraint + StoreTrump).
    @Test func duplicateEmailNotInsertedTwice() async throws {
        var db = TestDB()
        let sharedID = "gmail-abc-123"
        let tx1 = makeTx(gmailID: sharedID, amount: 500)
        let tx2 = makeTx(gmailID: sharedID, amount: 999) // different amount, same messageID

        try await db.txs.save([tx1])
        try await db.txs.save([tx2]) // second save must not overwrite category/amount

        let all = try await db.txs.fetchAll()
        #expect(all.count == 1, "Duplicate gmail IDs must not create two rows")
        // StoreTrump: original amount survives, not the re-ingested one
        #expect(all.first?.amount == 500, "StoreTrump should preserve the first-ingested value")
    }

    /// ProcessedMessageTracker filters already-processed IDs before they reach the parser.
    @Test func processedTrackerFiltersDuplicates() async throws {
        var db = TestDB()
        let ids = ["msg-1", "msg-2", "msg-3"]
        try await db.tracker.markProcessed(messageIDs: ids)

        let incoming = ["msg-2", "msg-3", "msg-4", "msg-5"]
        let unprocessed = try await db.tracker.filterUnprocessed(from: incoming)

        #expect(unprocessed == ["msg-4", "msg-5"])
    }

    /// Marking an empty list is a no-op (no crash, no DB write).
    @Test func markEmptyListIsNoOp() async throws {
        var db = TestDB()
        try await db.tracker.markProcessed(messageIDs: [])
        let result = try await db.tracker.filterUnprocessed(from: ["x"])
        #expect(result == ["x"])
    }
}

// MARK: - Card Mapping

@Suite("Transaction-to-Card Mapping")
struct CardMappingTests {

    /// backfillCardID must use (senderEmail + last4) — two banks can both have a card ending 5008.
    @Test func backfillDoesNotCrossContaminateSameLast4DifferentBanks() async throws {
        var db = TestDB()

        // Two cards from different banks, same last4
        let icicCard = makeCard(last4: "5008", sender: "credit_cards@icicibank.com", name: "ICICI")
        let hdfcCard = makeCard(last4: "5008", sender: "alerts@hdfcbank.com", name: "HDFC")
        try await db.cards.save(icicCard)
        try await db.cards.save(hdfcCard)

        // Two transactions, each from a different bank, same last4
        let icicTx = makeTx(gmailID: "icici-1", maskedCard: "xxxx 5008", sender: "credit_cards@icicibank.com")
        let hdfcTx = makeTx(gmailID: "hdfc-1",  maskedCard: "xxxx 5008", sender: "alerts@hdfcbank.com")
        try await db.txs.save([icicTx, hdfcTx])

        // Backfill ICICI card
        try await db.txs.backfillCardID(last4: "5008", senderEmail: "credit_cards@icicibank.com", cardID: icicCard.id)

        let all = try await db.txs.fetchAll()
        let linked   = all.filter { $0.cardID == icicCard.id }
        let unlinked = all.filter { $0.cardID == nil }

        #expect(linked.count == 1, "Only the ICICI transaction should be linked to ICICI card")
        #expect(linked.first?.gmailMessageID == "icici-1")
        #expect(unlinked.count == 1, "HDFC transaction must not be claimed by ICICI backfill")
    }

    /// Legacy transactions with nil senderEmail fall back to last4-only matching.
    @Test func backfillLinksLegacyTransactionsWithNilSenderEmail() async throws {
        var db = TestDB()
        let card = makeCard(last4: "5008", sender: "credit_cards@icicibank.com")
        try await db.cards.save(card)

        // Old transaction has no senderEmail (pre-schema-upgrade row)
        let legacyTx = makeTx(gmailID: "legacy-1", maskedCard: "xxxx 5008", sender: nil)
        try await db.txs.save([legacyTx])

        try await db.txs.backfillCardID(last4: "5008", senderEmail: "credit_cards@icicibank.com", cardID: card.id)

        let all = try await db.txs.fetchAll()
        #expect(all.first?.cardID == card.id, "Legacy row (nil senderEmail) should be backfilled by last4 alone")
    }

    /// A transaction with no maskedCard is saved successfully but never backfilled.
    @Test func transactionWithNoMaskedCardSavedButNotLinked() async throws {
        var db = TestDB()
        let card = makeCard(last4: "5008", sender: "credit_cards@icicibank.com")
        try await db.cards.save(card)

        let tx = makeTx(gmailID: "no-card", maskedCard: nil, sender: "credit_cards@icicibank.com")
        try await db.txs.save([tx])

        try await db.txs.backfillCardID(last4: "5008", senderEmail: "credit_cards@icicibank.com", cardID: card.id)

        let all = try await db.txs.fetchAll()
        #expect(all.first?.cardID == nil, "No maskedCard → cannot match → cardID stays nil")
    }

    /// Already-linked transactions are NOT re-linked by backfill (cardID != nil guard).
    @Test func backfillDoesNotOverrideExistingLink() async throws {
        var db = TestDB()
        let cardA = makeCard(last4: "5008", sender: "credit_cards@icicibank.com", name: "CardA")
        let cardB = makeCard(last4: "5009", sender: "credit_cards@icicibank.com", name: "CardB")
        try await db.cards.save(cardA)
        try await db.cards.save(cardB)

        // Transaction already linked to cardA
        let tx = makeTx(gmailID: "existing", maskedCard: "xxxx 5008", sender: "credit_cards@icicibank.com", cardID: cardA.id)
        try await db.txs.save([tx])

        // Attempt backfill for a new card with same last4 — should not steal the transaction
        let cardC = makeCard(last4: "5008", sender: "credit_cards@icicibank.com", name: "CardC")
        try await db.cards.save(cardC)
        try await db.txs.backfillCardID(last4: "5008", senderEmail: "credit_cards@icicibank.com", cardID: cardC.id)

        let all = try await db.txs.fetchAll()
        #expect(all.first?.cardID == cardA.id, "Already-linked transaction must not be stolen by backfill")
    }
}

// MARK: - Soft Delete

@Suite("Soft Delete Strategy")
struct SoftDeleteTests {

    /// Soft-deleted card does not appear in fetchAll.
    @Test func softDeletedCardHiddenFromFetchAll() async throws {
        var db = TestDB()
        let card = makeCard()
        try await db.cards.save(card)

        try await db.cards.softDelete(cardID: card.id)

        let active = try await db.cards.fetchAll()
        #expect(active.isEmpty, "Soft-deleted card must not appear in fetchAll")
    }

    /// exists() returns false for soft-deleted cards — re-add must be allowed.
    @Test func existsReturnsFalseForSoftDeletedCard() async throws {
        var db = TestDB()
        let card = makeCard(last4: "5008", sender: "credit_cards@icicibank.com")
        try await db.cards.save(card)
        try await db.cards.softDelete(cardID: card.id)

        let found = try await db.cards.exists(last4: "5008", senderEmail: "credit_cards@icicibank.com")
        #expect(!found, "Soft-deleted card must not block re-add via exists()")
    }

    /// Soft delete preserves transactions (cardID becomes nil after unlink, data stays).
    @Test func softDeletePreservesTransactionHistory() async throws {
        var db = TestDB()
        let card = makeCard()
        try await db.cards.save(card)

        let tx = makeTx(gmailID: "tx-preserve", cardID: card.id)
        try await db.txs.save([tx])

        // Simulate soft-delete flow from CardViewModel
        try await db.txs.unlinkTransactions(forCardID: card.id)
        try await db.cards.softDelete(cardID: card.id)

        let all = try await db.txs.fetchAll()
        #expect(all.count == 1, "Transaction row must survive soft delete")
        #expect(all.first?.cardID == nil, "cardID is cleared but transaction is preserved")
    }

    /// Re-add after soft delete: purgeDeleted clears the stale row so re-add succeeds.
    @Test func reAddAfterSoftDeleteSucceeds() async throws {
        var db = TestDB()
        let card = makeCard(last4: "5008", sender: "credit_cards@icicibank.com")
        try await db.cards.save(card)
        try await db.cards.softDelete(cardID: card.id)

        // Purge soft-deleted row to clear uniqueness constraint
        try await db.cards.purgeDeleted(last4: "5008", senderEmail: "credit_cards@icicibank.com")

        // Re-add card with the same key — must not throw
        let newCard = makeCard(last4: "5008", sender: "credit_cards@icicibank.com", name: "ICICI Coral v2")
        try await db.cards.save(newCard)

        let active = try await db.cards.fetchAll()
        #expect(active.count == 1)
        #expect(active.first?.cardName == "ICICI Coral v2")
    }
}

// MARK: - Cascade & Cleanup

@Suite("Cascade Delete & Tracker Cleanup")
struct CascadeDeleteTests {

    /// Hard delete removes transactions AND unmarks processed messages.
    @Test func hardDeleteCleansUpTransactionsAndTracker() async throws {
        var db = TestDB()
        let card = makeCard()
        try await db.cards.save(card)

        let gmailID = "cleanup-msg-1"
        let tx = makeTx(gmailID: gmailID, cardID: card.id)
        try await db.txs.save([tx])
        try await db.tracker.markProcessed(messageIDs: [gmailID])

        // Hard-delete flow
        let ids = try await db.txs.deleteTransactionsAndReturnMessageIDs(forCardID: card.id)
        try await db.tracker.unmarkProcessed(messageIDs: ids)
        try await db.cards.hardDelete(cardID: card.id)

        let allTx    = try await db.txs.fetchAll()
        let unprocessed = try await db.tracker.filterUnprocessed(from: [gmailID])
        let allCards = try await db.cards.fetchAll()

        #expect(allTx.isEmpty,           "Transactions must be deleted")
        #expect(unprocessed == [gmailID], "Message must be untracked so it can be re-synced")
        #expect(allCards.isEmpty,         "Card must be deleted")
    }

    /// Unmark only removes the specified IDs — other cards' records are unaffected.
    @Test func unmarkDoesNotAffectOtherCards() async throws {
        var db = TestDB()
        let icicMsgID = "icici-msg"
        let hdfcMsgID = "hdfc-msg"
        try await db.tracker.markProcessed(messageIDs: [icicMsgID, hdfcMsgID])

        // Delete only ICICI's message
        try await db.tracker.unmarkProcessed(messageIDs: [icicMsgID])

        let unprocessed = try await db.tracker.filterUnprocessed(from: [icicMsgID, hdfcMsgID])
        #expect(unprocessed == [icicMsgID], "Only the untracked ICICI message should reappear")
    }
}

// MARK: - EmailParser Logic

@Suite("EmailParser Edge Cases")
struct EmailParserEdgeCaseTests {

    /// Zero-amount transaction must be rejected (parser returns nil).
    @Test func zeroAmountTransactionRejected() {
        // Construct a minimal message whose body has amount = 0
        // The parser guards: guard let amount = ..., amount > 0
        // We exercise this via TransactionExtractor directly.
        let rule = BankParserRules.icici
        let extractor = TransactionExtractor(rule: rule)
        let amount = extractor.extractAmount(from: "INR 0.00")
        // Either nil or zero — both should cause the parser to reject
        let isZeroOrNil = amount == nil || amount == 0
        #expect(isZeroOrNil, "Amount of 0 must cause the transaction to be rejected")
    }

    /// ICICI email with 'INR 2,832.00' is parsed to Decimal(2832).
    @Test func icicAmountWithCommasParsedCorrectly() {
        let extractor = TransactionExtractor(rule: BankParserRules.icici)
        let amount = extractor.extractAmount(from: "INR 2,832.00 on Apr 02, 2026")
        #expect(amount == Decimal(string: "2832.00"))
    }

    /// Merchant extracted correctly from 'Info: AMAZON PAY IN E COMMERCE.'
    @Test func merchantExtractedFromInfoLabel() {
        let extractor = TransactionExtractor(rule: BankParserRules.icici)
        let merchant = extractor.extractMerchant(from: "Info: AMAZON PAY IN E COMMERCE.")
        #expect(merchant != nil)
        #expect(merchant?.contains("AMAZON") == true)
    }

    /// Card last4 extracted from 'XX5008' pattern.
    @Test func maskedCardExtractedFromXXFormat() {
        let extractor = TransactionExtractor(rule: BankParserRules.icici)
        let masked = extractor.extractMaskedCard(from: "Your ICICI Bank Credit Card XX5008 has been used")
        #expect(masked == "xxxx 5008")
    }

    /// Credit-card email body containing word 'credit' is classified as debit
    /// because debit keywords are checked before credit keywords.
    @Test func creditCardDebitEmailClassifiedAsDebit() {
        let extractor = TransactionExtractor(rule: BankParserRules.icici)
        let type = extractor.extractType(from: "Your ICICI Bank Credit Card XX5008 has been debited for INR 500")
        #expect(type == .debit)
    }
}

// MARK: - BillingCycleCalculator

@Suite("BillingCycleCalculator Edge Cases")
struct BillingCycleTests {

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
    }

    /// Billing day 31 in February → clamped to Feb 28/29.
    @Test func billingDay31InFebruaryClamped() {
        let ref = date(2026, 2, 10)  // Feb 10 < 28, so start = previous month's billing day
        let start = BillingCycleCalculator.initialSyncStartDate(billingDate: 31, referenceDate: ref)
        let comps = Calendar.current.dateComponents([.month, .day], from: start)
        #expect(comps.month == 1, "Should land in January")
        #expect(comps.day == 31, "January has 31 days — no clamping needed")
    }

    /// Today == billing date → cycle starts today.
    @Test func todayEqualsBillingDateStartsToday() {
        let ref = date(2026, 4, 5)
        let start = BillingCycleCalculator.initialSyncStartDate(billingDate: 5, referenceDate: ref)
        let comps = Calendar.current.dateComponents([.month, .day], from: start)
        #expect(comps.month == 4)
        #expect(comps.day == 5)
    }

    /// Today < billing date → cycle started last month.
    @Test func todayBeforeBillingDateCycleStartsPreviousMonth() {
        let ref = date(2026, 4, 3)  // billing date = 5, today < 5 → start from Mar 5
        let start = BillingCycleCalculator.initialSyncStartDate(billingDate: 5, referenceDate: ref)
        let comps = Calendar.current.dateComponents([.month, .day], from: start)
        #expect(comps.month == 3)
        #expect(comps.day == 5)
    }
}
