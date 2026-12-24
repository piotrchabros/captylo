import Foundation

/// What the keyboard's model may do to the text field and the system, wired by
/// `KeyboardViewController`.
@MainActor
struct KeyboardActions {
    var insert: @MainActor (String) -> Void
    var deleteBackward: @MainActor () -> Void
    /// The text before the cursor, as the field shares it (may be cut or nil).
    var textBefore: @MainActor () -> String?
    /// The text after the cursor, under the same limits.
    var textAfter: @MainActor () -> String?
    /// The selected text; typing replaces it.
    var selectedText: @MainActor () -> String?
    /// False in e-mail and address fields and where the app turned correction off.
    var allowsCorrection: @MainActor () -> Bool
    /// How the field wants capitals.
    var capitalization: @MainActor () -> TypingState.Capitalization
    var nextKeyboard: @MainActor () -> Void
    /// Opens the Captylo app to start a session; false when iOS refused.
    var openApp: @MainActor () -> Bool
    var hasFullAccess: @MainActor () -> Bool
}
