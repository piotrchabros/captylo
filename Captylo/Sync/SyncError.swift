import Foundation

enum SyncError: LocalizedError, Sendable, Equatable {
    case badAddress
    case badCode
    case unauthorized
    case wrongKey
    case full
    case notCaptylo
    case signedOut

    var errorDescription: String? {
        switch self {
        case .badAddress: String(localized: "To nie wygląda na adres serwera. Wpisz na przykład sync.example.com.")
        case .badCode: String(localized: "To nie jest kod połączenia Captylo. Skopiuj go jeszcze raz.")
        case .unauthorized: String(localized: "Serwer nie przyjął kodu dostępu.")
        case .wrongKey: String(localized: "Na serwerze są już dane zaszyfrowane innym kluczem. Połącz to urządzenie kodem z urządzenia, które je wysłało.")
        case .full: String(localized: "Na serwerze skończyło się miejsce.")
        case .notCaptylo: String(localized: "Pod tym adresem nie odpowiada serwer synchronizacji Captylo.")
        case .signedOut: String(localized: "Nie mogę odczytać klucza z pęku kluczy. Odłącz i połącz ponownie.")
        }
    }
}
