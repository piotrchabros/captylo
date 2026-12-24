import SwiftUI
import UIKit

/// What a touch on the keys means.
enum KeyEvent {
    /// Lowercase: the model applies shift, because its state is newer than the drawn one when
    /// two touches overlap ("Ab" typed fast).
    case insert(String)
    case emoji(String)
    case shift
    case page(KeyPage)
    case globe
    case space
    case newline
    case deleteDown
    case deleteUp
}

struct KeyGrid: UIViewRepresentable {
    let page: KeyPage
    let shift: TypingState.Shift
    let showsGlobe: Bool
    /// Asked at each touch, not passed as a value: the letter before may be typed by that touch.
    let nextLetters: @MainActor () -> [String: Double]?
    let onEvent: @MainActor (KeyEvent) -> Void

    func makeUIView(context: Context) -> KeyGridView {
        KeyGridView()
    }

    func updateUIView(_ view: KeyGridView, context: Context) {
        view.onEvent = onEvent
        view.nextLetters = nextLetters
        view.show(page: page, shift: shift, showsGlobe: showsGlobe)
    }
}

/// All keys in one view that handles the touches itself: fast typing overlaps touches (the next
/// key goes down before the last one is up), and separate buttons lose letters then.
final class KeyGridView: UIView {
    private struct Press {
        var index: Int
        /// The bubble's texts and frames; one item until a long press opens the alternates.
        var items: [String] = []
        var frames: [CGRect] = []
        var selected = 0
        var bubble: BubbleView?
        var hold: Task<Void, Never>?
    }

    private static let holdDelay: Duration = .milliseconds(300)
    /// How far a finger may leave its key before the press moves to the next key.
    private static let slack = KeyLayout.reach

    var onEvent: (@MainActor (KeyEvent) -> Void)?
    var nextLetters: (@MainActor () -> [String: Double]?)?

    private var page = KeyPage.letters
    private var shift = TypingState.Shift.off
    private var showsGlobe = false
    private var layout = KeyLayout(page: .letters, size: .zero, showsGlobe: false)
    private var keyViews: [KeyView] = []
    private var presses: [UITouch: Press] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        // iOS drops touches on fully clear parts of a keyboard: the gaps between keys must count.
        backgroundColor = UIColor.gray.withAlphaComponent(0.01)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(page: KeyPage, shift: TypingState.Shift, showsGlobe: Bool) {
        let samePlaces = page == self.page && showsGlobe == self.showsGlobe
        guard !samePlaces || shift != self.shift else { return }
        self.page = page
        self.shift = shift
        self.showsGlobe = showsGlobe
        if samePlaces {
            styleKeys()
        } else {
            rebuild()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let fresh = KeyLayout(page: page, size: bounds.size, showsGlobe: showsGlobe)
        if fresh != layout {
            rebuild()
        }
    }

    private func rebuild() {
        dropPresses()
        layout = KeyLayout(page: page, size: bounds.size, showsGlobe: showsGlobe)
        keyViews.forEach { $0.removeFromSuperview() }
        keyViews = layout.keys.enumerated().map { index, key in
            let view = KeyView(frame: key.face)
            view.onActivate = { [weak self] in self?.activate(index) }
            addSubview(view)
            return view
        }
        styleKeys()
    }

    private func styleKeys() {
        for (view, key) in zip(keyViews, layout.keys) {
            view.show(key.kind, shift: shift)
        }
        for (touch, press) in presses where press.items.count == 1 {
            showBubble(touch, items: press.items)
        }
    }

    // MARK: Touches

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        bounds.contains(point) ? self : nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            // The next key is down, so the letters still held are done.
            for (other, press) in presses where layout.keys[press.index].character != nil {
                finish(other, commit: true)
            }
            let odds = page == .letters ? nextLetters?() : nil
            guard let index = layout.index(at: touch.location(in: self), odds: odds) else { continue }
            switch layout.keys[index].kind {
            case .shift:
                onEvent?(.shift)
            case .page(let page):
                onEvent?(.page(page))
            case .delete:
                begin(touch, index)
                onEvent?(.deleteDown)
            case .character, .globe, .space, .newline:
                begin(touch, index)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let press = presses[touch], layout.keys[press.index].character != nil else { continue }
            let point = touch.location(in: self)
            if press.items.count > 1 {
                let nearest = press.frames.indices.min { abs(press.frames[$0].midX - point.x) < abs(press.frames[$1].midX - point.x) }
                if let nearest, nearest != press.selected {
                    presses[touch]?.selected = nearest
                    press.bubble?.select(nearest)
                }
            } else if !layout.keys[press.index].cell.insetBy(dx: -Self.slack, dy: -Self.slack).contains(point),
                      let index = layout.index(at: point), index != press.index, layout.keys[index].character != nil {
                finish(touch, commit: false)
                begin(touch, index)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            finish(touch, commit: true)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            finish(touch, commit: false)
        }
    }

    private func begin(_ touch: UITouch, _ index: Int) {
        presses[touch] = Press(index: index)
        keyViews[index].isPressed = true
        guard let character = layout.keys[index].character else { return }
        showBubble(touch, items: [character])
        let alternates = KeyLayout.alternates(for: character)
        guard !alternates.isEmpty else { return }
        presses[touch]?.hold = Task { [weak self] in
            try? await Task.sleep(for: Self.holdDelay)
            guard let self, !Task.isCancelled else { return }
            self.showBubble(touch, items: alternates + [character])
        }
    }

    private func finish(_ touch: UITouch, commit: Bool) {
        guard let press = presses.removeValue(forKey: touch) else { return }
        press.hold?.cancel()
        press.bubble?.removeFromSuperview()
        keyViews[press.index].isPressed = false
        let kind = layout.keys[press.index].kind
        if kind == .delete {
            onEvent?(.deleteUp)
            return
        }
        guard commit else { return }
        switch kind {
        case .character: onEvent?(.insert(press.items[press.selected]))
        case .globe: onEvent?(.globe)
        case .space: onEvent?(.space)
        case .newline: onEvent?(.newline)
        case .shift, .page, .delete: break
        }
    }

    private func dropPresses() {
        for touch in Array(presses.keys) {
            finish(touch, commit: false)
        }
    }

    /// VoiceOver's double tap.
    private func activate(_ index: Int) {
        guard layout.keys.indices.contains(index) else { return }
        switch layout.keys[index].kind {
        case .character(let text): onEvent?(.insert(text))
        case .shift: onEvent?(.shift)
        case .page(let page): onEvent?(.page(page))
        case .globe: onEvent?(.globe)
        case .space: onEvent?(.space)
        case .newline: onEvent?(.newline)
        case .delete:
            onEvent?(.deleteDown)
            onEvent?(.deleteUp)
        }
    }

    private func cased(_ text: String) -> String {
        page == .letters && shift != .off ? text.uppercased() : text
    }

    private func showBubble(_ touch: UITouch, items: [String]) {
        guard let press = presses[touch] else { return }
        press.bubble?.removeFromSuperview()
        let frames = KeyLayout.bubble(count: items.count, over: layout.keys[press.index].face, in: bounds.width)
        let bubble = BubbleView(items: items.map(cased), frames: frames)
        addSubview(bubble)
        presses[touch]?.items = items
        presses[touch]?.frames = frames
        presses[touch]?.selected = 0
        presses[touch]?.bubble = bubble
    }
}

private enum KeyColor {
    static let letter = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white
    }
    static let function = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.67, green: 0.69, blue: 0.73, alpha: 1)
    }
}

