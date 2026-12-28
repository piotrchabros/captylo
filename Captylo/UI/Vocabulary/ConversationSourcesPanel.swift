import SwiftUI

/// "Rozmowy": the services Captylo reads the user's recorded conversations from.
@MainActor
struct ConversationSourcesPanel: View {
    let sync: ConversationSync
    @State private var address = ""

    var body: some View {
        @Bindable var store = sync.store
        GlassPanel(spacing: 14) {
            GlassSectionHeader("Rozmowy", systemImage: "person.wave.2") {
                if !store.connections.isEmpty {
                    Button("Sprawdź teraz") { Task { await sync.sync() } }
                        .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                        .disabled(sync.isSyncing)
                }
            }
            ForEach(store.connections) { connection in
                row(connection)
            }
            if sync.isConnecting {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    caption("Dokończ logowanie w przeglądarce.")
                    Spacer(minLength: 8)
                    Button("Anuluj") { sync.cancelConnecting() }
                        .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                }
            } else {
                HStack(spacing: 10) {
                    if !store.connections.contains(where: { $0.kind == .pocket }) {
                        Button("Połącz Pocket") { sync.connectPocket() }
                            .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                    }
                    TextField("Adres kalendarza Cal.diy", text: $address)
                        .textFieldStyle(.glass)
                        .onSubmit(connectCalendar)
                    Button("Połącz kalendarz", action: connectCalendar)
                        .buttonStyle(.glass(.neutral, size: .small, shape: .capsule))
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let error = sync.connectError {
                Text(verbatim: error)
                    .font(GlassFont.caption)
                    .foregroundStyle(GlassColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GlassToggleRow(
                "Porady po każdej rozmowie",
                subtitle: "Po nowej rozmowie Captylo wysyła do AI Twoje wypowiedzi, bez słów rozmówców, i pokazuje, co można powiedzieć lepiej.",
                systemImage: "quote.bubble",
                isOn: $store.wantsTips
            )
            if sync.tipsUnavailable {
                caption("Porady wymagają Captylo Pro albo własnego klucza AI w Modelach.")
            }
            caption("Captylo co godzinę pobiera nowe transkrypcje i zapisuje na tym Macu tylko to, co mówisz Ty. Liczą się rozmowy, w których usługa podpisała Twój głos imieniem i nazwiskiem.")
        }
    }

    private func row(_ connection: ConversationConnection) -> some View {
        let conversations = sync.store.conversations.filter { $0.connectionID == connection.id }
        let own = conversations.filter { !$0.text.isEmpty }.count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: connection.title)
                    .font(GlassFont.bodyMedium)
                    .foregroundStyle(GlassColor.textPrimary)
                if let error = sync.errors[connection.id] {
                    Text(verbatim: error)
                        .font(GlassFont.caption)
                        .foregroundStyle(GlassColor.textPrimary)
                } else {
                    caption("Rozmowy z Twoim głosem: \(own) z \(conversations.count)")
                }
            }
            Spacer(minLength: 8)
            if sync.isSyncing {
                ProgressView().controlSize(.small)
            }
            Button("Odłącz") { sync.disconnect(connection) }
                .buttonStyle(.plain)
                .font(GlassFont.caption)
                .foregroundStyle(GlassColor.textSecondary)
                .help(Text("Usuwa też rozmowy pobrane z tej usługi."))
        }
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(GlassFont.caption)
            .foregroundStyle(GlassColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func connectCalendar() {
        guard !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        sync.connectCalendar(address)
    }
}
