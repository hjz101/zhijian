#if canImport(UIKit)
import CoreGraphics
import Foundation
import UIKit

/// Horizontal multi-candidate pill bubble shown above a key during long-press drag selection.
public final class LongPressCandidatePopupView: UIView {
    private let stackView = UIStackView()
    private var itemLabels: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
        layer.cornerRadius = 10
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.24
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)

        stackView.axis = .horizontal
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.spacing = 4
        addSubview(stackView)
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func show(
        candidates: [String],
        selectedIndex: Int?,
        above keyRect: CGRect,
        in containerBounds: CGRect,
        backgroundColor: UIColor,
        textColor: UIColor,
        accentColor: UIColor
    ) {
        guard !candidates.isEmpty else {
            hide()
            return
        }

        self.backgroundColor = backgroundColor
        let cellWidth: CGFloat = 36
        let padding: CGFloat = 6
        let count = candidates.count
        let desiredWidth = CGFloat(count) * cellWidth + CGFloat(max(0, count - 1)) * 4 + padding * 2
        let width = min(desiredWidth, max(44, containerBounds.width - 8))
        let height: CGFloat = 44

        while itemLabels.count < count {
            let lbl = UILabel()
            lbl.textAlignment = .center
            lbl.font = .systemFont(ofSize: 19, weight: .medium)
            lbl.layer.cornerRadius = 7
            lbl.clipsToBounds = true
            lbl.adjustsFontSizeToFitWidth = true
            lbl.minimumScaleFactor = 0.65
            stackView.addArrangedSubview(lbl)
            itemLabels.append(lbl)
        }

        for idx in itemLabels.indices {
            let lbl = itemLabels[idx]
            if idx < count {
                lbl.isHidden = false
                lbl.text = candidates[idx]
                let isSelected = (idx == selectedIndex)
                lbl.backgroundColor = isSelected ? accentColor : .clear
                lbl.textColor = isSelected ? .white : textColor
            } else {
                lbl.isHidden = true
            }
        }

        var x = keyRect.midX - width * 0.5
        x = min(max(4, x), max(4, containerBounds.width - width - 4))
        let y = max(2, keyRect.minY - height - 6)

        frame = CGRect(x: x, y: y, width: width, height: height)
        stackView.frame = bounds.insetBy(dx: padding, dy: 5)
        isHidden = false
    }

    public func hide() {
        isHidden = true
    }
}
#endif
