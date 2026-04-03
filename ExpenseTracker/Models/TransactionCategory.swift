import Foundation

enum TransactionCategory: String, CaseIterable, Codable {
    case food         = "Food & Dining"
    case groceries    = "Groceries"
    case transport    = "Transport"
    case fuel         = "Fuel"
    case shopping     = "Shopping"
    case utilities    = "Utilities"
    case health       = "Health & Medical"
    case entertainment = "Entertainment"
    case travel       = "Travel"
    case subscriptions = "Subscriptions"
    case education    = "Education"
    case finance      = "Finance & Banking"
    case other        = "Other"

    var emoji: String {
        switch self {
        case .food:          return "🍽"
        case .groceries:     return "🛒"
        case .transport:     return "🚌"
        case .fuel:          return "⛽️"
        case .shopping:      return "🛍"
        case .utilities:     return "💡"
        case .health:        return "🏥"
        case .entertainment: return "🎬"
        case .travel:        return "✈️"
        case .subscriptions: return "📱"
        case .education:     return "📚"
        case .finance:       return "🏦"
        case .other:         return "📦"
        }
    }

    // MARK: - Keyword-based auto-categorization

    static func infer(from merchant: String) -> TransactionCategory {
        let m = merchant.lowercased()

        let rules: [(Set<String>, TransactionCategory)] = [
            (["mcdonald", "starbucks", "subway", "domino", "pizza", "restaurant",
              "cafe", "diner", "burger", "sushi", "chipotle", "taco", "wendy"], .food),
            (["walmart", "target", "costco", "kroger", "safeway", "trader joe",
              "whole food", "aldi", "publix", "grocery", "supermarket"], .groceries),
            (["uber", "lyft", "metro", "transit", "bus", "train", "taxi",
              "mta", "bart", "cta"], .transport),
            (["shell", "exxon", "bp", "chevron", "mobil", "sunoco", "gas station",
              "fuel", "petroleum"], .fuel),
            (["amazon", "walmart.com", "ebay", "etsy", "shopify", "bestbuy",
              "apple store", "zara", "h&m", "nordstrom"], .shopping),
            (["electric", "gas", "water", "internet", "verizon", "at&t", "comcast",
              "xfinity", "spectrum", "utility", "pge", "con ed"], .utilities),
            (["cvs", "walgreen", "pharmacy", "hospital", "clinic", "doctor",
              "dental", "medical", "health", "optum"], .health),
            (["netflix", "spotify", "hulu", "disney+", "apple tv", "hbo",
              "movie", "theater", "cinema", "concert", "ticketmaster"], .entertainment),
            (["delta", "united", "american airline", "southwest", "jetblue",
              "marriott", "hilton", "hyatt", "hotel", "airbnb", "expedia"], .travel),
            (["netflix", "spotify", "adobe", "microsoft", "google one",
              "apple one", "icloud", "dropbox", "subscription"], .subscriptions),
            (["tuition", "udemy", "coursera", "college", "university",
              "school", "bookstore", "campus"], .education),
            (["transfer", "payment", "bank", "wire", "zelle", "venmo",
              "paypal", "loan", "mortgage", "insurance"], .finance)
        ]

        for (keywords, category) in rules {
            if keywords.contains(where: { m.contains($0) }) {
                return category
            }
        }
        return .other
    }
}
