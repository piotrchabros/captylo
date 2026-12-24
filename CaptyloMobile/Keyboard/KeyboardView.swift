import SwiftUI

/// A dictation keyboard: language chip, a big mic, then globe, space, delete and return. For
/// typing letters the user switches to another keyboard with the globe.
@MainActor
struct KeyboardView: View {
    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(model.languageMode.shortLabel) {
                    model.cycleLanguage()
                }
                .font(.footnote.weight(.semibold))
                .frame(minWidth: 52, minHeight: 32)
                .background(.thinMaterial, in: Capsule())
                .accessibilityLabel(Text("Język dyktowania"))

                Spacer(minLength: 8)
                status
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 8)

                Button {
                    model.cancelTapped()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 52, height: 32)
                        .background(.thinMaterial, in: Capsule())
                }
                .opacity(isBusy ? 1 : 0)
                .disabled(!isBusy)
                .accessibilityLabel(Text("Anuluj"))
            }

            Button {
                model.micTapped()
            } label: {
                ZStack {
                    Circle()
                        .fill(isListening ? Color.red : Color.accentColor)
                        .frame(width: 76, height: 76)
                    if model.display == .transcribing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: isListening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .accessibilityLabel(isListening ? Text("Zakończ dyktowanie") : Text("Dyktuj"))

            HStack(spacing: 6) {
                if model.showsGlobe {
                    key(systemImage: "globe", label: Text("Następna klawiatura")) {
                        model.nextKeyboard()
                    }
                    .frame(width: 52)
                }
                Button {
                    model.insertSpace()
                } label: {
                    Text("spacja")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 8))
                }
                .foregroundStyle(.primary)
                Image(systemName: "delete.left")
                    .frame(width: 52, height: 44)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in model.startDeleting() }
                            .onEnded { _ in model.stopDeleting() }
                    )
                    .accessibilityLabel(Text("Usuń"))
                    .accessibilityAddTraits(.isButton)
                key(systemImage: "return", label: Text("Nowa linia")) {
                    model.insertReturn()
                }
                .frame(width: 52)
            }
        }
        .padding(8)
    }

    @ViewBuilder
    private var status: some View {
        switch model.display {
        case .needsFullAccess:
            Text("Włącz „Pozwól na pełny dostęp” dla klawiatury Captylo w Ustawieniach.")
        case .needsSession:
            Text("Stuknij mikrofon, aby włączyć dyktowanie w aplikacji Captylo.")
        case .ready:
            Text("Stuknij i mów")
        case .listening(let since):
            TimelineView(.periodic(from: since, by: 1)) { context in
                Text("Słucham… \(Self.elapsed(from: since, to: context.date))")
            }
        case .transcribing:
            Text("Przepisuję…")
        case .message(let text):
            Text(text)
        }
    }

    private var isListening: Bool {
        if case .listening = model.display { return true }
        return false
    }

    private var isBusy: Bool {
        isListening || model.display == .transcribing
    }

    private func key(systemImage: String, label: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(label)
    }

    /// "0:07", minutes and seconds.
    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
