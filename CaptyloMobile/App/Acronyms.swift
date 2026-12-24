import Foundation

/// Writes spoken acronyms the usual way. The model mostly does it by itself, but in some takes it
/// loses the capitals or parts the letters: "cso", "cs o", "C M O", "H. R." become "CSO", "CMO"
/// and "HR". Only known acronyms change, plus three or more capital letters said one by one.
struct Acronyms {
    /// Left out on purpose: those that are also ordinary words ("it", "pit", "ram", "ide").
    static let common = """
        CEO CSO CTO CFO CMO COO CPO CIO CRO CHRO CISO VP HR PR QA PM UX UI SEO PPC CPC CPM CTR CTA ROAS ROI KPI OKR \
        CAC LTV MRR CRM ERP CMS MVP POC NDA SLA RFP FAQ B2B B2C SaaS AI LLM GPT API SDK SQL HTML CSS PHP XML CSV JSON \
        PDF URL VPN SSL CPU GPU USB GPS LTE TV VAT CIT NIP KRS REGON PESEL IBAN BLIK CEIDG JDG PKD ZUS NFZ KNF GUS \
        UOKiK KSeF RODO GDPR PKO PKP DPD BMW USA UE NATO DNA
        """.split(separator: " ").map(String.init)

    private let spelling: [String: String]
    private let pattern: ICUPattern?

    /// - Parameter own: the user's spellings; those in capitals count as acronyms too.
    init(own: [String] = []) {
        let own = own.filter { word in
            (2...6).contains(word.count) && word.allSatisfy { $0.isUppercase || $0.isNumber } && word.contains(where: \.isLetter)
        }
        spelling = Dictionary((Self.common + own).map { ($0.lowercased(), $0) }, uniquingKeysWith: { $1 })
        // Between the letters a space, a hyphen or a period; `written` checks what that parted.
        let forms = spelling.keys.sorted { ($0.count, $0) > ($1.count, $1) }
            .map { $0.map(String.init).joined(separator: #"(?:\. ?|[ -])?"#) }
        let body = #"(?<![\p{L}\p{N}])("# + forms.joined(separator: "|") + #")(?![\p{L}\p{N}])(\.(?= \p{Ll}))?"#
        pattern = try? ICUPattern(body, options: .caseInsensitive)
    }

    func apply(_ text: String) -> String {
        let known = pattern?.rewrite(text) { match, source in
            let end = match.range(at: 2)
            let period = end.location == NSNotFound ? "" : source.substring(with: end)
            let heard = source.substring(with: match.range(at: 1))
            guard let word = written(heard) else { return heard + period }
            // The last period of "H. R. w firmie" belongs to the letters.
            return heard.contains(".") ? word : word + period
        } ?? text
        return Self.spelledOut.rewrite(known) { match, source in
            source.substring(with: match.range).replacingOccurrences(of: " ", with: "")
        }
    }

    /// Nil when the letters are ordinary words that only stand side by side ("a i", "na to").
    private func written(_ heard: String) -> String? {
        let pieces = heard.lowercased().split { " .-".contains($0) }.map(String.init)
        guard pieces.count == 1 || pieces.contains(where: { !Self.shortWords.contains($0) }) else { return nil }
        guard pieces.count == 1 || pieces.allSatisfy({ $0.count <= 2 }) else { return nil }
        // "cs. O" is the end of a sentence, "c. s. o." is not.
        guard !heard.contains(".") || pieces.allSatisfy({ $0.count == 1 }) else { return nil }
        return spelling[pieces.joined()]
    }

    /// "X Y Z": capital letters said one by one.
    private static let spelledOut = ICUPattern.fixed(#"(?<![\p{L}\p{N}.])(?:\p{Lu} ){2,5}\p{Lu}(?![\p{L}\p{N}.]| \p{Lu}(?!\p{L}))"#)

    /// The words of one and two letters, Polish and English, that may stand next to each other.
    private static let shortWords = Set("""
        a e i o u w z ad al as at am an be bo by ci co do go ha he hm ho ich if in is it iż ja je ku ma me mi mu my na ni \
        no od of oh ok on or oj pa pi po se si so są ta te to tu ty up us we wy za ze że
        """.split(separator: " ").map(String.init))
}
