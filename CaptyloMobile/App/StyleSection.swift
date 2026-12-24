import SwiftUI

/// "Styl tekstu": the tone of every take and the user's own AI key it needs.
@MainActor
struct StyleSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var style = SharedStore.appGroup().textStyle
    @State private var hasKey = AIKey.read() != nil
    @State private var typedKey = ""
    @State private var status: Status?
    @State private var isChecking = false
    @State private var asksToDelete = false

    private struct Status {
        let text: String
        let color: Color
    }

    var body: some View {
        Section("Styl tekstu") {
            Picker("Styl dyktowania", selection: $style) {
                ForEach(TextStyle.allCases, id: \.self) { style in
                    Text(verbatim: style.name).tag(style)
                }
            }
            .disabled(!hasKey)
            .onChange(of: style) { _, style in
                SharedStore.appGroup().textStyle = style
            }
            if hasKey {
                LabeledContent("Klucz AI", value: String(localized: "Zapisany"))
                Button("Sprawdź klucz") {
                    if let key = AIKey.read() { check(key) }
                }
                .disabled(isChecking)
                Button("Usuń klucz", role: .destructive) { asksToDelete = true }
                    .confirmationDialog("Usunąć klucz?", isPresented: $asksToDelete, titleVisibility: .visible) {
                        Button("Usuń klucz", role: .destructive, action: delete)
                    } message: {
                        Text("Bez klucza podyktowany tekst zostaje bez zmian.")
                    }
            } else {
                SecureField("Wklej klucz AI", text: $typedKey)
                    .textContentType(.none)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(save)
                Button("Zapisz klucz", action: save)
                    .disabled(typedKey.isEmpty)
                Link("Skąd wziąć klucz", destination: StyleService.keysURL)
            }
            if isChecking {
                ProgressView()
            } else if let status {
                Text(verbatim: status.text).foregroundStyle(status.color)
            }
            Text("Podyktowany tekst od razu dostaje wybrany ton. Styl zmienisz też przyciskiem Aa na klawiaturze, a zaznaczony tekst przerobisz, stukając „Formalny” lub „Luźny” nad klawiszami. Usuń zaraz po zmianie przywraca poprzedni tekst.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Styl zmienia AI w chmurze, na Twój klucz i Twój koszt. Do chmury idzie tylko tekst, którego styl zmieniasz: podyktowany, gdy styl jest włączony, albo zaznaczony, gdy stukniesz styl. Nagranie zostaje na telefonie. Przy stylu „Bez zmian” nic nie jest wysyłane. Bez internetu tekst wstawi się tak, jak go podyktowano. Klucz jest w pęku kluczy tego telefonu.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            // A style kept from before there was a key must not send texts once there is one.
            if !hasKey { SharedStore.appGroup().textStyle = .plain; style = .plain }
        }
        .onChange(of: scenePhase) { _, phase in
            // The keyboard may have changed it meanwhile.
            if phase == .active { style = SharedStore.appGroup().textStyle }
        }
    }

    private func save() {
        guard let key = AIKey.cleaned(typedKey) else {
            status = Status(text: String(localized: "To nie wygląda na klucz. Wklej go jeszcze raz."), color: .red)
            return
        }
        do {
            try AIKey.save(key)
        } catch {
            status = Status(text: error.localizedDescription, color: .red)
            return
        }
        typedKey = ""
        hasKey = true
        check(key)
    }

    private func delete() {
        do {
            try AIKey.delete()
        } catch {
            status = Status(text: String(localized: "Nie udało się usunąć klucza."), color: .red)
            return
        }
        hasKey = false
        style = .plain
        status = nil
    }

    private func check(_ key: String) {
        isChecking = true
        status = nil
        Task {
            defer { isChecking = false }
            do {
                let (data, response) = try await StyleService.session.data(for: StyleService.keyCheck(key: key))
                try StyleService.readKeyCheck(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
                show(String(localized: "Klucz działa."), .green)
            } catch {
                switch StyleService.Failure(error) {
                case .badKey: show(String(localized: "Ten klucz nie działa. Usuń go i wklej poprawny."), .red)
                case .managementKey: show(String(localized: "To klucz do zarządzania kontem, nie do AI. Usuń go i wklej zwykły klucz API."), .red)
                default: show(String(localized: "Nie udało się sprawdzić klucza. Sprawdź internet i spróbuj ponownie."), .orange)
                }
            }
        }
    }

    private func show(_ text: String, _ color: Color) {
        // The key may be gone by the time the answer comes.
        guard hasKey else { return }
        status = Status(text: text, color: color)
    }
}
