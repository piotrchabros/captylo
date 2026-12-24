import SwiftUI
import UIKit

@MainActor
struct HomeView: View {
    let account: MobileAccount
    let session: DictationSession
    @Binding var openedFromKeyboard: Bool
    @State private var languageMode = SharedStore.appGroup().languageMode

    var body: some View {
        Form {
            if openedFromKeyboard, session.isRunning {
                Section {
                    Label("Dyktowanie jest włączone", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Wróć do aplikacji, w której piszesz (gest w lewym górnym rogu albo przesunięcie po dolnej krawędzi), i stuknij mikrofon na klawiaturze Captylo.")
                }
            }

            Section("Sesja dyktowania") {
                Text(statusText)
                if session.isRunning {
                    Button("Wyłącz dyktowanie", role: .destructive) {
                        session.end()
                        openedFromKeyboard = false
                    }
                } else {
                    Button("Włącz dyktowanie") {
                        Task { await session.start() }
                    }
                    .disabled(!account.isPro)
                }
                if let error = session.lastError {
                    Text(error).foregroundStyle(.red)
                }
                Text("Dopóki sesja trwa, Captylo trzyma mikrofon w tle (pomarańczowa kropka), ale wysyła dźwięk tylko wtedy, gdy stukniesz mikrofon na klawiaturze. Sesja kończy się sama po 10 minutach bez dyktowania.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Język") {
                Picker("Język dyktowania", selection: $languageMode) {
                    Text("Automatycznie (polski i angielski)").tag(LanguageMode.auto)
                    Text("Polski").tag(LanguageMode.polish)
                    Text("Angielski").tag(LanguageMode.english)
                }
                .onChange(of: languageMode) { _, mode in
                    SharedStore.appGroup().languageMode = mode
                }
            }

            Section("Jak włączyć klawiaturę") {
                Text("1. Ustawienia > Ogólne > Klawiatura > Klawiatury > Dodaj nową klawiaturę > Captylo.")
                Text("2. Stuknij Captylo na liście i włącz „Pozwól na pełny dostęp”. Bez niego klawiatura nie połączy się z aplikacją.")
                Text("3. Podczas pisania przełącz klawiaturę ikoną globu i stuknij mikrofon.")
                Button("Otwórz Ustawienia") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            Section("Konto") {
                if let info = account.info {
                    Text(info.email)
                    Text(account.isPro ? String(localized: "Plan: Pro") : String(localized: "Plan: Free"))
                        .foregroundStyle(.secondary)
                }
                if !account.isPro {
                    Text("Klawiatura Captylo działa z kontem Captylo Pro.")
                        .foregroundStyle(.secondary)
                }
                Button("Wyloguj", role: .destructive) {
                    session.end()
                    Task { await account.signOut() }
                }
            }
        }
        .task {
            await account.refresh()
        }
    }

    private var statusText: String {
        switch session.status {
        case .off: return String(localized: "Wyłączona")
        case .ready: return String(localized: "Gotowa, czeka na klawiaturę")
        case .listening: return String(localized: "Słucham…")
        case .transcribing: return String(localized: "Przepisuję…")
        }
    }
}
