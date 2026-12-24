import SwiftUI
import UIKit

@MainActor
struct HomeView: View {
    let model: SpeechModel
    let session: DictationSession
    @Binding var openedFromKeyboard: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var areSpokenEditsOn = SharedStore.appGroup().areSpokenEditsOn
    @State private var areWordHabitsOn = SharedStore.appGroup().areWordHabitsOn
    @State private var areHabitsForgotten = false
    @State private var isSpokenEmojiOn = SharedStore.appGroup().isSpokenEmojiOn
    @State private var textStyle = SharedStore.appGroup().textStyle
    @State private var isAutocorrectOn = SharedStore.appGroup().isAutocorrectOn

    var body: some View {
        Form {
            if openedFromKeyboard, session.isRunning {
                Section {
                    Label("Dyktowanie jest włączone", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Wróć do aplikacji, w której piszesz (gest w lewym górnym rogu albo przesunięcie po dolnej krawędzi), i stuknij mikrofon na klawiaturze Captylo.")
                }
            }

            Section("Model mowy") {
                modelStatus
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
                    .disabled(!model.canDictate)
                }
                if let error = session.lastError {
                    Text(error).foregroundStyle(.red)
                }
                Text("Dopóki sesja trwa, Captylo trzyma mikrofon w tle (pomarańczowa kropka), ale słucha tylko wtedy, gdy stukniesz mikrofon na klawiaturze. Nagranie nie opuszcza telefonu. Sesja kończy się sama po 10 minutach bez dyktowania.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Dyktowanie") {
                Toggle("Poprawki głosem", isOn: $areSpokenEditsOn)
                    .onChange(of: areSpokenEditsOn) { _, isOn in
                        SharedStore.appGroup().areSpokenEditsOn = isOn
                    }
                Text("Powiedz „a nie, jednak na dziesiątą” albo „zmień poprzednie zdanie na…”, a tekst sam się zmieni. Usuń zaraz po zmianie przywraca to, co powiedziano.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Emoji głosem") {
                Toggle("Zamieniaj nazwy na emoji", isOn: $isSpokenEmojiOn)
                    .onChange(of: isSpokenEmojiOn) { _, isOn in
                        SharedStore.appGroup().isSpokenEmojiOn = isOn
                    }
                NavigationLink("Lista haseł") {
                    List(SpokenEmoji.all) { item in
                        LabeledContent {
                            Text(verbatim: item.emoji)
                        } label: {
                            Text(verbatim: item.example)
                            Text(verbatim: (item.phrases.dropFirst() + item.names.map { "emoji \($0)" }).joined(separator: ", "))
                        }
                    }
                    .navigationTitle("Emoji głosem")
                }
                Text("Powiedz „wink”, a wstawi się 😉, powiedz „smiley”, a wstawi się 🙂. Własne hasło dodasz w Słowniku: u góry emoji, pod nim słowo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Styl tekstu") {
                Picker("Styl dyktowania", selection: $textStyle) {
                    ForEach(TextStyle.allCases, id: \.self) { style in
                        Text(verbatim: style.name).tag(style)
                    }
                }
                .onChange(of: textStyle) { _, style in
                    SharedStore.appGroup().textStyle = style
                }
                Text("Podyktowany tekst od razu dostaje wybrany ton. Styl zmienisz też przyciskiem Aa na klawiaturze, a zaznaczony tekst przerobisz, stukając „Formalny” lub „Luźny” nad klawiszami. Usuń zaraz po zmianie przywraca poprzedni tekst. Działa na telefonie, bez internetu, wymaga Apple Intelligence (iPhone 15 Pro lub nowszy, iOS 26). Po polsku model bywa niedokładny, więc sprawdź tekst przed wysłaniem.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Słownik") {
                NavigationLink("Twoje słowa") {
                    DictionaryScreen()
                }
                Text("Naucz Captylo pisać nazwy po swojemu: popraw podyktowane słowo i stuknij „Zapamiętaj” nad klawiaturą Captylo albo dodaj regułę tutaj.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Pisanie") {
                Toggle("Autokorekta (polski i angielski)", isOn: $isAutocorrectOn)
                    .onChange(of: isAutocorrectOn) { _, isOn in
                        SharedStore.appGroup().isAutocorrectOn = isOn
                    }
                Text("Poprawia słowo po spacji lub znaku. Usuń zaraz po poprawce przywraca to, co wpisano, i zapamiętuje to słowo.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Twoje częste słowa") {
                Toggle("Podpowiadaj najpierw moje słowa", isOn: $areWordHabitsOn)
                    .onChange(of: areWordHabitsOn) { _, isOn in
                        SharedStore.appGroup().areWordHabitsOn = isOn
                    }
                Button("Zapomnij moje słowa", role: .destructive) {
                    SharedStore.appGroup().habitsCleared = .now
                    areHabitsForgotten = true
                }
                if areHabitsForgotten {
                    Text("Klawiatura zapomni je, gdy otworzysz ją następnym razem.")
                }
                Text("Klawiatura liczy słowa, które w niej piszesz, i te najczęstsze podpowiada pierwsze. Zapisuje same słowa, bez zdań, i tylko na tym telefonie. Działa razem z autokorektą.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Jak włączyć klawiaturę") {
                Text("1. Ustawienia > Ogólne > Klawiatura > Klawiatury > Dodaj nową klawiaturę > Captylo.")
                Text("2. Stuknij Captylo na liście i włącz „Pozwól na pełny dostęp”. Bez niego klawiatura nie połączy się z aplikacją.")
                Text("3. Podczas pisania przełącz klawiaturę ikoną globu i stuknij mikrofon.")
                Text("Polskie litery: przytrzymaj a, c, e, l, n, o, s lub z. Ź wpiszesz też, przytrzymując x.")
                Button("Otwórz Ustawienia") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // The keyboard may have changed it meanwhile.
            if phase == .active { textStyle = SharedStore.appGroup().textStyle }
        }
        .onChange(of: model.isBusy, initial: true) { _, busy in
            // A locked phone would suspend the app and pause the download.
            UIApplication.shared.isIdleTimerDisabled = busy
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        switch model.stage {
        case .missing:
            Text("Mowę rozpoznaje model na tym iPhonie, bez internetu i bez konta. Trzeba go raz pobrać (około 630 MB, najlepiej przez Wi-Fi).")
            Button("Pobierz model mowy") { model.load() }
        case .downloading(let megabytes):
            ProgressView(value: Double(min(megabytes, SpeechModel.downloadSize)), total: Double(SpeechModel.downloadSize)) {
                if megabytes == 0 {
                    Text("Łączę się z serwerem…")
                } else {
                    Text("Pobrano \(megabytes) z \(SpeechModel.downloadSize) MB")
                }
            }
            if model.isStalled {
                Text("Od 20 sekund nic się nie pobiera. Wyłącz VPN lub blokadę reklam, zmień sieć (Wi-Fi albo dane komórkowe) i spróbuj ponownie.")
                    .foregroundStyle(.red)
                Button("Spróbuj ponownie") { model.restart() }
            }
            Text("Nie zamykaj aplikacji. Przerwane pobieranie można dokończyć później.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .preparing:
            HStack(spacing: 10) {
                ProgressView()
                Text("Przygotowuję model mowy. Za pierwszym razem może to potrwać kilka minut.")
            }
        case .ready:
            Label("Gotowy, działa bez internetu", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Text("Nie udało się pobrać lub uruchomić modelu mowy. Sprawdź internet i wolne miejsce.")
                .foregroundStyle(.red)
            if let reason = model.failureReason {
                Text(reason)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("Spróbuj ponownie") { model.load() }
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
