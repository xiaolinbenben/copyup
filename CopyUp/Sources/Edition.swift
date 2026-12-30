import Foundation

enum Edition {
    #if APP_STORE
    static let historyLimit: Int? = nil
    static let favoriteLimit: Int? = nil
    #else
    static let historyLimit: Int? = 10
    static let favoriteLimit: Int? = 5
    #endif
}

struct FavoriteLimitExceeded: LocalizedError {
    let limit: Int

    var errorDescription: String? {
        String(localized: "The free edition saves up to \(limit) favorites.")
    }

    var recoverySuggestion: String? {
        String(localized: "No favorites were added. Remove some favorites or select fewer items.")
    }
}
