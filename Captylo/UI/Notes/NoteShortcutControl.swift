import SwiftUI

/// The shortcut of one note next to its title: "Dodaj skrót", or the combo with a button that
/// removes it. A click captures the next combo (Esc or another click cancels); every Captylo
/// shortcut is paused meanwhile.
@MainActor
struct NoteShortcutControl: View {
    let note: NoteRecord
    let shortcuts: NoteShortcuts
    @Binding var error: String?

    @State private var capture = HotkeyCaptureModel()
    @State private var isSaving = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if capture.isCapturing {
                    cancel()
                } else {
                    begin()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                    Text(verbatim: title)
                }
            }
            .buttonStyle(.glass(capture.isCapturing ? .accent : .neutral, size: .small, shape: .capsule))
            .fixedSize()
            .help(Text("Skrót, który wkleja tę notatkę w aktywne pole tekstowe dowolnej aplikacji"))
            .accessibilityLabel(Text("Skrót notatki"))
            .accessibilityValue(Text(verbatim: title))
            if note.shortcut != nil, !capture.isCapturing {
                ToolIconButton("xmark", label: Text("Usuń skrót"), size: GlassTokens.Size.buttonHeightSmall) {
                    remove()
                }
            }
        }
        .disabled(isSaving)
        .onDisappear {
            cancel()
        }
    }

    private var title: String {
        if capture.isCapturing {
            return capture.preview?.displayName ?? String(localized: "Naciśnij skrót...")
        }
        return note.shortcut?.displayName ?? String(localized: "Dodaj skrót")
    }

    private func begin() {
        error = nil
        shortcuts.setPaused(true)
        capture.begin { outcome in
            switch outcome {
            case .captured(let hotkey):
                assign(hotkey)
            case .cancelled:
                cancel()
            }
        }
    }

    private func cancel() {
        guard capture.isCapturing else { return }
        capture.end()
        shortcuts.setPaused(false)
    }

    /// The shortcuts stay paused until the combo is checked and saved.
    private func assign(_ hotkey: Hotkey) {
        capture.end()
        isSaving = true
        Task {
            error = await shortcuts.assign(hotkey, to: note.id)
            shortcuts.setPaused(false)
            isSaving = false
        }
    }

    private func remove() {
        isSaving = true
        Task {
            error = await shortcuts.remove(from: note.id)
            isSaving = false
        }
    }
}
