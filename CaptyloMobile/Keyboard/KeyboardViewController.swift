import SwiftUI
import UIKit

/// The Captylo keyboard extension's entry point (`NSExtensionPrincipalClass`).
final class KeyboardViewController: UIInputViewController {
    private static let height: CGFloat = 220

    private lazy var model = KeyboardModel(store: SharedStore.appGroup())

    override func viewDidLoad() {
        super.viewDidLoad()
        model.actions = KeyboardActions(
            insert: { [weak self] text in self?.textDocumentProxy.insertText(text) },
            deleteBackward: { [weak self] in self?.textDocumentProxy.deleteBackward() },
            textBefore: { [weak self] in self?.textDocumentProxy.documentContextBeforeInput },
            nextKeyboard: { [weak self] in self?.advanceToNextInputMode() },
            openApp: { [weak self] in
                guard let self else { return false }
                return HostAppOpener.open(SharedSession.startURL, from: self)
            },
            hasFullAccess: { [weak self] in self?.hasFullAccess ?? false }
        )

        let host = UIHostingController(rootView: KeyboardView(model: model))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        let height = host.view.heightAnchor.constraint(equalToConstant: Self.height)
        height.priority = UILayoutPriority(999)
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.appear()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.disappear()
    }
}
