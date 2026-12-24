import Foundation

/// Darwin notifications between the app and the keyboard: names only, no payload (the data
/// lives in `SharedStore`). Observes the given names for as long as it lives and calls the
/// handler on the main actor.
final class DarwinNotifier: @unchecked Sendable {
    typealias Handler = @MainActor (String) -> Void

    private let handler: Handler

    init(names: [String], handler: @escaping Handler) {
        self.handler = handler
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        for name in names {
            CFNotificationCenterAddObserver(
                center,
                observer,
                { _, observer, name, _, _ in
                    guard let observer, let name else { return }
                    let notifier = Unmanaged<DarwinNotifier>.fromOpaque(observer).takeUnretainedValue()
                    notifier.deliver(name.rawValue as String)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }

    static func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }

    private func deliver(_ name: String) {
        let handler = handler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                handler(name)
            }
        }
    }
}
