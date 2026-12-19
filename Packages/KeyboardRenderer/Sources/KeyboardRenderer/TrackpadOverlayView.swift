#if canImport(UIKit)
import CoreGraphics
import Foundation
import KeyboardRendererCore
import UIKit

/// Full-canvas cursor trackpad overlay allowing precise horizontal & vertical cursor movement
/// via finger panning or 4-way nudge buttons.
public final class TrackpadOverlayView: UIView {
    public var onMoveHorizontal: ((Int) -> Void)?
    public var onMoveVertical: ((Int) -> Void)?
    public var onDismiss: (() -> Void)?

    private let calculator = TrackpadGestureCalculator()
    private let padSurfaceView = UIView()
    private let hintLabel = UILabel()
    private let bottomBar = UIStackView()
    private let leftButton = UIButton(type: .system)
    private let upButton = UIButton(type: .system)
    private let downButton = UIButton(type: .system)
    private let rightButton = UIButton(type: .system)
    private let doneButton = UIButton(type: .system)
    private var lastPanPoint: CGPoint?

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

        padSurfaceView.backgroundColor = isDarkAppearance
            ? UIColor(white: 0.20, alpha: 1.0)
            : UIColor(white: 0.98, alpha: 1.0)
        padSurfaceView.layer.borderColor = (isDarkAppearance ? UIColor.white : UIColor.black)
            .withAlphaComponent(0.12).cgColor

        hintLabel.textColor = isDarkAppearance
            ? UIColor(white: 0.72, alpha: 1.0)
            : UIColor(white: 0.42, alpha: 1.0)

        let btnBg = isDarkAppearance ? UIColor(white: 0.24, alpha: 1.0) : UIColor.white
        let btnFg = isDarkAppearance ? UIColor.white : UIColor.label
        for btn in [leftButton, upButton, downButton, rightButton] {
            btn.backgroundColor = btnBg
            btn.tintColor = btnFg
        }
        doneButton.backgroundColor = .systemBlue
        doneButton.setTitleColor(.white, for: .normal)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let padding: CGFloat = 10
        let barHeight: CGFloat = 38
        let surfaceHeight = max(44, bounds.height - padding * 3 - barHeight)

        padSurfaceView.frame = CGRect(
            x: padding,
            y: padding,
            width: max(0, bounds.width - padding * 2),
            height: surfaceHeight
        )
        hintLabel.frame = padSurfaceView.bounds.insetBy(dx: 16, dy: 8)
        bottomBar.frame = CGRect(
            x: padding,
            y: padSurfaceView.frame.maxY + padding,
            width: max(0, bounds.width - padding * 2),
            height: barHeight
        )
    }

    private func setupViews() {
        padSurfaceView.layer.cornerRadius = 12
        padSurfaceView.layer.borderWidth = 1
        padSurfaceView.isUserInteractionEnabled = true
        addSubview(padSurfaceView)

        hintLabel.text = "滑动触控板移动光标 · 上下跨行 · 左右逐字"
        hintLabel.font = .systemFont(ofSize: 14, weight: .medium)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 2
        hintLabel.isUserInteractionEnabled = false
        padSurfaceView.addSubview(hintLabel)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        padSurfaceView.addGestureRecognizer(pan)

        bottomBar.axis = .horizontal
        bottomBar.alignment = .fill
        bottomBar.distribution = .fillEqually
        bottomBar.spacing = 8
        addSubview(bottomBar)

        configureNudgeButton(leftButton, systemName: "chevron.left", action: #selector(tapLeft))
        configureNudgeButton(upButton, systemName: "chevron.up", action: #selector(tapUp))
        configureNudgeButton(downButton, systemName: "chevron.down", action: #selector(tapDown))
        configureNudgeButton(rightButton, systemName: "chevron.right", action: #selector(tapRight))

        doneButton.setTitle("完成", for: .normal)
        doneButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        doneButton.layer.cornerRadius = 8
        doneButton.addTarget(self, action: #selector(tapDone), for: .touchUpInside)

        for btn in [leftButton, upButton, downButton, rightButton, doneButton] {
            bottomBar.addArrangedSubview(btn)
        }
    }

    private func configureNudgeButton(_ button: UIButton, systemName: String, action: Selector) {
        button.setImage(UIImage(systemName: systemName), for: .normal)
        button.layer.cornerRadius = 8
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: padSurfaceView)
        switch recognizer.state {
        case .began:
            calculator.reset()
            lastPanPoint = point
        case .changed:
            if let last = lastPanPoint {
                let steps = calculator.update(deltaX: point.x - last.x, deltaY: point.y - last.y)
                if steps.horizontalSteps != 0 {
                    onMoveHorizontal?(steps.horizontalSteps)
                }
                if steps.verticalSteps != 0 {
                    onMoveVertical?(steps.verticalSteps)
                }
            }
            lastPanPoint = point
        default:
            calculator.reset()
            lastPanPoint = nil
        }
    }

    @objc private func tapLeft() { onMoveHorizontal?(-1) }
    @objc private func tapRight() { onMoveHorizontal?(1) }
    @objc private func tapUp() { onMoveVertical?(-1) }
    @objc private func tapDown() { onMoveVertical?(1) }
    @objc private func tapDone() { onDismiss?() }
}
#endif
