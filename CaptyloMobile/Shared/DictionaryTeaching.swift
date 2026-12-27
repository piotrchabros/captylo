import Foundation

/// Finds the words of a take that the user then fixed by hand ("bispoksoft" -> "bespokesoft"), so
/// the keyboard can offer to remember them. Nothing is learned without the user's tap, because a
/// keyboard sees only a part of the text and cannot tell every change of mind from a misheard word.
enum DictionaryTeaching {
    /// The most letters that may differ, as a share: misheard words resemble the right ones.
    static let maxDistance = 0.5
    /// Words looked at in one changed place; at the ends of the take the rest is other text.
    private static let reach = 6

    /// - Parameter visible: what the field shows around the cursor; it may hold other text and
    ///   lack a part of the take.
    static func fixes(delivered: String, visible: String, isRealWord: (String) -> Bool) -> [TermCorrection] {
        guard let hunks = TokenDiff.hunks(from: delivered, to: visible) else { return [] }
        var result: [TermCorrection] = []
        for (index, hunk) in hunks.enumerated() {
            guard case .change(var old, var new) = hunk else { continue }
            switch (index == 0, index == hunks.count - 1) {
            case (true, true):
                // Nothing of the take is left: only a short one can still be told from other text.
                guard old.count <= CorrectionLearner.maxTermWords else { continue }
            case (true, false):
                old = old.suffix(reach)
                new = new.suffix(reach)
            case (false, true):
                old = Array(old.prefix(reach))
                new = Array(new.prefix(reach))
            case (false, false):
                guard old.count <= reach, new.count <= reach else { continue }
            }
            if let fix = closest(old, new), isWorthTeaching(fix, isRealWord), !result.contains(fix) {
                result.append(fix)
            }
        }
        return result
    }

    // MARK: Selected words

    /// Words the user selected, with the text around them that finds the place again after the edit.
    struct Selection: Equatable {
        fileprivate let text: String
        fileprivate let before: String
        fileprivate let after: String

        /// Nil without a word in the selection. A word selected in part counts whole.
        init?(_ selected: String, before: String, after: String) {
            guard selected.contains(where: \.isLetter) else { return nil }
            let head = selected.first?.isWhitespace == true ? "" : String(before.reversed().prefix { !$0.isWhitespace }.reversed())
            let tail = selected.last?.isWhitespace == true ? "" : String(after.prefix { !$0.isWhitespace })
            text = head + selected + tail
            self.before = String(before.dropLast(head.count).trimmingCharacters(in: .whitespacesAndNewlines).suffix(Self.anchor))
            self.after = String(after.dropFirst(tail.count).trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.anchor))
        }

        private static let anchor = 24