/// One drawn key. The grid handles the touches.
private final class KeyView: UIView {
    var onActivate: (() -> Void)?
    var isPressed = false {
        didSet { updateColor() }
    }

    private let label = UILabel()
    private let icon = UIImageView()
    private var isFunction = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 6
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 6).cgPath
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        icon.contentMode = .center
        icon.tintColor = .label
        for view in [label, icon] {
            view.frame = bounds
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    func show(_ kind: Key.Kind, shift: TypingState.Shift) {
        var text: String?
        var symbol: String?
        isFunction = true
        switch kind {
        case .character(let character):
            isFunction = false
            text = shift != .off ? character.uppercasedLetter : character
            accessibilityLabel = text
        case .space:
            isFunction = false
            text = String(localized: "spacja")
            accessibilityLabel = text
        case .page(let page):
            switch page {
            case .letters:
                text = "ABC"
                accessibilityLabel = String(localized: "Litery")
            case .numbers, .symbols:
                text = page == .numbers ? "123" : "#+="
                accessibilityLabel = String(localized: "Cyfry i znaki")
            case .emoji:
                symbol = "face.smiling"
                accessibilityLabel = String(localized: "Emoji")
            }
        case .shift:
            symbol = shift == .off ? "shift" : shift == .on ? "shift.fill" : "capslock.fill"
            accessibilityLabel = String(localized: "Wielkie litery")
        case .delete:
            symbol = "delete.left"
            accessibilityLabel = String(localized: "Usuń")
        case .globe:
            symbol = "globe"
            accessibilityLabel = String(localized: "Następna klawiatura")
        case .newline:
            symbol = "return"
            accessibilityLabel = String(localized: "Nowa linia")
        }
        label.text = text
        let isLetter = !isFunction && kind != .space
        label.font = .systemFont(ofSize: isLetter ? 23 : 16, weight: .regular)
        icon.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18)) }
        updateColor()
    }

    private func updateColor() {
        backgroundColor = isFunction == isPressed ? KeyColor.letter : KeyColor.function
    }
}

private extension String {
    /// "a" -> "A"; "zł" and marks stay.
    var uppercasedLetter: String { count == 1 ? uppercased() : self }
}

/// The pressed letter above the finger, or the letters of a long press.
private final class BubbleView: UIView {
    private var labels: [UILabel] = []

    init(items: [String], frames: [CGRect]) {
        let whole = frames.dropFirst().reduce(frames.first ?? .zero) { $0.union($1) }
        super.init(frame: whole)
        isUserInteractionEnabled = false
        backgroundColor = KeyColor.letter
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        labels = zip(items, frames).map { item, frame in
            let label = UILabel(frame: frame.offsetBy(dx: -whole.minX, dy: -whole.minY).insetBy(dx: 2, dy: 3))
            label.text = item
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 28)
            label.layer.cornerRadius = 6
            label.layer.masksToBounds = true
            addSubview(label)
            return label
        }
        if items.count > 1 {
            select(0)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func select(_ index: Int) {
        for (position, label) in labels.enumerated() {
            label.backgroundColor = position == index ? .systemBlue : .clear
            label.textColor = position == index ? .white : .label
        }
    }
}
