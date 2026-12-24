import Foundation

/// The Polish and English words of the keyboard's autocorrect (`lexicon.bin`, built by
/// `scripts/keyboard-data.py`, which describes the format). The file is memory-mapped: a
/// keyboard may use only a few dozen megabytes.
struct Lexicon: Sendable {
    struct Entry: Equatable, Sendable {
        var word: String
        /// How common the word is, on the Zipf scale (about 1...8); nil when it is not a word
        /// of that language.
        var polish: Double?
        var english: Double?
    }

    private let data: Data
    private let count: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              data.count > 8, data.prefix(4) == Data("CLX1".utf8) else { return nil }
        self.data = data
        count = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) }
    }

    /// The word as typed without Polish letters: "Żółw" -> "zolw", "don't" -> "dont". Nil when
    /// it holds anything but letters and apostrophes.
    static func key(_ word: String) -> [UInt8]? {
        var key: [UInt8] = []
        for scalar in word.lowercased().precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "a"..."z": key.append(UInt8(scalar.value))
            case "ą": key.append(UInt8(ascii: "a"))
            case "ć": key.append(UInt8(ascii: "c"))
            case "ę": key.append(UInt8(ascii: "e"))
            case "ł": key.append(UInt8(ascii: "l"))
            case "ń": key.append(UInt8(ascii: "n"))
            case "ó": key.append(UInt8(ascii: "o"))
            case "ś": key.append(UInt8(ascii: "s"))
            case "ź", "ż": key.append(UInt8(ascii: "z"))
            case "'", "’": break
            default: return nil
            }
        }
        return key
    }

    /// Every word with this key.
    func entries(_ key: [UInt8]) -> [Entry] {
        data.withUnsafeBytes { bytes in
            var result: [Entry] = []
            var index = lowerBound(key, bytes)
            while index < count, compare(index, key, bytes, prefix: false) == 0 {
                result.append(entry(index, bytes))
                index += 1
            }
            return result
        }
    }

    /// The best words that start with the key and are longer, by `score`.
    func completions(_ prefix: [UInt8], limit: Int, score: (_ polish: Double?, _ english: Double?) -> Double) -> [Entry] {
        data.withUnsafeBytes { bytes in
            var best: [(score: Double, index: Int)] = []
            var index = lowerBound(prefix, bytes)
            while index < count, compare(index, prefix, bytes, prefix: true) == 0 {
                defer { index += 1 }
                let record = offset(index, bytes)
                guard Int(bytes[record]) > prefix.count else { continue }
                let (polish, english) = frequencies(record, bytes)
                let value = score(polish, english)
                if best.count == limit, value <= best[limit - 1].score { continue }
                let place = best.firstIndex { $0.score < value } ?? best.count
                best.insert((value, index), at: place)
                if best.count > limit { best.removeLast() }
            }
            return best.map { entry($0.index, bytes) }
        }
    }

    /// How often each letter (a...z) follows the prefix, per million words of each language. An
    /// empty prefix reads the whole list.
    func nextLetters(_ prefix: [UInt8]) -> (polish: [Double], english: [Double]) {
        data.withUnsafeBytes { bytes in
            var polish = [Double](repeating: 0, count: 26)
            var english = polish
            var index = lowerBound(prefix, bytes)
            while index < count, compare(index, prefix, bytes, prefix: true) == 0 {
                defer { index += 1 }
                let record = offset(index, bytes)
                guard Int(bytes[record]) > prefix.count else { continue }
                let letter = Int(bytes[record + 1 + prefix.count]) - Int(UInt8(ascii: "a"))
                guard polish.indices.contains(letter) else { continue }
                let frequency = frequencies(record, bytes)
                if let value = frequency.0 { polish[letter] += pow(10, value - 3) }
                if let value = frequency.1 { english[letter] += pow(10, value - 3) }
            }
            return (polish, english)
        }
    }

    // MARK: Records

    private func offset(_ index: Int, _ bytes: UnsafeRawBufferPointer) -> Int {
        Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 8 + 4 * index, as: UInt32.self)))
    }

    /// The first record whose key is not smaller than `key`.
    private func lowerBound(_ key: [UInt8], _ bytes: UnsafeRawBufferPointer) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if compare(middle, key, bytes, prefix: false) < 0 {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// Negative, zero or positive, the record's key against `key`; with `prefix` a longer key
    /// that starts with `key` counts as equal.
    private func compare(_ index: Int, _ key: [UInt8], _ bytes: UnsafeRawBufferPointer, prefix: Bool) -> Int {
        let start = offset(index, bytes)
        let length = Int(bytes[start])
        for position in 0..<min(length, key.count) {
            let difference = Int(bytes[start + 1 + position]) - Int(key[position])
            if difference != 0 { return difference }
        }
        return prefix && length > key.count ? 0 : length - key.count
    }

    private func frequencies(_ record: Int, _ bytes: UnsafeRawBufferPointer) -> (Double?, Double?) {
        let word = record + 1 + Int(bytes[record])
        let place = word + 1 + Int(bytes[word])
        func value(_ byte: UInt8) -> Double? { byte == 0 ? nil : Double(byte) / 20 }
        return (value(bytes[place]), value(bytes[place + 1]))
    }

    private func entry(_ index: Int, _ bytes: UnsafeRawBufferPointer) -> Entry {
        let record = offset(index, bytes)
        let keyLength = Int(bytes[record])
        let word = record + 1 + keyLength
        let wordLength = Int(bytes[word])
        let text = wordLength == 0 ? bytes[(record + 1)..<word] : bytes[(word + 1)..<(word + 1 + wordLength)]
        let (polish, english) = frequencies(record, bytes)
        return Entry(word: String(decoding: text, as: UTF8.self), polish: polish, english: english)
    }
}
