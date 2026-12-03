// OuisprKeyboard/Views/EmojiGridView.swift
import SwiftUI
import UIKit

/// A request to show a section's first column at the leading edge. `token` changes on
/// every request, so tapping the same icon twice jumps twice.
struct EmojiGridJump: Equatable {
    let section: Int
    let token: Int
}

/// The emoji picker's grid: every section in one sideways-scrolling grid, columns
/// filled top to bottom, each section starting on a new column, as on Apple's keyboard.
///
/// WHY UIKit and not a SwiftUI lazy grid (1.2 build 67, measured on the simulator):
/// - memory: a `LazyHGrid` creates cells as they scroll in and keeps them, so the
///   keyboard grew from 39 to 87 MB browsing the sections, over the extension's ~50 MB.
///   A collection view reuses about fifty cells whatever the length of the grid.
/// - touch: the lazy grid only took a swipe that started on a glyph, and its scroll
///   position did not reach the picker reliably. A collection view is a scroll view
///   over its whole frame and reports its offset on every frame.
struct EmojiGridView: UIViewRepresentable {

    struct Section: Equatable {
        let id: String
        /// The emoji as stored, without a tone.
        let base: [String]
        /// The emoji as shown, with the tone last chosen for it.
        let shown: [String]
    }

    let sections: [Section]
    let rowCount: Int
    let cellSize: CGSize
    let fontSize: CGFloat
    let leadingInset: CGFloat
    let jump: EmojiGridJump?
    /// A tap: the emoji as stored and as shown.
    let onTap: (_ base: String, _ shown: String) -> Void
    /// A long press: the emoji as stored, the x of its centre in the grid's frame, its row.
    let onLongPress: (_ base: String, _ midX: CGFloat, _ row: Int) -> Void
    /// The section at the leading edge changed.
    let onSectionChange: (Int) -> Void
    /// The person moved the grid.
    let onUserScroll: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.itemSize = cellSize

        let view = UICollectionView(frame: .zero, collectionViewLayout: layout)
        // Not `.clear`: a touch that lands on fully transparent pixels of the keyboard
        // never reaches it (measured on build 68: swipes from between two emoji did
        // nothing). The same near-transparent fill as elsewhere in the keyboard.
        view.backgroundColor = UIColor.black.withAlphaComponent(0.001)
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.alwaysBounceHorizontal = true
        view.contentInsetAdjustmentBehavior = .never
        view.contentInset = UIEdgeInsets(top: 0, left: leadingInset, bottom: 0, right: leadingInset)
        view.register(EmojiGridCell.self, forCellWithReuseIdentifier: EmojiGridCell.reuseID)
        view.dataSource = context.coordinator
        view.delegate = context.coordinator

        let press = UILongPressGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.longPressed(_:)))
        press.minimumPressDuration = 0.35
        view.addGestureRecognizer(press)

        context.coordinator.apply(self, to: view)
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        context.coordinator.apply(self, to: view)
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        private var parent: EmojiGridView
        private var sections: [Section] = []
        private var cellSize: CGSize = .zero
        private var rowCount = 0
        private var fontSize: CGFloat = 0
        /// Content x where each section starts.
        private var starts: [CGFloat] = []
        private var lastSection = 0
        private var lastJumpToken: Int?

        init(_ parent: EmojiGridView) {
            self.parent = parent
        }

        func apply(_ parent: EmojiGridView, to view: UICollectionView) {
            self.parent = parent
            let layoutChanged = parent.cellSize != cellSize || parent.rowCount != rowCount
                || parent.fontSize != fontSize
            if layoutChanged || parent.sections != sections {
                sections = parent.sections
                cellSize = parent.cellSize
                rowCount = parent.rowCount
                fontSize = parent.fontSize
                starts = Self.sectionStarts(sections, rowCount: rowCount, cellWidth: cellSize.width)
                if let layout = view.collectionViewLayout as? UICollectionViewFlowLayout,
                   layout.itemSize != cellSize {
                    layout.itemSize = cellSize
                    layout.invalidateLayout()
                }
                view.reloadData()
            }
            if let jump = parent.jump, jump.token != lastJumpToken {
                lastJumpToken = jump.token
                scroll(view, toSection: jump.section)
            }
        }

        static func sectionStarts(_ sections: [Section], rowCount: Int, cellWidth: CGFloat) -> [CGFloat] {
            var starts: [CGFloat] = []
            var x: CGFloat = 0
            for section in sections {
                starts.append(x)
                let columns = (section.base.count + max(rowCount, 1) - 1) / max(rowCount, 1)
                x += CGFloat(columns) * cellWidth
            }
            return starts
        }

        private func scroll(_ view: UICollectionView, toSection section: Int) {
            guard starts.indices.contains(section) else { return }
            view.layoutIfNeeded()
            let inset = view.contentInset
            let maxX = max(-inset.left, view.contentSize.width + inset.right - view.bounds.width)
            let x = min(starts[section] - inset.left, maxX)
            // Set first: the jump is the picker's own choice, not a scroll to report back.
            lastSection = section
            view.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        }

        // MARK: Data source

        func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            sections[section].shown.count
        }

        func collectionView(_ collectionView: UICollectionView,
                            cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiGridCell.reuseID,
                                                          for: indexPath)
            if let cell = cell as? EmojiGridCell {
                cell.configure(sections[indexPath.section].shown[indexPath.item], fontSize: fontSize)
            }
            return cell
        }

        // MARK: Delegate

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            collectionView.deselectItem(at: indexPath, animated: false)
            let section = sections[indexPath.section]
            parent.onTap(section.base[indexPath.item], section.shown[indexPath.item])
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating {
                parent.onUserScroll()
            }
            // The section whose start is nearest before the leading edge, one column in.
            let probe = scrollView.contentOffset.x + cellSize.width
            let index = starts.lastIndex(where: { $0 <= probe }) ?? 0
            if index != lastSection {
                lastSection = index
                parent.onSectionChange(index)
            }
        }

        @objc func longPressed(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began,
                  let view = gesture.view as? UICollectionView,
                  let indexPath = view.indexPathForItem(at: gesture.location(in: view)),
                  let attributes = view.layoutAttributesForItem(at: indexPath) else { return }
            let midX = attributes.frame.midX - view.contentOffset.x
            let row = indexPath.item % max(rowCount, 1)
            parent.onLongPress(sections[indexPath.section].base[indexPath.item], midX, row)
        }
    }
}

/// One emoji, with Apple's grey highlight while pressed.
private final class EmojiGridCell: UICollectionViewCell {
    static let reuseID = "EmojiGridCell"

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
        contentView.layer.cornerRadius = 8
        contentView.layer.cornerCurve = .continuous
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(_ emoji: String, fontSize: CGFloat) {
        if label.font.pointSize != fontSize {
            label.font = .systemFont(ofSize: fontSize)
        }
        label.text = emoji
        accessibilityLabel = emoji
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? .systemGray4 : .clear }
    }
}
