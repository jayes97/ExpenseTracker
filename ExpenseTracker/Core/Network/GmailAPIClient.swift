import Foundation

/// Fetches emails from Gmail REST API entirely on-device.
/// Raw email bodies are processed in memory only — never persisted.
final class GmailAPIClient {

    static let shared = GmailAPIClient()
    private init() {}

    private let baseURL = "https://gmail.googleapis.com/gmail/v1/users/me"
    private let session = URLSession(configuration: .ephemeral)   // no disk cache

    // MARK: - Public

    /// Lists message IDs matching the transaction search query.
    func listTransactionMessageIDs(
        pageToken: String? = nil
    ) async throws -> GmailMessageList {
        var components = URLComponents(string: "\(baseURL)/messages")!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "q",          value: await GmailAPIClient.buildTransactionQuery()),
            URLQueryItem(name: "maxResults", value: "100"),
            URLQueryItem(name: "fields",     value: "messages(id,threadId),nextPageToken,resultSizeEstimate")
        ]
        if let pageToken { queryItems.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        components.queryItems = queryItems

        let request = try await authorizedRequest(url: components.url!)
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return try JSONDecoder().decode(GmailMessageList.self, from: data)
    }

    /// Fetches a single message. Returns only headers + body for parsing, no attachments.
    func fetchMessage(id: String) async throws -> GmailMessage {
        var components = URLComponents(string: "\(baseURL)/messages/\(id)")!
        // Request only the fields we parse — minimizes data transferred
        components.queryItems = [
            URLQueryItem(name: "format", value: "full"),
            URLQueryItem(name: "fields", value: "id,threadId,snippet,internalDate,payload(headers,body,parts,mimeType,parts/headers,parts/body,parts/mimeType,parts/parts)")
        ]

        let request = try await authorizedRequest(url: components.url!)
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return try JSONDecoder().decode(GmailMessage.self, from: data)
    }

    /// Batches fetchMessage calls concurrently (max 10 at a time to avoid rate limits).
    func fetchMessages(ids: [String]) async throws -> [GmailMessage] {
        var results: [GmailMessage] = []
        let chunks = ids.chunked(into: 10)

        for chunk in chunks {
            let messages = try await withThrowingTaskGroup(of: GmailMessage.self) { group in
                for id in chunk { group.addTask { try await self.fetchMessage(id: id) } }
                var batch: [GmailMessage] = []
                for try await msg in group { batch.append(msg) }
                return batch
            }
            results.append(contentsOf: messages)
        }
        return results
    }

    /// Lists message IDs matching an arbitrary Gmail query string.
    func listMessageIDs(
        query: String,
        pageToken: String? = nil
    ) async throws -> GmailMessageList {
        var components = URLComponents(string: "\(baseURL)/messages")!
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "q",          value: query),
            URLQueryItem(name: "maxResults", value: "100"),
            URLQueryItem(name: "fields",     value: "messages(id,threadId),nextPageToken,resultSizeEstimate")
        ]
        if let pageToken { queryItems.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        components.queryItems = queryItems

        let request = try await authorizedRequest(url: components.url!)
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return try JSONDecoder().decode(GmailMessageList.self, from: data)
    }

    /// Builds a Gmail query for a specific sender within a date range.
    /// Uses Gmail `after:` / `before:` operators with epoch seconds.
    static func buildCardSyncQuery(
        senderEmail: String,
        after startDate: Date,
        before endDate: Date
    ) -> String {
        let afterEpoch = Int(startDate.timeIntervalSince1970)
        let beforeEpoch = Int(endDate.timeIntervalSince1970)
        return "in:anywhere from:\(senderEmail) after:\(afterEpoch) before:\(beforeEpoch)"
    }

    // MARK: - Private

    private func authorizedRequest(url: URL) async throws -> URLRequest {
        let token = try await GoogleAuthManager.shared.validAccessToken()
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }

    private func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw GmailAPIError.invalidResponse
        }
        switch http.statusCode {
        case 200...299: return
        case 401:       throw GmailAPIError.unauthorized
        case 429:       throw GmailAPIError.rateLimited
        default:        throw GmailAPIError.httpError(http.statusCode)
        }
    }

    // MARK: - Query

    /// Builds the Gmail search query dynamically from user-configured sender addresses.
    @MainActor
    static func buildTransactionQuery() -> String {
        let configuredSenders = SenderAddressStore.shared.senders

        let keywords = Self.transactionKeywords.joined(separator: " OR ")

        if configuredSenders.isEmpty {
            // in:anywhere searches All Mail including Spam/Trash so bank alert
            // emails that were spam-filtered are still discovered.
            return "in:anywhere (\(keywords)) newer_than:10d"
        }

        // Always include keyword search alongside configured senders so that
        // new/alternate sender addresses from known banks are never missed.
        let senderClause = configuredSenders
            .map { "from:\($0)" }
            .joined(separator: " OR ")

        return "in:anywhere ((\(senderClause)) OR (\(keywords))) newer_than:10d"
    }

    private static let transactionKeywords = [
        "subject:transaction",
        "subject:\"your purchase\"",
        "subject:\"has been charged\"",
        "subject:\"payment received\"",
        "subject:\"debit alert\"",
        "subject:\"credit alert\"",
        "subject:\"transaction alert\"",
        "subject:\"card transaction\"",
        "subject:\"debited\"",
        "subject:\"credited\"",
    ]
}

// MARK: - Errors

enum GmailAPIError: LocalizedError {
    case invalidResponse
    case unauthorized
    case rateLimited
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:    return "Invalid response from Gmail API."
        case .unauthorized:       return "Gmail authorization expired. Please sign in again."
        case .rateLimited:        return "Gmail API rate limit reached. Will retry later."
        case .httpError(let c):   return "Gmail API error: HTTP \(c)"
        }
    }
}

// MARK: - Helpers

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
