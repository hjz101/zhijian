#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// Translucent in-keyboard Emoji, Kaomoji, and symbol picker overlay.
/// Disables iOS 26 UIScrollEdgeEffect on its scroll view and stays below topBarView.
public final class EmojiOverlayView: UIView {
    private enum Tab: Int, CaseIterable {
        case recent = 0
        case emoji = 1
        case kaomoji = 2
        case symbols = 3

        var title: String {
            switch self {
            case .recent: return "最近"
            case .emoji: return "Emoji"
            case .kaomoji: return "颜文字"
            case .symbols: return "符号"
            }
        }
    }

    public var onSelectItem: ((String) -> Void)?
    public var onDismiss: (() -> Void)?

    public let scrollView = UIScrollView()

    private var recentItems: [String] = []
    private var isDarkAppearance: Bool = false
    private var activeTab: Tab = .emoji

    private let dimView = UIView()
    private let cardView = UIView()
    private let segmentedControl = UISegmentedControl(items: Tab.allCases.map(\.title))
    private let closeButton = UIButton(type: .system)
    private let contentContainer = UIView()
    private var itemButtons: [UIButton] = []
    private let emptyLabel = UILabel()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(recentItems: [String], isDarkAppearance: Bool) {
        let appearanceChanged = (self.isDarkAppearance != isDarkAppearance)
        let recentsChanged = (self.recentItems != recentItems)
        self.recentItems = recentItems
        self.isDarkAppearance = isDarkAppearance
        if activeTab == .recent && recentItems.isEmpty {
            activeTab = .emoji
            segmentedControl.selectedSegmentIndex = activeTab.rawValue
        }
        applyAppearance()
        // Avoid rebuilding 200+ buttons and resetting scroll position when tapping items on non-recent tabs.
        if itemButtons.isEmpty || appearanceChanged || (activeTab == .recent && recentsChanged) {
            rebuildGrid()
        }
    }

    private func setupSubviews() {
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.28)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleDismiss))
        dimView.addGestureRecognizer(tap)
        addSubview(dimView)

        cardView.layer.cornerRadius = 12
        cardView.clipsToBounds = true
        addSubview(cardView)

        segmentedControl.selectedSegmentIndex = activeTab.rawValue
        segmentedControl.addTarget(self, action: #selector(handleTabChange), for: .valueChanged)
        cardView.addSubview(segmentedControl)

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.accessibilityLabel = "关闭表情面板"
        closeButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)
        cardView.addSubview(closeButton)

        scrollView.showsVerticalScrollIndicator = true
        disableScrollEdgeEffects(on: scrollView)
        cardView.addSubview(scrollView)
        scrollView.addSubview(contentContainer)

        emptyLabel.text = "暂无最近使用的表情或符号"
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        contentContainer.addSubview(emptyLabel)
    }

    private func applyAppearance() {
        cardView.backgroundColor = isDarkAppearance
            ? UIColor(white: 0.14, alpha: 0.96)
            : UIColor(white: 0.97, alpha: 0.96)
        closeButton.tintColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
        emptyLabel.textColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
    }

    private var currentItems: [String] {
        switch activeTab {
        case .recent:
            return recentItems
        case .emoji:
            return EmojiCatalog.allEmojis
        case .kaomoji:
            return EmojiCatalog.kaomojis
        case .symbols:
            return EmojiCatalog.symbols
        }
    }

    private func rebuildGrid() {
        for btn in itemButtons {
            btn.removeFromSuperview()
        }
        itemButtons.removeAll(keepingCapacity: true)

        let items = currentItems
        emptyLabel.isHidden = !items.isEmpty

        let textColor: UIColor = isDarkAppearance ? .white : .label
        let chipBg: UIColor = isDarkAppearance ? UIColor(white: 0.24, alpha: 1) : UIColor(white: 0.91, alpha: 1)
        let font: UIFont = switch activeTab {
        case .emoji, .recent:
            .systemFont(ofSize: 22)
        case .kaomoji:
            .systemFont(ofSize: 12, weight: .medium)
        case .symbols:
            .systemFont(ofSize: 18, weight: .medium)
        }

        for item in items {
            let button = UIButton(type: .system)
            button.setTitle(item, for: .normal)
            button.titleLabel?.font = font
            button.titleLabel?.lineBreakMode = .byTruncatingTail
            button.setTitleColor(textColor, for: .normal)
            button.backgroundColor = (activeTab == .kaomoji) ? chipBg : .clear
            button.layer.cornerRadius = 8
            button.addAction(UIAction { [weak self] _ in
                self?.onSelectItem?(item)
            }, for: .touchUpInside)
            contentContainer.addSubview(button)
            itemButtons.append(button)
        }

        scrollView.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        dimView.frame = bounds

        let insetX: CGFloat = 10
        let insetY: CGFloat = 8
        let cardW = max(140, bounds.width - insetX * 2)
        let cardH = max(80, bounds.height - insetY * 2)
        cardView.frame = CGRect(x: insetX, y: insetY, width: cardW, height: cardH)

        let headerH: CGFloat = 32
        closeButton.frame = CGRect(x: cardW - 36, y: 6, width: 30, height: headerH)
        segmentedControl.frame = CGRect(x: 10, y: 6, width: max(80, cardW - 52), height: headerH)

        scrollView.frame = CGRect(
            x: 8,
            y: headerH + 12,
            width: max(0, cardW - 16),
            height: max(0, cardH - headerH - 18)
        )

        let width = scrollView.bounds.width
        if itemButtons.isEmpty {
            emptyLabel.frame = CGRect(x: 0, y: 12, width: width, height: 36)
            contentContainer.frame = CGRect(x: 0, y: 0, width: width, height: 60)
            scrollView.contentSize = contentContainer.frame.size
            return
        }

        let columns: Int
        let rowHeight: CGFloat
        let spacing: CGFloat
        switch activeTab {
        case .emoji, .recent:
            columns = max(6, Int(floor(width / 42.0)))
            rowHeight = 38
            spacing = 4
        case .kaomoji:
            columns = max(2, Int(floor(width / 112.0)))
            rowHeight = 34
            spacing = 6
        case .symbols:
            columns = max(6, Int(floor(width / 44.0)))
            rowHeight = 36
            spacing = 4
        }

        let totalGap = CGFloat(columns - 1) * spacing
        let cellW = max(24, floor((width - totalGap) / CGFloat(columns)))
        for (idx, button) in itemButtons.enumerated() {
            let row = idx / columns
            let col = idx % columns
            button.frame = CGRect(
                x: CGFloat(col) * (cellW + spacing),
                y: CGFloat(row) * (rowHeight + spacing),
                width: cellW,
                height: rowHeight
            )
        }
        let rows = (itemButtons.count + columns - 1) / columns
        let contentH = CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * spacing + 6
        contentContainer.frame = CGRect(x: 0, y: 0, width: width, height: contentH)
        scrollView.contentSize = CGSize(width: width, height: contentH)
    }

    @objc private func handleTabChange() {
        activeTab = Tab(rawValue: segmentedControl.selectedSegmentIndex) ?? .emoji
        rebuildGrid()
    }

    @objc private func handleDismiss() {
        onDismiss?()
    }
}
#endif
