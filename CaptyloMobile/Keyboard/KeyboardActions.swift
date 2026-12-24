import Foundation

/// What the keyboard's model may do to the text field and the system, wired by
/// `KeyboardViewController`.
@MainActor
struct KeyboardActions {
    var insert: @MainActor (String) -> Void
    var deleteBackward: @MainActor () -> Void
    /// The text before the cursor, as the field shares it (may be cut or nil).
    var textBefore: @MainActor () -> String?
    /// How the field wants capitals.
    var capitalization: @MainActor () -> TypingState.Capitalization
    var nextKeyboard: @MainActor () -> Void
    /// Opens the Captylo app to start a session; false when iOS refused.
    var openApp: @MainActor () -> Bool
    var hasFullAccess: @MainActor () -> Bool
}
