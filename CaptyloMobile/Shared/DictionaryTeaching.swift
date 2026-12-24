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
