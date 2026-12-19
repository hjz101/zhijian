#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// Translucent in-keyboard overlay listing saved snippets and prompt templates.
public final class SnippetOverlayView: UIView {
    public var onSelectSnippet: ((SnippetItem) -> Void)?
    public var onDismiss: (() -> Void)?

    public let scrollView = UIScrollView()

    private var snippets: [SnippetItem] = []
    private var isDarkAppearance: Bool = false

    private let dimView = UIView()
    private let cardView = UIView()
    private let headerLabel = UILabel()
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

    public func configure(snippets: [SnippetItem], isDarkAppearance: Bool) {
        self.snippets = snippets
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

        headerLabel.text = "常用语与模板"
        headerLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        cardView.addSubview(headerLabel)

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.accessibilityLabel = "关闭常用语"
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
        closeButton.tintColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
    }

    private func rebuildList() {
        for subview in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        if snippets.isEmpty {
            let emptyLabel = UILabel()
            emptyLabel.text = "暂无常用语，可在 FreeKey 主 App 中添加"
            emptyLabel.font = .systemFont(ofSize: 13)
            emptyLabel.textAlignment = .center
            emptyLabel.numberOfLines = 2
            emptyLabel.textColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1) : .secondaryLabel
            emptyLabel.heightAnchor.constraint(equalToConstant: 48).isActive = true
            listStack.addArrangedSubview(emptyLabel)
            setNeedsLayout()
            return
        }

        for snippet in snippets {
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.filled()
            config.title = snippet.title
            let preview = snippet.content
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            config.subtitle = preview.count > 44 ? String(preview.prefix(44)) + "…" : preview
            config.titleLineBreakMode = .byTruncatingTail
            config.subtitleLineBreakMode = .byTruncatingTail
            config.cornerStyle = .medium
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10)
            config.baseBackgroundColor = isDarkAppearance
                ? UIColor(white: 0.24, alpha: 1)
                : UIColor(white: 0.91, alpha: 1)
            config.baseForegroundColor = isDarkAppearance ? .white : .label
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 13, weight: .semibold)
                return attrs
            }
            config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 11, weight: .regular)
                return attrs
            }
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.addAction(UIAction { [weak self] _ in
                self?.onSelectSnippet?(snippet)
                self?.onDismiss?()
            }, for: .touchUpInside)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
            listStack.addArrangedSubview(button)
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
        headerLabel.frame = CGRect(x: 14, y: 4, width: max(0, cardWidth - 56), height: headerHeight)
        closeButton.frame = CGRect(x: cardWidth - 40, y: 4, width: 34, height: headerHeight)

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
