import SwiftUI
import UIKit

/// "Wspólne słowa" on the iPhone. The Mac connects the server first and shows the code.
@MainActor
struct WordSyncSection: View {
    let words: SharedWords
    @State private var confirmsDisconnect = false
    @State private var badCode = false

    var body: some View {
        let sync = words.sync
        Section {
            if let server = sync.server {
                LabeledContent("Serwer", value: server.host() ?? "")
                if let date = sync.syncedAt {
                    LabeledContent("Ostatnia synchronizacja", value: date.formatted(.dateTime.day().month().hour().minute().locale(AppLocale.current)))
                }
                Button("Synchronizuj teraz") { Task { await sync.sync() } }
                    .disabled(sync.isSyncing)
                Button("Odłącz", role: .destructive) { confirmsDisconnect = true }
                    .confirmationDialog("Odłączyć tego iPhone'a?", isPresented: $confirmsDisconnect, titleVisibility: .visible) {
                        Button("Odłącz", role: .destructive) { Task { await words.disconnect() } }
                    } message: {
                        Text("Dane na serwerze i na Macu zostaną. Z telefonu znikną teksty z Maca.")
                    }
            } else {
                Text("Na Macu otwórz Bogactwo słów, połącz serwer w panelu Wspólne słowa i stuknij Połącz iPhone'a. Potem zeskanuj kod aparatem tego telefonu.")
                Button("Wklej kod z Maca") {
                    badCode = false
                    guard let link = try? SyncLink(text: UIPasteboard.general.string ?? "") else {
                        badCode = true
                        return
                    }
                    Task { await sync.connect(link) }
                }
                .disabled(sync.isSyncing)
                if badCode {
                    Text("To nie jest kod połączenia Captylo. Skopiuj go jeszcze raz.").foregroundStyle(.red)
                }
            }
            if sync.isSyncing {
                ProgressView()
            } else if let error = sync.error {
                Text(verbatim: error).foregroundStyle(.red)
            }
        } header: {
            Text("Wspólne słowa")
        } footer: {
            Text("Po połączeniu Captylo zapisuje teksty podyktowane na tym iPhonie i wysyła je na Twój serwer, a stąd pobiera teksty z Maca. Szyfruje je na urządzeniu, a klucz mają tylko Twoje urządzenia. Wcześniejszych dyktowań z telefonu nie ma, bo Captylo ich nie zapisywało.")
        }
    }
}
