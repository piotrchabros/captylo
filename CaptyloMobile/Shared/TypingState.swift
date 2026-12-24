import Foundation

/// Which page the keyboard shows and how shift behaves, without any UI.
struct TypingState: Equatable, Sendable {
    enum Shift: Equatable, Sendable {
        case off, on, locked
    }

    /// The field's wish, from `UITextAutocapitalizationType`.
    enum Capitalization: Sendable {
        case none, words, sentences, all
    }

    static let doubleTap: TimeInterval = 0.35
    static let doubleSpace: TimeInterval = 0.6

    var page: KeyPage = .letters
    private(set) var shift: Shift = .off
    private var lastShiftTap: Date?
    private var lastSpace: Date?
    private var lastContext: String?

    /// One tap for one letter, a double tap for caps lock.
    mutating func shiftTapped(now: Date = .now) {
        let isDouble = lastShiftTap.map { now.timeIntervalSince($0) < Self.doubleTap } ?? false
        lastShiftTap = isDouble ? nil : now
        if shift == .locked {
            shift = .off
        } else if isDouble {
            shift = .locked
        } else {
            shift = shift == .on ? .off : .on
        }
    }

    /// True when this space is the second in a row after a word and becomes ". ".
    /// `before` is the text before the cursor, with the first space in it.
    mutating func spaceTapped(before: String?, now: Date = .now) -> Bool {
        page = .letters
        let isDouble = lastSpace.map { now.timeIntervalSince($0) < Self.doubleSpace } ?? false
        if isDouble, let before, before.last == " ", let word = before.dropLast().last, word.isLetter || word.isNumber {
            lastSpace = nil
            return true
        }
        lastSpace = now
        return false
    }

    /// A typed key's text with shift applied; "zł" and marks have no capitals.
    func cased(_ text: String) -> String {
        page == .letters && shift != .off ? text.uppercased() : text
    }

    /// Any other key ends the double space.
    mutating func otherKeyTapped() {
        lastSpace = nil
    }

    /// Sets shift for the next letter after a change of the text. `inserted` is what the
    /// keyboard has just typed: some fields never share their text (`before` is nil).
    mutating func textChanged(before: String?, inserted: String? = nil, capitalization: Capitalization) {
        lastContext = before
        guard shift != .locked else { return }
        if before == nil, let inserted, inserted.allSatisfy(\.isWhitespace) { return }
        shift = Self.capitalizes(before ?? inserted, capitalization) ? .on : .off
    }

    /// The system reports changes late and more than once: only a new context counts, so a
    /// shift tapped by hand in between stays.
    mutating func systemReportedChange(before: String?, capitalization: Capitalization) {
        guard before != lastContext else { return }
        textChanged(before: before, capitalization: capitalization)
    }

    static func capitalizes(_ before: String?, _ capitalization: Capitalization) -> Bool {
        let before = before ?? ""
        switch capitalization {
        case .none:
            return false
        case .all:
            return true
        case .words:
            return before.last?.isWhitespace ?? true
        case .sentences:
            guard let last = before.last else { return true }
            if last.isNewline { return true }
            guard last.isWhitespace else { return false }
            let text = before.reversed().drop { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }
            guard let end = text.first else { return true }
            if end.isNewline { return true }
            let mark = text.drop { "\"”»)]'’".contains($0) }.first
            return mark.map { ".!?…".contains($0) } ?? false
        }
    }
}
