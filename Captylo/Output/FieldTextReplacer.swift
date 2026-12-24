import AppKit
import ApplicationServices

/// Lets a spoken correction (`SpokenEdits`) reach the text already in the focused field: reads
/// what stands before the caret and selects the part to change, so the paste replaces it and
/// the app's own undo brings it back. Accessibility only, never blind key presses: an app that
/// does not show its text gets the words as they were said. Asked only when a take holds a
/// correction; nothing read is stored.
@MainActor
final class FieldTextReplacer: FieldTextReplacing {
    /// The user already waits for the paste: a field that does not answer by then is left alone.
    static let deadline: Duration = .milliseconds(400)
    /// A correction only needs the last sentence.
    nonisolated static let contextLength = 2_000

    private struct Target {
        let element: AXElementRef
        let value: String
        let caret: Int
    }

    private var target: Target?

    func textBeforeCaret() async -> String? {
        target = nil
        guard let front = NSWorkspace.shared.frontmostApplication,
              !EditWatcher.excludedBundleIDs.contains(front.bundleIdentifier ?? "") else { return nil }
        let pid = front.processIdentifier
        let found = await EditWatcher.offMain(deadline: Self.deadline) { () -> (AXElementRef, AXText.Snapshot)? in
            guard let element = AXText.focusedElement(pid: pid) else { return nil }
            return (AXElementRef(element: element), AXText.snapshot(of: element))
        }
        // With words selected the take replaces them, as always.
        guard let (element, snapshot) = found ?? nil, snapshot.pid == pid, !snapshot.isSecure,
              let value = snapshot.value, let selection = snapshot.selection, selection.length == 0,
              let before = Self.context(in: value, caret: selection.location) else { return nil }
        target = Target(element: element, value: value, caret: selection.location)
        return before
    }

    func selectBeforeCaret(_ text: String) async -> Bool {
        guard let target, let range = Self.range(of: text, before: target.caret, in: target.value) else { return false }
        self.target = nil
        let element = target.element
        let caret = NSRange(location: target.caret, length: 0)
        let isSelected = await EditWatcher.offMain(deadline: Self.deadline) { () -> Bool in
            // The user may have typed or moved since the read.
            guard AXText.selection(of: element.element) == caret else { return false }
            guard Self.select(range, in: element.element) else { return false }
            for _ in 0..<10 {
                if AXText.selectedText(of: element.element) == text { return true }
                usleep(15_000)
            }
            _ = Self.select(caret, in: element.element)
            return false
        }
        guard isSelected == true else {
            if isSelected == nil {
                // Too late to use: the caret goes back, or the paste would replace the wrong words.
                _ = await EditWatcher.offMain(deadline: Self.deadline) { Self.select(caret, in: element.element) }
            }
            Log.output.info("Spoken correction: the field did not take the selection")
            return false
        }
        return true
    }

    func deleteSelection() async -> Bool {
        await KeySynth.deleteKey()
    }

    // MARK: - Pure helpers (tested)

    /// The end of the text before the caret; nil when the caret is not in the text.
    nonisolated static func context(in value: String, caret: Int) -> String? {
        let text = value as NSString
        guard caret >= 0, caret <= text.length else { return nil }
        let start = max(0, caret - contextLength)
        return text.substring(with: text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: caret - start)))
    }

    /// Where `text` stands right before the caret, in UTF-16 units.
    nonisolated static func range(of text: String, before caret: Int, in value: String) -> NSRange? {
        let length = text.utf16.count
        let whole = value as NSString
        guard length > 0, caret >= length, caret <= whole.length else { return nil }
        let range = NSRange(location: caret - length, length: length)
        return whole.substring(with: range) == text ? range : nil
    }

    private nonisolated static func select(_ range: NSRange, in element: AXUIElement) -> Bool {
        var range = CFRange(location: range.location, length: range.length)
        guard let value = AXValueCreate(.cfRange, &range) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, value) == .success
    }
}
