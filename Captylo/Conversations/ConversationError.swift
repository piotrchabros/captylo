import Foundation

enum ConversationError: LocalizedError, Sendable, Equatable {
    case badAddress
    /// The service has no MCP server we can sign in to.
    case notSupported
    case signInCancelled
    /// The saved sign-in no longer works.
    case signedOut
    case server(Int)
    /// The server's tool refused or answered something unreadable.
    case unreadable

    var errorDescription: String? {
        switch self {
        case .badAddress: String(localized: "To nie wygląda na adres kalendarza. Wpisz na przykład cal.example.com.")
        case .notSupported: String(localized: "Captylo nie umie się połączyć z tą usługą. Jeśli to kalendarz, sprawdź jego adres.")
        case .signInCancelled: String(localized: "Logowanie nie zostało dokończone.")
        case .signedOut: String(localized: "Połączenie wygasło. Połącz ponownie.")
        case .server(let code): String(localized: "Usługa nie odpowiada (kod \(code)). Captylo spróbuje później.")
        case .unreadable: String(localized: "Usługa odpowiedziała inaczej, niż Captylo oczekuje.")
        }
    }
}
