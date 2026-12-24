import SwiftUI
import UniformTypeIdentifiers

/// "Słownik": the rules that turn what the model hears into the user's spelling. The file has the
/// Mac's format, so it can be carried over in both directions.
@MainActor
struct DictionaryScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var dictionary = Self.load()
    @State private var editedRule: ReplacementRule?
    @State private var isImporting = false
    @State private var importMessage: String?

    var body: some View {
        Form {
            Section {
                ForEach(dictionary.data.replacements) { rule in
                    Button {
                        editedRule = rule
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: rule.replacement)
                                .foregroundStyle(.primary)
                            Text(verbatim: rule.triggers.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    for id in offsets.map({ dictionary.data.replacements[$0].id }) {
                        dictionary.removeRule(id)
                    }
                }
                Button("Dodaj słowo", systemImage: "plus") {
                    editedRule = ReplacementRule(triggers: [], replacement: "")
                }
            } footer: {
                Text("U góry pisownia, pod nią to, co Captylo słyszy. Gdy usłyszy taką formę jako całe słowo, wstawi Twoją pisownię.")
            }

            Section {
                Button("Importuj z pliku", systemImage: "square.and.arrow.down") {
                    isImporting = true
                }
                if !dictionary.data.replacements.isEmpty {
                    ShareLink("Eksportuj", item: SharedSession.dictionaryURL)
                }
                if let message = importMessage ?? dictionary.saveError {
                    Text(message)
                }
            } footer: {
                Text("Na Macu: Słownik > Eksportuj JSON, potem prześlij plik na telefon, na przykład przez AirDrop. Import dodaje reguły i niczego nie usuwa.")
            }
        }
        .navigationTitle("Słownik")
        .sheet(item: $editedRule) { rule in
            RuleEditor(rule: rule, dictionary: dictionary)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            importFile(result)
        }
        .onChange(of: scenePhase) { _, phase in
            // The keyboard may have added a rule in another app. Not under an open editor.
            if phase == .active, editedRule == nil {
                dictionary = Self.load()
            }
        }
    }

    private static func load() -> DictionaryStore {
        DictionaryStore(fileURL: SharedSession.dictionaryURL, paragraphs: false)
    }

    private func importFile(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            let added = try dictionary.importJSON(from: url)
            importMessage = String(localized: "Zaimportowano \(added) nowych pozycji.")
        } catch {
            importMessage = error.localizedDescription
        }
    }
}

@MainActor
private struct RuleEditor: View {
    let rule: ReplacementRule
    let dictionary: DictionaryStore

    @Environment(\.dismiss) private var dismiss
    @State private var replacement: String
    @State private var heard: String
    @State private var error: String?

    init(rule: ReplacementRule, dictionary: DictionaryStore) {
        self.rule = rule
        self.dictionary = dictionary
        _replacement = State(initialValue: rule.replacement)
        _heard = State(initialValue: rule.triggers.joined(separator: ", "))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Jak ma być zapisane") {
                    TextField("np. Captylo", text: $replacement)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    TextField("np. kap tylo, kaptilo", text: $heard, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Co słyszy Captylo")
                } footer: {
                    Text("Najprościej podyktuj tu to słowo kilka razy klawiaturą Captylo, każde osobno. Kilka form możesz też wpisać po przecinku.")
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle("Słowo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Anuluj") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Zapisz", action: save)
                }
            }
        }
    }

    private func save() {
        let forms = DictionaryTeaching.heardForms(heard)
        error = dictionary.upsert(ReplacementRule(id: rule.id, triggers: forms, replacement: replacement))
        if error == nil {
            dismiss()
        }
    }
}
