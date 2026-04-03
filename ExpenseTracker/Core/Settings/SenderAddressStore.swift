import Combine
import Foundation
import SwiftUI

/// Manages the list of bank sender email addresses used to query Gmail.
/// Backed by UserDefaults — lightweight, no encryption needed (these are not secrets).
@MainActor
final class SenderAddressStore: ObservableObject {

    static let shared = SenderAddressStore()

    @Published private(set) var senders: [String] = []

    private let key = "configured_sender_addresses"
    private let defaults = UserDefaults.standard

    init() {
        load()
    }

    // MARK: - Public API

    func add(_ email: String) throws {
        let cleaned = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { throw SenderError.empty }
        guard cleaned.contains("@") && cleaned.contains(".") else { throw SenderError.invalidFormat }
        guard !senders.contains(cleaned) else { throw SenderError.duplicate }

        senders.append(cleaned)
        save()
    }

    func remove(at offsets: IndexSet) {
        senders.remove(atOffsets: offsets)
        save()
    }

    func remove(_ email: String) {
        senders.removeAll { $0 == email }
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            senders = []
            return
        }
        senders = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(senders) {
            defaults.set(data, forKey: key)
        }
    }
}

// MARK: - Errors

enum SenderError: LocalizedError {
    case empty
    case invalidFormat
    case duplicate

    var errorDescription: String? {
        switch self {
        case .empty:         return "Email address cannot be empty."
        case .invalidFormat: return "Please enter a valid email address."
        case .duplicate:     return "This sender is already in the list."
        }
    }
}
