#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// Side control rail occupying the 18% margin in portrait one-handed mode,
/// offering one-tap expand-to-full-width and left/right handedness flip.
public final class OneHandedSideRailView: UIView {
    public var onExpand: (() -> Void)?
    public var onFlipSide: (() -> Void)?

    private let stackView = UIStackView()
    private let expandButton = UIButton(type: .system)
    private let flipButton = UIButton(type: .system)

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(mode: OneHandedMode, isDarkAppearance: Bool) {
        let tint: UIColor = isDarkAppearance ? UIColor(white: 0.88, alpha: 1) : .label
        let bg: UIColor = isDarkAppearance
            ? UIColor(white: 0.22, alpha: 0.85)
            : UIColor(white: 0.92, alpha: 0.90)

        var expandCfg = UIButton.Configuration.filled()
        expandCfg.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right")
        expandCfg.baseBackgroundColor = bg
        expandCfg.baseForegroundColor = tint
        expandCfg.cornerStyle = .medium
        expandButton.configuration = expandCfg

        var flipCfg = UIButton.Configuration.filled()
        flipCfg.image = UIImage(systemName: mode == .right ? "arrow.left" : "arrow.right")
        flipCfg.baseBackgroundColor = bg
        flipCfg.baseForegroundColor = tint
        flipCfg.cornerStyle = .medium
        flipButton.configuration = flipCfg
        flipButton.accessibilityLabel = mode == .right ? "切到左手模式" : "切到右手模式"
    }

    private func setupSubviews() {
        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.distribution = .equalSpacing
        stackView.spacing = 16
        addSubview(stackView)

        expandButton.accessibilityLabel = "恢复全宽键盘"
        expandButton.addAction(UIAction { [weak self] _ in
            self?.onExpand?()
        }, for: .touchUpInside)

        flipButton.addAction(UIAction { [weak self] _ in
            self?.onFlipSide?()
        }, for: .touchUpInside)

        stackView.addArrangedSubview(expandButton)
        stackView.addArrangedSubview(flipButton)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let btnSize = min(44, max(32, bounds.width - 12))
        let totalH = btnSize * 2 + 16
        let y = max(8, (bounds.height - totalH) * 0.5)
        let x = max(0, (bounds.width - btnSize) * 0.5)
        stackView.frame = CGRect(x: x, y: y, width: btnSize, height: totalH)
        expandButton.frame = CGRect(x: 0, y: 0, width: btnSize, height: btnSize)
        flipButton.frame = CGRect(x: 0, y: btnSize + 16, width: btnSize, height: btnSize)
    }
}
#endif
