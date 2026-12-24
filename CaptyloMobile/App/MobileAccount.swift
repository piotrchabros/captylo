import Foundation
import Observation

/// The Captylo account on the phone: e-mail code sign-in (`AccountClient`), the session token
/// in the app's Keychain (only the app uses it; the keyboard never touches the network) and the
/// last `/me` answer cached in the app's defaults. Never logs the address, the code or the token.
@MainActor
@Observable
final class MobileAccount {
    enum Stage: Equatable {
        case signedOut
        case codeSent(email: String)
        case signedIn
    }

    private static let cacheKey = "account.cache"

    private(set) var stage: Stage
    private(set) var info: AccountInfo?
    private(set) var busy = false
    var errorMessage: String?

    @ObservationIgnored private let client: AccountClient
    @ObservationIgnored private let keys: KeyStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private(set) var token: String?

    init(client: AccountClient = AccountClient(), keys: KeyStore = KeyStore(), defaults: UserDefaults = .standard) {
        self.client = client
        self.keys = keys
        self.defaults = defaults
        let saved = keys.get(KeyStore.Account.captyloAccount)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = (saved?.isEmpty ?? true) ? nil : saved
        self.token = token
        info = token == nil ? nil : AccountClient.decodeCacheOrNil(defaults.string(forKey: Self.cacheKey))
        stage = token == nil ? .signedOut : .signedIn
    }

    /// Pro right now (a trial ends at its end even offline): the relay serves only Pro.
    var isPro: Bool { info?.isPro(at: .now) ?? false }

    func requestCode(email: String) async {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        await run {
            try await self.client.requestCode(email: email)
            self.stage = .codeSent(email: email)
        }
    }

    func verify(code: String) async {
        guard case .codeSent(let email) = stage else { return }
        let code = code.filter(\.isNumber)
        await run {
            let answer = try await self.client.verify(email: email, code: code, device: AccountClient.deviceName())
            do {
                try self.keys.set(answer.token, account: KeyStore.Account.captyloAccount)
            } catch {
                throw AccountError.keychainUnavailable
            }
            self.token = answer.token
            self.store(answer.me)
            self.stage = .signedIn
        }
    }

    /// Back to the e-mail field (a wrong address).
    func restart() {
        stage = token == nil ? .signedOut : .signedIn
        errorMessage = nil
    }

    /// `/me`; a revoked session signs out.
    func refresh() async {
        guard let token else { return }
        do {
            store(try await client.me(token: token))
        } catch AccountError.unauthorized {
            forget()
        } catch {
            Log.account.notice("Account refresh failed: \((error as? AccountError)?.logName ?? "other", privacy: .public)")
        }
    }

    func signOut() async {
        if let token {
            try? await client.logout(token: token)
        }
        forget()
    }

    private func forget() {
        keys.removeInBackground(account: KeyStore.Account.captyloAccount)
        defaults.removeObject(forKey: Self.cacheKey)
        token = nil
        info = nil
        stage = .signedOut
    }

    private func store(_ me: AccountInfo) {
        info = me
        if let cache = try? AccountClient.encodeCache(me) {
            defaults.set(cache, forKey: Self.cacheKey)
        }
    }

    private func run(_ body: @MainActor () async throws -> Void) async {
        busy = true
        errorMessage = nil
        defer { busy = false }
        do {
            try await body()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? AccountError.serverUnavailable.errorDescription
        }
    }
}
