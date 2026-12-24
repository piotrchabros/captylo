import SwiftUI
import UIKit

/// The emoji of `emoji.txt`, one group per line, and the ones used last. iOS has no way to open
/// Apple's emoji keyboard from another keyboard, so Captylo brings its own panel.
@MainActor
enum EmojiCatalog {
    static let icons = ["face.smiling", "hand.wave", "pawprint", "fork.knife", "car", "soccerball", "lightbulb", "heart", "flag"]
    private static let recentKey = "emoji.recent"
    private static let recentLimit = 32

    static let groups: [[String]] = {
        guard let url = Bundle.main.url(forResource: "emoji", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
    }()

    static var recent: [String] {
        UserDefaults.standard.stringArray(forKey: recentKey) ?? []
    }

    static func used(_ emoji: String) {
        let list = [emoji] + recent.filter { $0 != emoji }
        UserDefaults.standard.set(Array(list.prefix(recentLimit)), forKey: recentKey)
    }
}

/// The emoji page: a scrolling grid, then ABC, the groups and delete.
@MainActor
struct EmojiPanel: View {
    let onEvent: @MainActor (KeyEvent) -> Void

    /// Section 0 holds the recent ones, as they were when the panel opened.
    @State private var sections = [EmojiCatalog.recent] + EmojiCatalog.groups
    @State private var section = EmojiCatalog.recent.isEmpty ? 1 : 0
    /// Resets by itself also when the system cancels the touch, so deleting always stops.
    @GestureState private var isDeleting = false

    init(onEvent: @escaping @MainActor (KeyEvent) -> Void) {
        self.onEvent = onEvent
    }

    var body: some View {
        VStack(spacing: 0) {
            EmojiGrid(sections: sections, section: $section) { emoji in
                EmojiCatalog.used(emoji)
                onEvent(.emoji(emoji))
            }
            HStack(spacing: 0) {
                Button {
                    onEvent(.page(.letters))
                } label: {
                    KeyFace { Text(verbatim: "ABC").font(.system(size: 16)) }.frame(width: 56)
                }
                .accessibilityLabel(Text("Litery"))
                ForEach(sections.indices, id: \.self) { index in
                    if !sections[index].isEmpty {
                        Button {
                            section = index
                        } label: {
                            Image(systemName: index == 0 ? "clock" : EmojiCatalog.icons[(index - 1) % EmojiCatalog.icons.count])
                                .font(.system(size: 15))
                                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(index == section ? Color.accentColor : Color.secondary)
                                .touchable()
                        }
                    }
                }
                KeyFace { Image(systemName: "delete.left").font(.system(size: 18)) }
                    .frame(width: 56)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isDeleting) { _, isDeleting, _ in isDeleting = true }
                    )
                    .onChange(of: isDeleting) { _, isDeleting in
                        onEvent(isDeleting ? .deleteDown : .deleteUp)
                    }
                    .onDisappear { onEvent(.deleteUp) }
                    .accessibilityAction {
                        onEvent(.deleteDown)
                        onEvent(.deleteUp)
                    }
                    .accessibilityLabel(Text("Usuń"))
                    .accessibilityAddTraits(.isButton)
            }
            .foregroundStyle(.primary)
            .buttonStyle(KeyButtonStyle())
        }
    }
}

/// Drawn like the function keys of `KeyGridView`, at the height of a full key row.
private struct KeyFace<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(Color(uiColor: KeyColor.function), in: RoundedRectangle(cornerRadius: 5))
            .padding(3)
            .touchable()
    }
}

/// A collection view, because it reuses its cells: a keyboard has little memory and there are
/// almost two thousand emoji.
private struct EmojiGrid: UIViewRepresentable {
    let sections: [[String]]
    @Binding var section: Int
    let onTap: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        layout.sectionInset = UIEdgeInsets(top: 0, left: 4, bottom: 8, right: 4)
        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = UIColor.gray.withAlphaComponent(0.01)
        view.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.id)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard coordinator.shown != section else { return }
        coordinator.shown = section
        view.layoutIfNeeded()
        let path = IndexPath(item: 0, section: section)
        if sections.indices.contains(section), !sections[section].isEmpty,
           let place = view.layoutAttributesForItem(at: path) {
            let end = max(0, view.contentSize.height - view.bounds.height)
            view.setContentOffset(CGPoint(x: 0, y: min(place.frame.minY, end)), animated: false)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        var parent: EmojiGrid
        /// The group the grid stands at, so its own scrolling does not move it again.
        var shown: Int

        init(_ parent: EmojiGrid) {
            self.parent = parent
            shown = parent.section
        }

        func numberOfSections(in collectionView: UICollectionView) -> Int {
            parent.sections.count
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            parent.sections[section].count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell.id, for: indexPath)
            (cell as? EmojiCell)?.show(parent.sections[indexPath.section][indexPath.item])
            return cell
        }

        func collectionView(
            _ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
            sizeForItemAt indexPath: IndexPath
        ) -> CGSize {
            let width = max(collectionView.bounds.width - 8, 44)
            let columns = max(1, (width / 44).rounded(.down))
            return CGSize(width: (width / columns).rounded(.down), height: 42)
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            parent.onTap(parent.sections[indexPath.section][indexPath.item])
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            // Only the finger's scrolling picks the group; a tap on a group scrolls by itself.
            guard scrollView.isDragging || scrollView.isDecelerating,
                  let view = scrollView as? UICollectionView,
                  let path = view.indexPathForItem(at: CGPoint(x: 24, y: view.contentOffset.y + 24)),
                  path.section != shown else { return }
            shown = path.section
            parent.section = path.section
        }
    }
}

private final class EmojiCell: UICollectionViewCell {
    static let id = "emoji"

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 30)
        label.textAlignment = .center
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(_ emoji: String) {
        label.text = emoji
        accessibilityLabel = emoji
    }
}
