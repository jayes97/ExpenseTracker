import Foundation

/// Orchestrates bank rule matching and field extraction for a single GmailMessage.
/// Returns a Transaction or nil if the email is not a parseable transaction.
/// Raw email text is used only in memory and never persisted.
struct EmailParser {

    // MARK: - Public

    static func parse(message: GmailMessage) -> Transaction? {
        guard let payload = message.payload else { return nil }

        let subject     = payload.header("subject") ?? ""
        let from        = payload.header("from") ?? ""
        let senderEmail = extractEmailAddress(from: from).lowercased()
        let body        = payload.plainTextBody() ?? message.snippet ?? ""
        let searchText  = [subject, from, body].joined(separator: "\n")

        // 1. Find the best matching bank rule
        guard let rule = matchRule(subject: subject, from: from, body: body) else {
            return nil
        }

        let extractor = TransactionExtractor(rule: rule)

        // 2. Extract fields — abort if amount is missing (not a parseable transaction)
        guard let amount = extractor.extractAmount(from: searchText), amount > 0 else {
            return nil
        }

        let merchant  = extractor.extractMerchant(from: searchText)
                     ?? cleanSubjectAsMerchant(subject)
        // Use the Gmail message date (internalDate) as the authoritative transaction date.
        // Body-text date extraction is skipped — the header date is always reliable
        // and consistent across all banks.
        let date      = message.receivedDate ?? Date()
        let type      = extractor.extractType(from: searchText)
        let card      = extractor.extractMaskedCard(from: searchText)
        let note      = extractor.extractNote(from: subject, snippet: message.snippet)

        return Transaction(
            gmailMessageID : message.id,
            amount         : amount,
            currency       : detectCurrency(in: searchText),
            merchant       : merchant,
            date           : date,
            type           : type,
            category       : TransactionCategory.infer(from: merchant),
            maskedCard     : card,
            bank           : rule.bankName,
            notes          : note,
            senderEmail    : senderEmail.isEmpty ? nil : senderEmail
        )
    }

    // MARK: - Batch Parse

    static func parseAll(messages: [GmailMessage]) -> [Transaction] {
        messages.compactMap { parse(message: $0) }
    }

    // MARK: - Rule Matching

    private static func matchRule(subject: String, from: String, body: String) -> BankParserRule? {
        let lowerFrom    = from.lowercased()
        let lowerSubject = subject.lowercased()

        // For forwarded emails the From: header is the forwarder's address, not the bank.
        // Extract the original sender from the forwarded body so we can match the correct bank.
        let forwardedSender = extractForwardedSender(from: body).lowercased()
        let effectiveFrom   = forwardedSender.isEmpty ? lowerFrom : forwardedSender

        for rule in BankParserRules.all where rule.bankName != "Unknown Bank" {
            // Check sender (prefers forwarded original sender over envelope From)
            let senderMatch = rule.senderPatterns.contains {
                matches(pattern: $0, in: effectiveFrom)
            }
            if senderMatch { return rule }

            // Check subject only when no forwarded sender was found; prevents
            // a generic keyword like "spent" from matching the wrong bank first.
            if forwardedSender.isEmpty {
                let subjectMatch = rule.subjectPatterns.contains {
                    lowerSubject.contains($0.lowercased())
                }
                if subjectMatch { return rule }
            }
        }

        // Subject-only fallback (covers direct bank emails with no sender match)
        if forwardedSender.isEmpty {
            let genericKeywords = ["transaction", "purchase", "debit", "credit",
                                   "charged", "payment", "alert", "spent"]
            if genericKeywords.contains(where: { lowerSubject.contains($0) }) {
                return BankParserRules.generic
            }
        }

        return nil
    }

    /// Extracts the email address from a "From: Name <email>" line found inside
    /// a forwarded message body (e.g. "---------- Forwarded message ---------").
    private static func extractForwardedSender(from body: String) -> String {
        let patterns = [
            #"From:\s+[^<\n]*<([^>\n]+)>"#,                      // From: Name <email>
            #"From:\s+([\w.%+\-]+@[\w.\-]+\.[a-zA-Z]{2,})"#     // From: email (bare)
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern, options: .caseInsensitive
            ) else { continue }
            let range = NSRange(body.startIndex..., in: body)
            guard let match = regex.firstMatch(in: body, options: [], range: range),
                  match.numberOfRanges > 1 else { continue }
            let captureRange = match.range(at: 1)
            guard captureRange.location != NSNotFound,
                  let swiftRange = Range(captureRange, in: body) else { continue }
            return String(body[swiftRange])
        }
        return ""
    }

    private static func matches(pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(
            pattern: pattern, options: .caseInsensitive
        ) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    // MARK: - Helpers

    /// Extracts the bare email address from a "Display Name <email>" or bare "email" string.
    private static func extractEmailAddress(from header: String) -> String {
        // "Name <email@domain.com>" → email@domain.com
        if let start = header.range(of: "<"), let end = header.range(of: ">") {
            return String(header[start.upperBound..<end.lowerBound])
        }
        return header.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanSubjectAsMerchant(_ subject: String) -> String {
        // Strip common prefixes and return a compact merchant guess from subject
        let prefixes = ["transaction alert:", "purchase alert:", "your purchase at",
                        "you've made a purchase at", "new transaction:", "alert:"]
        var clean = subject
        for prefix in prefixes {
            if clean.lowercased().hasPrefix(prefix) {
                clean = String(clean.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return String(clean.prefix(60))
    }

    private static func detectCurrency(in text: String) -> String {
        let patterns: [(String, String)] = [
            (#"\bUSD\b"#, "USD"),
            (#"\bGBP\b"#, "GBP"),
            (#"\bEUR\b"#, "EUR"),
            (#"\bCAD\b"#, "CAD"),
            (#"\bINR\b"#, "INR"),
            (#"\bAUD\b"#, "AUD"),
        ]
        for (pattern, code) in patterns {
            if (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?
                .firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                return code
            }
        }
        return "INR"
    }
}
