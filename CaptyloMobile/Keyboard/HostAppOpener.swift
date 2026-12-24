import UIKit

/// A keyboard's `extensionContext.open` always fails, and `UIApplication.open` is marked
/// unavailable to extensions. The application object on the responder chain still opens URLs,
/// so this finds it and calls `openURL:options:completionHandler:` through the runtime. Not
/// public API: shipping dictation keyboards do the same, but App Review may question it, and a
/// future iOS may stop it (then the keyboard says to open the app by hand).
@MainActor
enum HostAppOpener {
    private typealias OpenURL = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void

    static func open(_ url: URL, from responder: UIResponder) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var current: UIResponder? = responder
        while let candidate = current {
            if candidate is UIApplication, candidate.responds(to: selector), let method = candidate.method(for: selector) {
                let openURL = unsafeBitCast(method, to: OpenURL.self)
                openURL(candidate, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            current = candidate.next
        }
        return false
    }
}
