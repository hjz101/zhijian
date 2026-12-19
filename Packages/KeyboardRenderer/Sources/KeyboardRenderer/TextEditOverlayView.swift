#if canImport(UIKit)
import Foundation
import UIKit

/// Quick text-editing panel positioned below `topBarView` and mutually exclusive with other overlays (F09).
/// Explicitly honors iOS `UITextDocumentProxy` boundaries (cursor navigation, line/word deletion, undo, explicit paste).
public final class TextEditOverlayView: UIView {
    public var onMoveToSentenceStart: (() -> Void)?
    public var onMoveToSentenceEnd: (() -> Void)?
    public var onMoveHorizontal: ((Int) -> Void)?
    public var onMoveVertical: ((Int) -> Void)?
    public var onDeleteWord: (() -> Void)?
    public var onClearLine: (() -> Void)?
    public var onPaste: (() -> Void)?
    public var onUndoDelete: (() -> Void)?
    public var onInsertSpace: (() -> Void)?
    public var onInsertNewline: (() -> Void)?
    public var onDismiss: (() -> Void)?

    private let headerStack = UIStackView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let gridStack = UIStackView()
    private var actionButtons: [UIButton] = []
    private var destructiveButtons: [UIButton] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupViews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(isDarkAppearance: Bool) {
        backgroundColor = isDarkAppearance
            ? UIColor(white: 0.12, alpha: 0.96)
            : UIColor(white: 0.92, alpha: 0.96)

        titleLabel.textColor = isDarkAppearance ? .white : .label
        subtitleLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel

        let btnBg = isDarkAppearance ? UIColor(white: 0.24, alpha: 1.0) : UIColor.white
        let btnFg = isDarkAppearance ? UIColor.white : UIColor.label
        for btn in actionButtons {
            btn.backgroundColor = btnBg
            btn.setTitleColor(btnFg, for: .normal)
            btn.tintColor = btnFg
        }

        let dangerBg = isDarkAppearance
            ? UIColor.systemRed.withAlphaComponent(0.24)
            : UIColor.systemRed.withAlphaComponent(0.12)
        for btn in destructiveButtons {
            btn.backgroundColor = dangerBg
            btn.setTitleColor(.systemRed, for: .normal)
            btn.tintColor = .systemRed
        }

        closeButton.backgroundColor = .systemBlue
        closeButton.setTitleColor(.white, for: .normal)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let padding: CGFloat = 10
        let headerHeight: CGFloat = 30
        headerStack.frame = CGRect(
            x: padding,
            y: padding * 0.7,
            width: max(0, bounds.width - padding * 2),
            height: headerHeight
        )
        let gridY = headerStack.frame.maxY + 8
        gridStack.frame = CGRect(
            x: padding,
            y: gridY,
            width: max(0, bounds.width - padding * 2),
            height: max(0, bounds.height - gridY - padding)
        )
    }

    private func setupViews() {
        titleLabel.text = "快捷编辑"
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)

        subtitleLabel.text = "光标移动 / 删词清行 / 粘贴（系统扩展边界内）"
        subtitleLabel.font = .systemFont(ofSize: 11, weight: .regular)
        subtitleLabel.lineBreakMode = .byTruncatingTail

        closeButton.setTitle("完成", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        closeButton.layer.cornerRadius = 7
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)
        closeButton.setContentHuggingPriority(.required, for: .horizontal)
        closeButton.addTarget(self, action: #selector(tapClose), for: .touchUpInside)

        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.spacing = 8
        headerStack.addArrangedSubview(titleLabel)
        headerStack.addArrangedSubview(subtitleLabel)
        headerStack.addArrangedSubview(closeButton)
        addSubview(headerStack)

        gridStack.axis = .vertical
        gridStack.alignment = .fill
        gridStack.distribution = .fillEqually
        gridStack.spacing = 8
        addSubview(gridStack)

        let rows: [[(title: String, destructive: Bool, selector: Selector)]] = [
            [
                ("⇤ 句首", false, #selector(tapSentenceStart)),
                ("↑ 上行", false, #selector(tapMoveUp)),
                ("↓ 下行", false, #selector(tapMoveDown)),
                ("句尾 ⇥", false, #selector(tapSentenceEnd)),
            ],
            [
                ("← 左移", false, #selector(tapMoveLeft)),
                ("→ 右移", false, #selector(tapMoveRight)),
                ("⌫ 删词", true, #selector(tapDeleteWord)),
                ("清空行", true, #selector(tapClearLine)),
            ],
            [
                ("粘贴", false, #selector(tapPaste)),
                ("撤销删词", false, #selector(tapUndoDelete)),
                ("空格", false, #selector(tapSpace)),
                ("换行", false, #selector(tapNewline)),
            ],
        ]

        for row in rows {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.alignment = .fill
            rowStack.distribution = .fillEqually
            rowStack.spacing = 8
            for item in row {
                let btn = UIButton(type: .system)
                btn.setTitle(item.title, for: .normal)
                btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
                btn.titleLabel?.adjustsFontSizeToFitWidth = true
                btn.titleLabel?.minimumScaleFactor = 0.75
                btn.layer.cornerRadius = 9
                btn.addTarget(self, action: item.selector, for: .touchUpInside)
                if item.destructive {
                    destructiveButtons.append(btn)
                } else {
                    actionButtons.append(btn)
                }
                rowStack.addArrangedSubview(btn)
            }
            gridStack.addArrangedSubview(rowStack)
        }
    }

    @objc private func tapSentenceStart() { onMoveToSentenceStart?() }
    @objc private func tapSentenceEnd() { onMoveToSentenceEnd?() }
    @objc private func tapMoveLeft() { onMoveHorizontal?(-1) }
    @objc private func tapMoveRight() { onMoveHorizontal?(1) }
    @objc private func tapMoveUp() { onMoveVertical?(-1) }
    @objc private func tapMoveDown() { onMoveVertical?(1) }
    @objc private func tapDeleteWord() { onDeleteWord?() }
    @objc private func tapClearLine() { onClearLine?() }
    @objc private func tapPaste() { onPaste?() }
    @objc private func tapUndoDelete() { onUndoDelete?() }
    @objc private func tapSpace() { onInsertSpace?() }
    @objc private func tapNewline() { onInsertNewline?() }
    @objc private func tapClose() { onDismiss?() }
}
#endif
