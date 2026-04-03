import Foundation

/// Applies a BankParserRule's regex patterns to raw email text
/// and returns extracted field values.
struct TransactionExtractor {

    let rule: BankParserRule

    // MARK: - Amount

    func extractAmount(from text: String) -> Decimal? {
        for pattern in rule.amountPatterns {
            if let match = firstCapture(pattern: pattern, in: text) {
                let cleaned = match.replacingOccurrences(of: ",", with: "")
                if let decimal = Decimal(string: cleaned) {
                    return decimal
                }
            }
        }
        return nil
    }

    // MARK: - Merchant

    func extractMerchant(from text: String) -> String? {
        for pattern in rule.merchantPatterns {
            if let match = firstCapture(pattern: pattern, in: text) {
                let cleaned = match
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: CharacterSet.newlines).first ?? match
                if cleaned.count >= 2 { return cleaned }
            }
        }
        return nil
    }

    // MARK: - Date

    func extractDate(from text: String) -> Date? {
        for pattern in rule.datePatterns {
            if let match = firstCapture(pattern: pattern, in: text) {
                if let date = parseDate(match) {
                    return date
                }
            }
        }
        return nil
    }

    // MARK: - Masked Card

    func extractMaskedCard(from text: String) -> String? {
        for pattern in rule.cardPatterns {
            if let digits = firstCapture(pattern: pattern, in: text) {
                return "xxxx \(digits)"
            }
        }
        return nil
    }

    // MARK: - Transaction Type

    func extractType(from text: String) -> TransactionType {
        let lower = text.lowercased()

        func matches(_ keywords: [String]) -> Bool {
            keywords.contains(where: { lower.range(of: $0) != nil })
        }

        // Check refund first (highest priority)
        if matches(rule.typePatterns.refund)   { return .refund  }
        // Check debit BEFORE credit — emails like "Credit Card debited"
        // contain the word "credit" but represent debit transactions
        if matches(rule.typePatterns.debit)    { return .debit   }
        if matches(rule.typePatterns.payment)  { return .payment }
        if matches(rule.typePatterns.credit)   { return .credit  }
        // Default to debit for transaction alert emails
        return .debit
    }

    // MARK: - Extract a Short Note (≤120 chars, no PII)

    func extractNote(from subject: String, snippet: String?) -> String? {
        let base = snippet?.trimmingCharacters(in: .whitespacesAndNewlines) ?? subject
        let truncated = String(base.prefix(120))
        return truncated.isEmpty ? nil : truncated
    }

    // MARK: - Regex Helpers

    private func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1 else { return nil }

        let captureRange = match.range(at: 1)
        guard captureRange.location != NSNotFound,
              let swiftRange = Range(captureRange, in: text) else { return nil }

        return String(text[swiftRange])
    }

    // MARK: - Date Parsing

    private func parseDate(_ string: String) -> Date? {
        let formats = [
            "MMMM d, yyyy",
            "MMMM d yyyy",
            "MMM d, yyyy",
            "MMM d yyyy",
            "MM/dd/yyyy",
            "M/d/yyyy",
            "dd/MM/yyyy",
            "dd-MM-yyyy",   // Indian bank format (e.g. 01-04-2026 = Apr 1)
            "MM-dd-yyyy",
            "yyyy-MM-dd"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) {
                return date
            }
        }
        return nil
    }
}
