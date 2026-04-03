import Foundation

/// Static, deterministic regex rules per bank/sender.
/// All parsing is on-device. No ML, no network inference.
struct BankParserRule {
    let bankName: String
    let senderPatterns: [String]        // Match against From: header
    let subjectPatterns: [String]       // Match against Subject: header

    // Regex patterns (NSRegularExpression compatible)
    let amountPatterns: [String]
    let merchantPatterns: [String]
    let datePatterns: [String]
    let cardPatterns: [String]
    let typePatterns: TypePatterns

    struct TypePatterns {
        let debit: [String]
        let credit: [String]
        let refund: [String]
        let payment: [String]
    }
}

// MARK: - Rule Registry

enum BankParserRules {

    static let all: [BankParserRule] = [
        icici, axis, hsbc, generic
    ]

    // MARK: ICICI Bank

    static let icici = BankParserRule(
        bankName: "ICICI Bank",
        senderPatterns: [
            "icaborajalert@icicibank\\.com",
            "noreply@icicibank\\.com",
            "alerts@icicibank\\.com",
            "icicibank\\.com"
        ],
        subjectPatterns: ["transaction", "debited", "credited", "alert", "payment", "purchase", "spent"],
        amountPatterns: [
            #"(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:debited|credited).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:amount|amt).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#
        ],
        merchantPatterns: [
            #"(?:at|to|towards|Info:)\s+([A-Za-z0-9 &',.\\-]+?)(?:\s+on|\s+for|\s+with|\s*,|\s*\n|\s*\.)"#,
            #"(?:Merchant(?: Name)?|Info):\s*([A-Za-z0-9 &',.\\-]+)"#,
            #"(?:transferred to|paid to|at)\s+([A-Za-z0-9 &',.@\\-]+)"#
        ],
        datePatterns: [
            #"on\s+(\d{1,2}-\w{3}-\d{2,4})"#,
            #"on\s+(\d{1,2}/\d{1,2}/\d{2,4})"#,
            #"(\d{1,2}-\d{1,2}-\d{2,4})"#,
            #"(\d{1,2}/\d{1,2}/\d{2,4})"#
        ],
        cardPatterns: [
            #"(?:card|acct|account).*?(\d{4})\b"#,
            #"XX(\d{4})"#,
            #"xx(\d{4})"#,
            #"\*+(\d{4})"#
        ],
        typePatterns: .init(
            // "has been used" / "used for a transaction" → purchase/debit (ICICI template)
            debit:   ["debited", "purchase", "spent", "debit", "withdrawn", "paid", "has been used"],
            // "credit" alone is removed — it fires on "Credit Card" in every email.
            // "credited" (past tense) is the reliable indicator of an inward credit.
            credit:  ["credited", "received", "deposited"],
            refund:  ["refund", "reversal", "returned"],
            payment: ["payment", "emi", "autopay", "bill"]
        )
    )

    // MARK: Axis Bank

    static let axis = BankParserRule(
        bankName: "Axis Bank",
        senderPatterns: [
            "alerts@axisbank\\.com",
            "donotreply@axisbank\\.com",
            "axisbank\\.com",
            "alerts@axis\\.bank\\.in",
            "axis\\.bank\\.in"
        ],
        subjectPatterns: ["transaction", "debited", "credited", "alert", "payment", "purchase", "spent"],
        amountPatterns: [
            #"(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:debited|credited).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:amount|amt).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#
        ],
        merchantPatterns: [
            #"(?:at|to|towards|Info:)\s+([A-Za-z0-9 &',.\\-]+?)(?:\s+on|\s+for|\s*\n|\s*\.)"#,
            #"(?:Merchant(?: Name)?|Info):\s*([A-Za-z0-9 &',.\\-]+)"#,
            #"(?:transferred to|paid to|at)\s+([A-Za-z0-9 &',.@\\-]+)"#
        ],
        datePatterns: [
            #"on\s+(\d{1,2}-\w{3}-\d{2,4})"#,
            #"on\s+(\d{1,2}/\d{1,2}/\d{2,4})"#,
            #"(\d{1,2}-\d{1,2}-\d{2,4})"#,
            #"(\d{1,2}/\d{1,2}/\d{2,4})"#
        ],
        cardPatterns: [
            #"(?:card|acct|account).*?(\d{4})\b"#,
            #"XX(\d{4})"#,
            #"xx(\d{4})"#,
            #"\*+(\d{4})"#
        ],
        typePatterns: .init(
            debit:   ["debited", "purchase", "spent", "debit", "withdrawn", "paid", "has been used"],
            credit:  ["credited", "received", "deposited"],
            refund:  ["refund", "reversal", "returned"],
            payment: ["payment", "emi", "autopay", "bill"]
        )
    )

