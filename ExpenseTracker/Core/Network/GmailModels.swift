import Foundation
import UIKit

// MARK: - Gmail REST API Response Models
// These map only the fields we actually use — we never cache or persist raw email bodies.

struct GmailMessageList: Decodable {
    let messages: [GmailMessageRef]?
    let nextPageToken: String?
    let resultSizeEstimate: Int?
}

struct GmailMessageRef: Decodable {
    let id: String
    let threadId: String
}

struct GmailMessage: Decodable {
    let id: String
    let threadId: String
    let snippet: String?
    let payload: GmailPayload?
    let internalDate: String?           // milliseconds since epoch as string

    var receivedDate: Date? {
        guard let ms = internalDate, let msVal = Double(ms) else { return nil }
        return Date(timeIntervalSince1970: msVal / 1000)
    }
}

struct GmailPayload: Decodable {
    let headers: [GmailHeader]?
    let body: GmailBody?
    let parts: [GmailPart]?
    let mimeType: String?

    func header(_ name: String) -> String? {
        headers?.first(where: { $0.name.lowercased() == name.lowercased() })?.value
    }

    /// Recursively extracts plain-text body content from a (potentially multipart) payload.
    func plainTextBody() -> String? {
        // Single-part plain text
        if mimeType == "text/plain", let data = body?.decodedData() {
            return String(data: data, encoding: .utf8)
        }
        // HTML fallback (strip tags later)
        if mimeType == "text/html", let data = body?.decodedData() {
            return String(data: data, encoding: .utf8)?.strippingHTML()
        }
        // Recurse into parts
        if let parts {
            for part in parts {
                if let text = GmailPayload(
                    headers: part.headers,
                    body: part.body,
                    parts: part.parts,
                    mimeType: part.mimeType
                ).plainTextBody() {
                    return text
                }
            }
        }
        return nil
    }
}

struct GmailHeader: Decodable {
    let name: String
    let value: String
}

struct GmailBody: Decodable {
    let data: String?           // base64url encoded
    let size: Int?

    func decodedData() -> Data? {
        guard let raw = data else { return nil }
        // Gmail uses base64url (- and _ instead of + and /)
        let base64 = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        // Pad to multiple of 4
        let padded = base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: padded)
    }
}

struct GmailPart: Decodable {
    let mimeType: String?
    let headers: [GmailHeader]?
    let body: GmailBody?
    let parts: [GmailPart]?
}

// MARK: - String+HTML

private extension String {
    func strippingHTML() -> String {
        guard let data = self.data(using: .utf8) else { return self }
        let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
            .documentType: NSAttributedString.DocumentType.html,
            .characterEncoding: String.Encoding.utf8.rawValue
        ]
        let attributed = try? NSAttributedString(data: data, options: options, documentAttributes: nil)
        return attributed?.string ?? self
    }
}
