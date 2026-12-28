import Foundation

/// The last 2000 spoken words, across days. "Bogactwo słów" is the share of different ones among
/// them: always the same number of words, because the share falls as a text gets longer.
struct SpokenWindow: Sendable, Equatable {
    static let size = 2000

    /// `VocabularyWord.key`, oldest first.
    private(set) var keys: ArraySlice<String> = []
    private var uses: [String: Int] = [:]

    init(keys: [String] = []) {
        for key in keys.suffix(Self.size) {
            add(key)
        }
    }

    var words: Int { keys.count }
    var different: Int { uses.count }

    mutating func add(_ key: String) {
        keys.append(key)
        uses[key, default: 0] += 1
        if keys.count > Self.size, let oldest = keys.popFirst() {
            uses[oldest, default: 1] -= 1
            if uses[oldest] == 0 {
                uses[oldest] = nil
            }
        }
    }
}
