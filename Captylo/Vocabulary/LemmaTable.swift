import Foundation

/// Word forms with their base form ("robię" -> "robić") from `Data/lemmas-<language>.txt`
/// (`scripts/vocabulary-data.py`): lines sorted by their UTF-8 bytes, searched in the
/// memory-mapped file, so nothing is loaded up front.
struct LemmaTable: Sendable {
    struct Entry: Sendable, Equatable {
        var lemma: String
        /// "i", "the", "być": counted in the variation, never shown as a top word.
        var isFunction: Bool
    }

    private static let tab = UInt8(ascii: "\t")
    private static let newline = UInt8(ascii: "\n")

    private let data: Data

    init(data: Data) {
        self.data = data
    }

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        self.data = data
    }

    /// `form` in lowercase.
    func entry(for form: String) -> Entry? {
        let key = Array(form.utf8)
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Entry? in
            var low = 0
            var high = bytes.count
            while low < high {
                var start = (low + high) / 2
                while start > low, bytes[start - 1] != Self.newline {
                    start -= 1
                }
                var formEnd = start
                while formEnd < bytes.count, bytes[formEnd] != Self.tab {
                    formEnd += 1
                }
                var lineEnd = formEnd
                while lineEnd < bytes.count, bytes[lineEnd] != Self.newline {
                    lineEnd += 1
                }
                let candidate = bytes[start..<formEnd]
                if candidate.elementsEqual(key) {
                    let fields = bytes[min(formEnd + 1, lineEnd)..<lineEnd]
                        .split(separator: Self.tab, omittingEmptySubsequences: false)
                    let lemma = fields.first.map { String(decoding: $0, as: UTF8.self) } ?? ""
                    return Entry(lemma: lemma.isEmpty ? form : lemma, isFunction: fields.count > 1 && !fields[1].isEmpty)
                }
                if candidate.lexicographicallyPrecedes(key) {
                    low = lineEnd + 1
                } else {
                    high = start
                }
            }
            return nil
        }
    }
}