        /// What may stand in its place now, one text per place that fits.
        fileprivate func replacements(in visible: String) -> [String] {
            var starts: [String.Index] = []
            if before.isEmpty {
                starts = [visible.startIndex]
            } else {
                var from = visible.startIndex
                while let found = visible.range(of: before, range: from..<visible.endIndex) {
                    starts.append(found.upperBound)
                    from = visible.index(after: found.lowerBound)
                }
            }
            return starts.compactMap { start in
                if after.isEmpty { return String(visible[start...]) }
                return visible.range(of: after, range: start..<visible.endIndex).map { String(visible[start..<$0.lowerBound]) }
            }
        }
    }

    /// The fix of the words the user selected and wrote or dictated anew. Up to three words are
    /// one phrase, ordinary words too ("Cloud Code" -> "Claude Code"): a rule on several words
    /// touches little else. A longer selection is compared word by word, like a take.
    static func fix(of selection: Selection, visible: String, isRealWord: (String) -> Bool) -> TermCorrection? {
        let replacements = selection.replacements(in: visible)
        let old = TokenDiff.words(selection.text)
        guard old.count <= CorrectionLearner.maxTermWords else {
            return replacements.flatMap { fixes(delivered: selection.text, visible: $0, isRealWord: isRealWord) }.first
        }
        let misheard = CorrectionLearner.stripped(old.joined(separator: " "))
        guard misheard.contains(where: \.isLetter) else { return nil }
        // The user may have gone on writing after the fixed words.
        let candidates = replacements.flatMap { text -> [String] in
            let new = TokenDiff.words(text)
            guard !new.isEmpty else { return [] }
            return (1...min(new.count, CorrectionLearner.maxTermWords)).map {
                CorrectionLearner.stripped(new.prefix($0).joined(separator: " "))
            }
        }
        guard !candidates.contains(misheard) else { return nil }
        let closest = candidates
            .filter { $0.contains(where: \.isLetter) && $0.count <= CorrectionLearner.maxTermLength }
            .map { (correct: $0, distance: CorrectionLearner.normalizedDistance(misheard, $0)) }
            .min { $0.distance < $1.distance }
        guard let closest, closest.distance <= maxDistance,
              isWorthTeaching(misheard, closest.correct, isRealWord) else { return nil }
        return TermCorrection(misheard: misheard, correct: closest.correct)
    }

    private static func isWorthTeaching(_ misheard: String, _ correct: String, _ isRealWord: (String) -> Bool) -> Bool {
        let old = TokenDiff.words(misheard)
        let new = TokenDiff.words(correct)
        if old.allSatisfy(isRealWord) {
            // A rule on one ordinary word would change it in every later take.
            if old.count == 1 { return false }
            // Only the capital of a sentence.
            if misheard.dropFirst() == correct.dropFirst(), misheard.lowercased() == correct.lowercased() { return false }
        }
        if misheard.lowercased() == correct.lowercased() { return true }
        // Other endings are grammar.
        return old.count != new.count || !zip(old, new).allSatisfy {
            $0 == $1 || CorrectionLearner.isSameWord($0, $1) || CorrectionLearner.isInflection($0, $1)
        }
    }

    // MARK: Phrases

    /// The phrases of up to three words that resemble each other most.
    private static func closest(_ old: [String], _ new: [String]) -> TermCorrection? {
        var best: (fix: TermCorrection, distance: Double)?
        let targets = phrases(new)
        for misheard in phrases(old) {
            for correct in targets {
                let distance = CorrectionLearner.normalizedDistance(misheard, correct)
                if distance <= maxDistance, distance < best?.distance ?? .infinity {
                    best = (TermCorrection(misheard: misheard, correct: correct), distance)
                }
            }
        }
        return best?.fix
    }

    private static func phrases(_ words: [String]) -> [String] {
        words.indices.flatMap { start in
            (1...CorrectionLearner.maxTermWords).compactMap { count in
                guard start + count <= words.count else { return nil }
                let phrase = CorrectionLearner.stripped(words[start..<(start + count)].joined(separator: " "))
                return phrase.contains(where: \.isLetter) ? phrase : nil
            }
        }
    }

    private static func isWorthTeaching(_ fix: TermCorrection, _ isRealWord: (String) -> Bool) -> Bool {
        let old = TokenDiff.words(fix.misheard)
        let new = TokenDiff.words(fix.correct)
        guard case .term = CorrectionLearner.manualTerm(old: old, new: new, isRealWord: isRealWord) else { return false }
        // A rule on an ordinary word would change it in every later take.
        if old.allSatisfy(isRealWord), old.count == 1 || new.allSatisfy(isRealWord) { return false }
        // Another ending is grammar.
        let isCaseOnly = fix.misheard.lowercased() == fix.correct.lowercased()
        return isCaseOnly || old.count != new.count || !CorrectionLearner.isSameWord(fix.misheard, fix.correct)
    }

    /// What the user wrote or dictated as the heard forms: commas, lines and sentence ends part them,
    /// since every dictated form comes with a period.
    static func heardForms(_ text: String) -> [String] {
        text.replacingOccurrences(of: #"[.!?…]+(\s|$)"#, with: "\n", options: .regularExpression)
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map(CorrectionLearner.stripped)
            .filter { !$0.isEmpty }
    }
}

extension DictionaryStore {
    /// Adds the pair to the rule that already writes this word, or as a new rule. The newest
    /// lesson wins over an older rule for the same heard form. Returns an error text or nil.
    func teach(_ fix: TermCorrection) -> String? {
        let heard = fix.misheard.lowercased()
        for var rule in data.replacements where rule.triggers.contains(where: { $0.lowercased() == heard }) {
            if rule.replacement == fix.correct { return nil }
            rule.triggers.removeAll { $0.lowercased() == heard }
            if rule.triggers.isEmpty {
                removeRule(rule.id)
            } else if let error = upsert(rule) {
                return error
            }
        }
        var rule = data.replacements.first { $0.replacement == fix.correct }
            ?? ReplacementRule(triggers: [], replacement: fix.correct)
        rule.triggers.append(fix.misheard)
        return upsert(rule)
    }
}
