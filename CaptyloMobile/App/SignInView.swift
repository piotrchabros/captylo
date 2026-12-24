import SwiftUI

/// E-mail, then the 6-digit code, as on the Mac.
@MainActor
struct SignInView: View {
    let account: MobileAccount
    @State private var email = ""
    @State private var code = ""

    var body: some View {
        Form {
            Section {
                Text("Zaloguj się kontem Captylo. Klawiatura korzysta z chmury Captylo Pro.")
                    .foregroundStyle(.secondary)
            }
            switch account.stage {
            case .codeSent(let address):
                Section {
                    Text("Wysłaliśmy kod na \(address).")
                    TextField("Kod z e-maila", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                    Button("Zaloguj") {
                        Task { await account.verify(code: code) }
                    }
                    .disabled(account.busy || code.filter(\.isNumber).count != 6)
                    Button("Zmień adres", role: .cancel) {
                        code = ""
                        account.restart()
                    }
                }
            default:
                Section {
                    TextField("Adres e-mail", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Wyślij kod") {
                        Task { await account.requestCode(email: email) }
                    }
                    .disabled(account.busy || !email.contains("@"))
                }
            }
            if let message = account.errorMessage {
                Section {
                    Text(message).foregroundStyle(.red)
                }
            }
        }
    }
}
