import SwiftUI

/// The dictation bar (status, cancel, mic) above a full letter keyboard, so the mic is always
/// one tap away while typing.
@MainActor
struct KeyboardView: View {
    static let barHeight: CGFloat = 50

    let model: KeyboardModel

    var body: some View {
        VStack(spacing: 0) {
            bar
                .frame(height: Self.barHeight)
            if model.typing.page == .emoji {
                EmojiPanel { model.handle($0) }
            } else {
                KeyGrid(
                    page: model.typing.page, shift: model.typing.shift, showsGlobe: model.showsGlobe,
                    nextLetters: { model.nextLetters() }, onEvent: { model.handle($0) }
                )
                // The top row's letter bubbles rise over the bar.
                .zIndex(1)
            }
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            if let offer = model.offer, !isBusy {
                teaching(offer)
            } else if model.suggestions.isEmpty || isBusy {
                status
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                suggestions
            }

            if isBusy {
                Button {
                    model.cancelTapped()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 38)
                        .background(.thinMaterial, in: Capsule())
                }
                .foregroundStyle(.primary)
                .accessibilityLabel(Text("Anuluj"))
            }

            Button {
                model.micTapped()
            } label: {
                ZStack {
                    Capsule()
                        .fill(isListening ? Color.red : Color.accentColor)
                    if model.display == .transcribing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: isListening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 84, height: 38)
            }
            .accessibilityLabel(isListening ? Text("Zakończ dyktowanie") : Text("Dyktuj"))
        }
        .padding(.horizontal, 8)
    }

    /// Asks whether to keep the user's fix of a dictated word for every later take.
    private func teaching(_ offer: TermCorrection) -> some View {
        HStack(spacing: 4) {
            Button {
                model.offerAccepted()
            } label: {
                Text("Zapamiętaj: \(offer.misheard) → \(offer.correct)")
                    .font(.callout)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(Color.accentColor.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            Button {
                model.offerDeclined()
            } label: {
                Image(systemName: "xmark")
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Nie zapamiętuj"))
        }
        .foregroundStyle(.primary)
    }

    /// Up to three words; the one the next space puts in is filled.
    private var suggestions: some View {
        HStack(spacing: 4) {
            ForEach(model.suggestions, id: \.self) { word in
                Button {
                    model.suggestionTapped(word)
                } label: {
                    Text(verbatim: word)
                        .font(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(word == model.correction ? Color.accentColor.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity)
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

    /// "0:07", minutes and seconds.
    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
