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
            if !isBusy, !isMessage, model.selection != nil {
                styles(TextStyle.rewriting, picked: nil)
            } else if !isBusy, model.isChoosingStyle {
                styles(TextStyle.allCases, picked: model.style)
            } else if let offer = model.offer, !isBusy {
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

            if model.canStyle, !isBusy, model.selection == nil {
                Button {
                    model.styleButtonTapped()
                } label: {
                    Image(systemName: "textformat")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(model.style == .plain ? Color.primary : Color.accentColor)
                        .frame(width: 40, height: 38)
                        .touchable()
                }
                .accessibilityLabel(Text("Styl tekstu"))
                .accessibilityValue(Text(verbatim: model.style.name))
            }

            Button {
                model.micTapped()
            } label: {
                ZStack {
                    Capsule()
                        .fill(isListening ? Color.red : Color.accentColor)
                    if model.display == .transcribing || model.display == .rewriting {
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
        .buttonStyle(KeyButtonStyle())
    }

    /// The tones to pick from: for the selected text, or for every take.
    private func styles(_ styles: [TextStyle], picked: TextStyle?) -> some View {
        HStack(spacing: 4) {
            ForEach(styles, id: \.self) { style in
                Button {
                    model.styleTapped(style)
                } label: {
                    Text(verbatim: style.name)
                        .font(.callout)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(style == picked ? Color.accentColor.opacity(0.25) : Color(uiColor: KeyColor.function), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.primary)
                .accessibilityAddTraits(style == picked ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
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
        case .rewriting:
            Text("Zmieniam styl…")
        case .message(let text):
            Text(text)
        }
    }

    private var isListening: Bool {
        if case .listening = model.display { return true }
        return false
    }

    /// An answer to the last tap comes before the styles of a selection.
    private var isMessage: Bool {
        if case .message = model.display { return true }
        return false
    }

    private var isBusy: Bool {
        isListening || model.display == .transcribing || model.display == .rewriting
    }

    /// "0:07", minutes and seconds.
    static func elapsed(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Every button of the keyboard. A style of its own, because the system's "Kształty przycisków"
/// (Button Shapes) pads the default one: the emoji row then grew wider than the screen and lost
/// its ABC and delete.
struct KeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

extension View {
    /// Takes touches on the whole frame: iOS drops them on fully clear parts of a keyboard.
    func touchable() -> some View {
        background(Color.gray.opacity(0.01)).contentShape(Rectangle())
    }
}
