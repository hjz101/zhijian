#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// Translucent in-keyboard clipboard history overlay with explicit capture, pin/unpin,
/// per-entry delete, and clear-unpinned actions. Never polls UIPasteboard silently.
public final class ClipboardOverlayView: UIView {
    public var onSelectEntry: ((ClipboardEntry) -> Void)?
    public var onCaptureClipboard: (() -> Void)?
    public var onTogglePin: ((UUID) -> Void)?
    public var onDeleteEntry: ((UUID) -> Void)?
    public var onClearUnpinned: (() -> Void)?
    public var onDismiss: (() -> Void)?

    public let scrollView = UIScrollView()

    private var entries: [ClipboardEntry] = []
    private var isDarkAppearance: Bool = false

    private let dimView = UIView()
    private let cardView = UIView()
    private let headerLabel = UILabel()
    private let captureButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let listStack = UIStackView()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(entries: [ClipboardEntry], isDarkAppearance: Bool) {
        self.entries = entries
        self.isDarkAppearance = isDarkAppearance
        applyAppearance()
        rebuildList()
    }

    private func setupSubviews() {
        dimView.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleDismiss))
        dimView.addGestureRecognizer(tap)
        addSubview(dimView)

        cardView.layer.cornerRadius = 12
        cardView.clipsToBounds = true
        addSubview(cardView)

        headerLabel.text = "剪贴板历史"
        headerLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        cardView.addSubview(headerLabel)

        var capCfg = UIButton.Configuration.tinted()
        capCfg.title = "读取"
        capCfg.image = UIImage(systemName: "doc.on.clipboard")
        capCfg.imagePadding = 3
        capCfg.cornerStyle = .capsule
        capCfg.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8)
        capCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attrs = incoming
            attrs.font = .systemFont(ofSize: 12, weight: .medium)
            return attrs
        }
        captureButton.configuration = capCfg
        captureButton.accessibilityLabel = "读取当前剪贴板"
        captureButton.addAction(UIAction { [weak self] _ in
            self?.onCaptureClipboard?()
        }, for: .touchUpInside)
        cardView.addSubview(captureButton)

        var clrCfg = UIButton.Configuration.plain()
        clrCfg.title = "清空"
        clrCfg.contentInsets = NSDirectionalEdgeInsets(top: 3, leading: 6, bottom: 3, trailing: 6)
        clrCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attrs = incoming
            attrs.font = .systemFont(ofSize: 12, weight: .medium)
            return attrs
        }
        clearButton.configuration = clrCfg
        clearButton.accessibilityLabel = "清空未置顶剪贴板"
        clearButton.addAction(UIAction { [weak self] _ in
            self?.onClearUnpinned?()
        }, for: .touchUpInside)
        cardView.addSubview(clearButton)

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.accessibilityLabel = "关闭剪贴板历史"
        closeButton.addTarget(self, action: #selector(handleDismiss), for: .touchUpInside)
        cardView.addSubview(closeButton)

        scrollView.showsVerticalScrollIndicator = true
        disableScrollEdgeEffects(on: scrollView)
        cardView.addSubview(scrollView)

        listStack.axis = .vertical
        listStack.spacing = 6
        scrollView.addSubview(listStack)
    }

    private func applyAppearance() {
        cardView.backgroundColor = isDarkAppearance
            ? UIColor(white: 0.14, alpha: 0.96)
            : UIColor(white: 0.97, alpha: 0.96)
        headerLabel.textColor = isDarkAppearance ? .white : .label
        clearButton.tintColor = .systemRed
        closeButton.tintColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
    }

    private func rebuildList() {
        for subview in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        if entries.isEmpty {
            let emptyLabel = UILabel()
            emptyLabel.text = "点击右上角「读取」手动保存当前剪贴板内容（需开启完全访问）"
            emptyLabel.font = .systemFont(ofSize: 12)
            emptyLabel.textAlignment = .center
            emptyLabel.numberOfLines = 2
            emptyLabel.textColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
            emptyLabel.heightAnchor.constraint(equalToConstant: 48).isActive = true
            listStack.addArrangedSubview(emptyLabel)
            setNeedsLayout()
            return
        }

        for entry in entries {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 4

            let insertButton = UIButton(type: .system)
            var cfg = UIButton.Configuration.filled()
            let singleLine = entry.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            cfg.title = singleLine.count > 56 ? String(singleLine.prefix(56)) + "…" : singleLine
            cfg.titleLineBreakMode = .byTruncatingTail
            cfg.cornerStyle = .medium
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 8)
            cfg.baseBackgroundColor = isDarkAppearance
                ? UIColor(white: 0.24, alpha: 1)
                : UIColor(white: 0.91, alpha: 1)
            cfg.baseForegroundColor = isDarkAppearance ? .white : .label
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 13, weight: .regular)
                return attrs
            }
            insertButton.configuration = cfg
            insertButton.contentHorizontalAlignment = .leading
            insertButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
            insertButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            insertButton.addAction(UIAction { [weak self] _ in
                self?.onSelectEntry?(entry)
                self?.onDismiss?()
            }, for: .touchUpInside)
            insertButton.heightAnchor.constraint(equalToConstant: 36).isActive = true

            let pinButton = UIButton(type: .system)
            pinButton.setImage(UIImage(systemName: entry.isPinned ? "pin.fill" : "pin"), for: .normal)
            pinButton.tintColor = entry.isPinned ? .systemOrange : (isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel)
            pinButton.accessibilityLabel = entry.isPinned ? "取消置顶" : "置顶"
            pinButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
            pinButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
            pinButton.addAction(UIAction { [weak self] _ in
                self?.onTogglePin?(entry.id)
            }, for: .touchUpInside)

            let deleteButton = UIButton(type: .system)
            deleteButton.setImage(UIImage(systemName: "trash"), for: .normal)
            deleteButton.tintColor = .systemRed
            deleteButton.accessibilityLabel = "删除"
            deleteButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
            deleteButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
            deleteButton.addAction(UIAction { [weak self] _ in
                self?.onDeleteEntry?(entry.id)
            }, for: .touchUpInside)

            row.addArrangedSubview(insertButton)
            row.addArrangedSubview(pinButton)
            row.addArrangedSubview(deleteButton)
            listStack.addArrangedSubview(row)
        }
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        dimView.frame = bounds

        let horizontalInset: CGFloat = 12
        let verticalInset: CGFloat = 10
        let cardWidth = max(120, bounds.width - horizontalInset * 2)
        let cardHeight = max(80, bounds.height - verticalInset * 2)
        cardView.frame = CGRect(x: horizontalInset, y: verticalInset, width: cardWidth, height: cardHeight)

        let headerHeight: CGFloat = 34
        let closeW: CGFloat = 32
        let clearW: CGFloat = 44
        let captureW: CGFloat = 70
        let closeX = cardWidth - closeW - 6
        let clearX = closeX - clearW - 2
        let captureX = clearX - captureW - 4

        closeButton.frame = CGRect(x: closeX, y: 4, width: closeW, height: headerHeight)
        clearButton.frame = CGRect(x: clearX, y: 4, width: clearW, height: headerHeight)
        captureButton.frame = CGRect(x: captureX, y: 5, width: captureW, height: headerHeight - 2)
        headerLabel.frame = CGRect(x: 14, y: 4, width: max(0, captureX - 18), height: headerHeight)

        scrollView.frame = CGRect(
            x: 10,
            y: headerHeight + 6,
            width: max(0, cardWidth - 20),
            height: max(0, cardHeight - headerHeight - 14)
        )
        let width = scrollView.bounds.width
        let stackSize = listStack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        listStack.frame = CGRect(x: 0, y: 0, width: width, height: stackSize.height)
        scrollView.contentSize = CGSize(width: width, height: stackSize.height)
    }

    @objc private func handleDismiss() {
        onDismiss?()
    }
}
#endif
