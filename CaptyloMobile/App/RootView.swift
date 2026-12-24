import SwiftUI

@MainActor
struct RootView: View {
    let account: MobileAccount
    let session: DictationSession
    @Binding var openedFromKeyboard: Bool

    var body: some View {
        NavigationStack {
            Group {
                switch account.stage {
                case .signedOut, .codeSent:
                    SignInView(account: account)
                case .signedIn:
                    HomeView(account: account, session: session, openedFromKeyboard: $openedFromKeyboard)
                }
            }
            .navigationTitle("Captylo")
        }
    }
}