    // MARK: HSBC Bank

    static let hsbc = BankParserRule(
        bankName: "HSBC",
        senderPatterns: [
            "alerts@hsbcbank\\.co\\.in",
            "noreply@hsbcbank\\.co\\.in",
            "hsbc\\.co\\.in",
            "hsbc\\.com"
        ],
        subjectPatterns: ["transaction", "debited", "credited", "alert", "payment", "purchase"],
        amountPatterns: [
            #"(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:debited|credited).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#,
            #"(?:amount|amt).*?(?:Rs\.?|INR)\s*([0-9,]+\.?\d{0,2})"#
        ],
        merchantPatterns: [
            #"(?:at|to|towards|Info:)\s+([A-Za-z0-9 &',.\\-]+?)(?:\s+on|\s+for|\s*\n|\s*\.)"#,
            #"(?:Merchant|Info):\s*([A-Za-z0-9 &',.\\-]+)"#,
            #"(?:transferred to|paid to|at)\s+([A-Za-z0-9 &',.@\\-]+)"#
        ],
        datePatterns: [
            #"on\s+(\d{1,2}-\w{3}-\d{2,4})"#,
            #"on\s+(\d{1,2}/\d{1,2}/\d{2,4})"#,
            #"(\d{1,2}-\d{1,2}-\d{2,4})"#,
            #"(\d{1,2}/\d{1,2}/\d{2,4})"#
        ],
        cardPatterns: [
            #"(?:card|acct|account).*?(\d{4})\b"#,
            #"XX(\d{4})"#,
            #"xx(\d{4})"#,
            #"\*+(\d{4})"#
        ],
        typePatterns: .init(
            debit:   ["debited", "purchase", "spent", "debit", "withdrawn", "paid", "has been used"],
            credit:  ["credited", "received", "deposited"],
            refund:  ["refund", "reversal", "returned"],
            payment: ["payment", "emi", "autopay", "bill"]
        )
    )

    // MARK: Generic Fallback

    static let generic = BankParserRule(
        bankName: "Unknown Bank",
        senderPatterns: [],
        subjectPatterns: ["transaction", "debit", "credit", "purchase", "payment", "charge", "debited", "credited"],
        amountPatterns: [
            #"(?:Rs\.?|INR|USD|GBP|EUR|CAD|AUD)\s*([0-9,]+\.?\d{0,2})"#,
            #"\$([0-9,]+\.[0-9]{2})"#
        ],
        merchantPatterns: [
            #"at\s+([A-Za-z0-9 &',.\\-]{3,40})(?:\s+on|\s*\n|\s*\.)"#,
            #"(?:merchant|store|vendor|Info):\s*([A-Za-z0-9 &',.\\-]+)"#
        ],
        datePatterns: [
            #"(\w+ \d{1,2},?\s+\d{4})"#,
            #"(\d{1,2}[-/]\d{1,2}[-/]\d{2,4})"#
        ],
        cardPatterns: [
            #"(?:card|account).*?(\d{4})\b"#,
            #"XX(\d{4})"#,
            #"x+(\d{4})"#,
            #"\*+(\d{4})"#
        ],
        typePatterns: .init(
            debit:   ["debit", "debited", "purchase", "charge", "withdrawal", "spent", "has been used"],
            credit:  ["credited", "deposit", "received"],
            refund:  ["refund", "reversal", "returned"],
            payment: ["payment", "paid", "bill pay", "autopay", "emi"]
        )
    )
}
