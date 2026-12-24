import Foundation

enum KeyPage: Equatable, Sendable {
    /// `emoji` has no keys here: `EmojiPanel` shows it.
    case letters, numbers, symbols, emoji
}

/// One key: what it does and where it is. `cell` is the whole touch area (cells leave no dead
/// gaps between keys), `face` is the part that is drawn.
struct Key: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Lowercase; the view applies shift.
        case character(String)
        case shift
        case delete
        case page(KeyPage)
        case globe
        case space
        case newline
    }

    var kind: Kind
    var cell: CGRect
    var face: CGRect

    var character: String? {
        if case .character(let text) = kind { return text }
        return nil
    }
}

/// The keys of one page for a given size: four rows, ten columns wide, QWERTY with the Polish
/// letters under a long press (`alternates`).
struct KeyLayout: Equatable, Sendable {
    private(set) var keys: [Key] = []

    init(page: KeyPage, size: CGSize, showsGlobe: Bool) {
        guard size.width > 0, size.height > 0 else { return }
        let rows = Self.rows(page: page, showsGlobe: showsGlobe)
        guard !rows.isEmpty else { return }
        let height = size.height / CGFloat(rows.count)
        let unit = size.width / 10
        for (index, row) in rows.enumerated() {
            let total = row.reduce(0) { $0 + $1.units }
            var x = (size.width - CGFloat(total) * unit) / 2
            for item in row {
                let cell = CGRect(x: x, y: CGFloat(index) * height, width: CGFloat(item.units) * unit, height: height)
                keys.append(Key(kind: item.kind, cell: cell, face: cell.insetBy(dx: 3, dy: min(5.5, height * 0.1))))
                x += cell.width
            }
        }
    }

    /// The key under a touch, else the nearest one: a tap beside "a" still types "a".
    func index(at point: CGPoint) -> Int? {
        keys.indices.min { Self.distance(point, keys[$0].cell) < Self.distance(point, keys[$1].cell) }
    }

    /// How far a likely letter reaches into the keys around it.
    static let reach: CGFloat = 10

    /// The key a touch most likely meant. The middle of a key is always that key; near the edge
    /// between letters a likelier next letter wins, as if its key had grown. Only letters
    /// compete, so space, delete and shift never change size.
    func index(at point: CGPoint, odds: [String: Double]?) -> Int? {
        guard let index = index(at: point), let odds,
              let letter = keys[index].character, odds[letter] != nil else { return index(at: point) }
        let cell = keys[index].cell
        let middle = cell.insetBy(dx: min(Self.reach, cell.width / 4), dy: min(Self.reach, cell.height / 4))
        if middle.contains(point) { return index }
        // Taps scatter around the middle of the key they mean, about a quarter of its size.
        func score(_ key: Key) -> Double? {
            guard key.cell.insetBy(dx: -Self.reach, dy: -Self.reach).contains(point),
                  let odds = key.character.flatMap({ odds[$0] }), odds > 0 else { return nil }
            let x = Double((point.x - key.cell.midX) / key.cell.width) / Self.scatter
            let y = Double((point.y - key.cell.midY) / key.cell.height) / Self.scatter
            return log(odds) - (x * x + y * y) / 2
        }
        let scores = keys.indices.compactMap { index in score(keys[index]).map { (index, $0) } }
        return scores.max { $0.1 < $1.1 }?.0 ?? index
    }

    private static let scatter = 0.25

    private static func distance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }

    // MARK: Rows

    private struct Item {
        var kind: Key.Kind
        var units: Double
    }

    private static func rows(page: KeyPage, showsGlobe: Bool) -> [[Item]] {
        func keys(_ characters: [String], units: Double = 1) -> [Item] {
            characters.map { Item(kind: .character($0), units: units) }
        }
        func letters(_ text: String) -> [Item] {
            keys(text.map(String.init))
        }
        let delete = Item(kind: .delete, units: 1.5)
        let marks = keys([".", ",", "?", "!", "'"], units: 1.4)
        let pageKey = Key.Kind.page(page == .letters ? .numbers : .letters)
        let globe = showsGlobe ? [Item(kind: .globe, units: 1.25)] : []
        let bottom = [Item(kind: pageKey, units: 1.25)] + globe + [
            Item(kind: .page(.emoji), units: 1.25),
            Item(kind: .space, units: showsGlobe ? 4 : 5),
            Item(kind: .newline, units: showsGlobe ? 2.25 : 2.5),
        ]
        switch page {
        case .letters:
            return [letters("qwertyuiop"), letters("asdfghjkl"),
                    [Item(kind: .shift, units: 1.5)] + letters("zxcvbnm") + [delete], bottom]
        case .numbers:
            return [letters("1234567890"), keys(["-", "/", ":", ";", "(", ")", "zł", "&", "@", "\""]),
                    [Item(kind: .page(.symbols), units: 1.5)] + marks + [delete], bottom]
        case .symbols:
            return [letters("[]{}#%^*+="), letters("_\\|~<>€$£•"),
                    [Item(kind: .page(.numbers), units: 1.5)] + marks + [delete], bottom]
        case .emoji:
            return []
        }
    }

    // MARK: Long press

    /// What a long press offers, the likeliest first: that one is preselected, so holding "a"
    /// and letting go types "ą".
    static func alternates(for character: String) -> [String] {
        switch character {
        case "a": return ["ą"]
        case "c": return ["ć"]
        case "e": return ["ę"]
        case "l": return ["ł"]
        case "n": return ["ń"]
        case "o": return ["ó"]
        case "s": return ["ś"]
        case "z": return ["ż", "ź"]
        case "x": return ["ź"]
        case "u": return ["ü"]
        case "-": return ["–", "—"]
        case ".": return ["…"]
        case "\"": return ["„", "”"]
        case "zł": return ["€", "$"]
        default: return []
        }
    }

    /// The frames of the bubble's items above a key: the first item over the key, the rest to
    /// the right, or to the left near the right edge.
    static func bubble(count: Int, over face: CGRect, in width: CGFloat) -> [CGRect] {
        guard count > 0 else { return [] }
        let itemWidth = max(face.width, 38)
        let height: CGFloat = 46
        let first = min(max(face.midX - itemWidth / 2, 0), max(width - itemWidth, 0))
        let goesRight = first + CGFloat(count) * itemWidth <= width
        return (0..<count).map { index in
            let offset = CGFloat(index) * itemWidth
            return CGRect(x: goesRight ? first + offset : first - offset, y: face.minY - height - 2, width: itemWidth, height: height)
        }
    }
}
