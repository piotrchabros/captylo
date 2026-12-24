import SwiftUI
import UIKit

/// The Captylo keyboard extension's entry point (`NSExtensionPrincipalClass`).
final class KeyboardViewController: UIInputViewController {
    /// The bar plus four rows of keys; lower rows when the phone is on its side.
    private static let height = KeyboardView.barHeight + 4 * 54
    private static let compactHeight = KeyboardView.barHeight + 4 * 38

    private var heightConstraint: NSLayoutConstraint?
    private lazy var model = KeyboardModel(store: SharedStore.appGroup())

    override func viewDidLoad() {
        super.viewDidLoad()
        model.actions = KeyboardActions(
            insert: { [weak self] text in self?.textDocumentProxy.insertText(text) },
            deleteBackward: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            textBefore: { [weak self] in self?.textDocumentProxy.documentContextBeforeInput },
            textAfter: { [weak self] in self?.textDocumentProxy.documentContextAfterInput },
            selectedText: { [weak self] in self?.textDocumentProxy.selectedText },
            allowsCorrection: { [weak self] in self?.allowsCorrection ?? false },
            capitalization: { [weak self] in self?.capitalization ?? .none },
            nextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            openApp: { [weak self] in
                guard let self else { return false }
                return HostAppOpener.open(SharedSession.startURL, from: self)
            },
            hasFullAccess: { [weak self] in self?.hasFullAccess ?? false }
        )

        // `@Sendable`: the system does not promise to call back on the main thread.
        requestSupplementaryLexicon { @Sendable [weak model] lexicon in
            // Read on the main actor, where UIKit keeps the entries; nobody changes them.
            nonisolated(unsafe) let lexicon = lexicon
            Task { @MainActor in model?.addNames(lexicon.entries.map { $0.documentText }) }
        }

        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        let height = host.view.heightAnchor.constraint(equalToConstant: Self.height)
        height.priority = UILayoutPriority(999)
        heightConstraint = height
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])
        host.didMove(toParent: self)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        model.showsGlobe = needsInputModeSwitchKey
        let height = traitCollection.verticalSizeClass == .compact ? Self.compactHeight : Self.height
        if heightConstraint?.constant != height {
            heightConstraint?.constant = height
        }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        model.textDidChange()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        model.textDidChange()
    }

    private var capitalization: TypingState.Capitalization {
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: return .none
        case .words: return .words
        case .allCharacters: return .all
        default: return .sentences
        }
    }

    private var allowsCorrection: Bool {
        if (textDocumentProxy.autocorrectionType ?? .default) == .no { return false }
        switch textDocumentProxy.keyboardType ?? .default {
        case .emailAddress, .URL: return false
        default: return true
        }
    }

    private var startsWithNumbers: Bool {
        switch textDocumentProxy.keyboardType ?? .default {
        case .numberPad, .decimalPad, .numbersAndPunctuation: return true
        default: return false
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.appear(startsWithNumbers: startsWithNumbers)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // The system's edge gestures hold back touches at the sides: "q", "a" and "p" would lag.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.disappear()
    }
}
