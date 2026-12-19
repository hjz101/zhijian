#if canImport(UIKit)
import Foundation
import InputEngine
import KeyboardCore
import KeyboardRendererCore
import UIKit

extension UIColor {
    convenience init(freeKeyHex hex: String, fallback: UIColor = .clear) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            self.init(cgColor: fallback.cgColor)
            return
        }

        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        switch cleaned.count {
        case 3: // RGB
            r = CGFloat((value >> 8) & 0xF) / 15.0
            g = CGFloat((value >> 4) & 0xF) / 15.0
            b = CGFloat(value & 0xF) / 15.0
            a = 1.0
        case 4: // RGBA
            r = CGFloat((value >> 12) & 0xF) / 15.0
            g = CGFloat((value >> 8) & 0xF) / 15.0
            b = CGFloat((value >> 4) & 0xF) / 15.0
            a = CGFloat(value & 0xF) / 15.0
        case 6: // RRGGBB
            r = CGFloat((value >> 16) & 0xFF) / 255.0
            g = CGFloat((value >> 8) & 0xFF) / 255.0
            b = CGFloat(value & 0xFF) / 255.0
            a = 1.0
        case 8: // RRGGBBAA
            r = CGFloat((value >> 24) & 0xFF) / 255.0
            g = CGFloat((value >> 16) & 0xFF) / 255.0
            b = CGFloat((value >> 8) & 0xFF) / 255.0
            a = CGFloat(value & 0xFF) / 255.0
        default:
            self.init(cgColor: fallback.cgColor)
            return
        }

        self.init(red: r, green: g, blue: b, alpha: a)
    }
}

/// Lightweight translucent overlay showing synced keyboard presets for in-keyboard switching.
public final class PresetSwitcherOverlayView: UIView {
    public var onSelectPreset: ((UUID) -> Void)?
    public var onDismiss: (() -> Void)?

    private var presets: [PresetSummary] = []
    private var activePresetID: UUID?
    private var isDarkAppearance: Bool = false

    private let dimView = UIView()
    private let cardView = UIView()
    private let headerLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let listStack = UIStackView()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(
        presets: [PresetSummary],
        activePresetID: UUID?,
        isDarkAppearance: Bool
    ) {
        self.presets = presets
        self.activePresetID = activePresetID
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

        headerLabel.text = "切换键盘方案"
        headerLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        cardView.addSubview(headerLabel)

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.accessibilityLabel = "关闭方案列表"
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

        if presets.isEmpty {
            let emptyLabel = UILabel()
            emptyLabel.text = "暂无已同步方案"
            emptyLabel.font = .systemFont(ofSize: 13)
            emptyLabel.textAlignment = .center
            emptyLabel.textColor = isDarkAppearance ? UIColor(white: 0.7, alpha: 1) : .secondaryLabel
            emptyLabel.heightAnchor.constraint(equalToConstant: 44).isActive = true
            listStack.addArrangedSubview(emptyLabel)
            return
        }

        for preset in presets {
            let isSelected = (preset.id == activePresetID)
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.filled()
            config.title = preset.name
            config.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "keyboard")
            config.imagePadding = 8
            config.cornerStyle = .medium
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
            config.baseBackgroundColor = isSelected
                ? .systemBlue
                : (isDarkAppearance ? UIColor(white: 0.24, alpha: 1) : UIColor(white: 0.91, alpha: 1))
            config.baseForegroundColor = isSelected
                ? .white
                : (isDarkAppearance ? .white : .label)
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.addAction(UIAction { [weak self] _ in
                self?.onSelectPreset?(preset.id)
                self?.onDismiss?()
            }, for: .touchUpInside)
            button.heightAnchor.constraint(equalToConstant: 38).isActive = true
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

        scrollView.frame = CGRect(x: 10, y: headerHeight + 6, width: max(0, cardWidth - 20), height: max(0, cardHeight - headerHeight - 14))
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

/// Fixed top bar (default 56 pt): upper 18 pt preedit/banner strip + lower 38 pt toolbar/candidate strip.
/// Automatically injects a fallback globe button when `needsInputModeSwitchKey == true`
/// and the active canvas layer lacks a `.nextKeyboard` key.
public final class KeyboardTopBarView: UIView, UIScrollViewDelegate {
    public var topBarHeight: CGFloat = KeyboardTopBarLayout.defaultTopBarHeight {
        didSet { setNeedsLayout() }
    }

    public var onAction: ((KeyAction) -> Void)?
    public var onSelectCandidate: ((Int) -> Void)?
    public var onSelectCandidateCharacter: ((Int, Bool) -> Void)?
    public var onDeleteCandidate: ((Int) -> Void)?
    public var onRequestMoreCandidates: (() -> Void)?

    public var isTraditionalChinese: Bool = false {
        didSet {
            guard isTraditionalChinese != oldValue else { return }
            rebuildToolbarButtons()
            setNeedsLayout()
        }
    }

    public var unicodeFontStyle: UnicodeFontStyle = .normal {
        didSet {
            guard unicodeFontStyle != oldValue else { return }
            rebuildToolbarButtons()
            setNeedsLayout()
        }
    }

    private var toolbarItems: [ToolbarItemSpec] = ToolbarItemSpec.defaultItems
    private var style = CandidateBarStyle(
        backgroundColor: "#E5E7EB",
        textColor: "#111827",
        highlightedTextColor: "#FFFFFF",
        highlightedBackgroundColor: "#2563EB",
        fontSize: 17,
        preeditTextColor: "#1D4ED8",
        preeditFontSize: 12
    )
    private var preeditText: String = ""
    private var transientBanner: String?
    private var candidates: [CandidateItem] = []
    private var isChineseActive: Bool = true
    private var hasMoreCandidates: Bool = false
    private var isRequestingMoreCandidates: Bool = false
    private var shouldShowFallbackGlobe: Bool = false
    private var activeCandidateActionTarget: CandidateItem?

    private let preeditLabel = UILabel()
    private let separatorLine = UIView()
    private let candidateScrollView = UIScrollView()
    private let candidateStack = UIStackView()
    private let toolbarScrollView = UIScrollView()
    private let toolbarStack = UIStackView()
    private let candidateActionScrollView = UIScrollView()
    private let candidateActionStack = UIStackView()
    private let loadMoreButton = UIButton(type: .system)
    private let fallbackGlobeButton = UIButton(type: .system)

    private var candidateButtonPool: [UIButton] = []
    private var bannerClearWorkItem: DispatchWorkItem?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(
        topBarHeight: CGFloat,
        toolbarItems: [ToolbarItemSpec],
        style: CandidateBarStyle,
        needsInputModeSwitchKey: Bool,
        layerKeys: [CanvasKeySpec]
    ) {
        self.topBarHeight = topBarHeight
        self.toolbarItems = toolbarItems
        self.style = style
        self.shouldShowFallbackGlobe = KeyboardTopBarLayout.shouldInjectFallbackGlobe(
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            layerKeys: layerKeys
        )
        applyStyle()
        rebuildToolbarButtons()
        rebuildCandidateButtons()
        updateVisibility()
        setNeedsLayout()
    }

    public func updateComposition(
        preedit: String,
        candidates: [CandidateItem],
        isChineseActive: Bool,
        hasMoreCandidates: Bool = false
    ) {
        let preeditChanged = (self.preeditText != preedit)
        let languageChanged = (self.isChineseActive != isChineseActive)
        self.preeditText = preedit
        self.candidates = candidates
        self.isChineseActive = isChineseActive
        self.hasMoreCandidates = hasMoreCandidates
        self.isRequestingMoreCandidates = false
        self.activeCandidateActionTarget = nil
        if !preedit.isEmpty, transientBanner != nil {
            bannerClearWorkItem?.cancel()
            bannerClearWorkItem = nil
            transientBanner = nil
        }
        updatePreeditLabel()
        if languageChanged {
            rebuildToolbarButtons()
        }
        rebuildCandidateButtons()
        updateVisibility()
        if preeditChanged || candidates.isEmpty {
            candidateScrollView.setContentOffset(.zero, animated: false)
        }
        setNeedsLayout()
    }

    public func showTransientBanner(_ message: String, duration: TimeInterval = 2.2) {
        bannerClearWorkItem?.cancel()
        transientBanner = message
        updatePreeditLabel()

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.transientBanner = nil
            self.updatePreeditLabel()
        }
        bannerClearWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, duration), execute: workItem)
    }

    private func setupSubviews() {
        clipsToBounds = true

        preeditLabel.lineBreakMode = .byTruncatingHead
        preeditLabel.textAlignment = .left
        addSubview(preeditLabel)

        separatorLine.backgroundColor = UIColor.black.withAlphaComponent(0.08)
        addSubview(separatorLine)

        // Add candidateScrollView before toolbarScrollView so subview discovery order stays stable.
        candidateScrollView.showsHorizontalScrollIndicator = false
        candidateScrollView.alwaysBounceHorizontal = true
        disableScrollEdgeEffects(on: candidateScrollView)
        candidateScrollView.delegate = self
        addSubview(candidateScrollView)

        candidateStack.axis = .horizontal
        candidateStack.alignment = .center
        candidateStack.spacing = 6
        candidateScrollView.addSubview(candidateStack)

        toolbarScrollView.showsHorizontalScrollIndicator = false
        toolbarScrollView.alwaysBounceHorizontal = false
        disableScrollEdgeEffects(on: toolbarScrollView)
        addSubview(toolbarScrollView)

        toolbarStack.axis = .horizontal
        toolbarStack.distribution = .fillEqually
        toolbarStack.alignment = .fill
        toolbarStack.spacing = 4
        toolbarScrollView.addSubview(toolbarStack)

        candidateActionScrollView.showsHorizontalScrollIndicator = false
        candidateActionScrollView.alwaysBounceHorizontal = false
        candidateActionScrollView.isHidden = true
        disableScrollEdgeEffects(on: candidateActionScrollView)
        addSubview(candidateActionScrollView)

        candidateActionStack.axis = .horizontal
        candidateActionStack.alignment = .center
        candidateActionStack.spacing = 6
        candidateActionScrollView.addSubview(candidateActionStack)

        loadMoreButton.setImage(UIImage(systemName: "chevron.right"), for: .normal)
        loadMoreButton.accessibilityLabel = "更多候选词"
        loadMoreButton.addAction(UIAction { [weak self] _ in
            self?.requestMoreCandidatesIfNeeded()
        }, for: .touchUpInside)
        addSubview(loadMoreButton)

        fallbackGlobeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        fallbackGlobeButton.accessibilityLabel = "切换输入法"
        fallbackGlobeButton.addAction(UIAction { [weak self] _ in
            self?.onAction?(.nextKeyboard)
        }, for: .touchUpInside)
        addSubview(fallbackGlobeButton)
    }

    private func applyStyle() {
        backgroundColor = UIColor(freeKeyHex: style.backgroundColor)
        preeditLabel.font = .systemFont(ofSize: CGFloat(style.preeditFontSize), weight: .medium)
        preeditLabel.textColor = UIColor(freeKeyHex: style.preeditTextColor, fallback: .systemBlue)
        let controlTint = UIColor(freeKeyHex: style.textColor, fallback: .label)
        loadMoreButton.tintColor = controlTint
        fallbackGlobeButton.tintColor = controlTint
    }

    private func updatePreeditLabel() {
        if let banner = transientBanner, !banner.isEmpty {
            preeditLabel.text = banner
        } else {
            preeditLabel.text = preeditText
        }
    }

    private func updateVisibility() {
        let isComposing = !candidates.isEmpty
        let showingCandidateActions = isComposing && activeCandidateActionTarget != nil
        toolbarScrollView.isHidden = isComposing
        candidateScrollView.isHidden = !isComposing || showingCandidateActions
        candidateActionScrollView.isHidden = !showingCandidateActions
        loadMoreButton.isHidden = !(isComposing && hasMoreCandidates && !showingCandidateActions)
        fallbackGlobeButton.isHidden = !shouldShowFallbackGlobe
    }

    private func requestMoreCandidatesIfNeeded() {
        guard hasMoreCandidates, !isRequestingMoreCandidates else { return }
        isRequestingMoreCandidates = true
        onRequestMoreCandidates?()
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === candidateScrollView,
              scrollView.isDragging || scrollView.isDecelerating,
              hasMoreCandidates,
              !isRequestingMoreCandidates,
              scrollView.contentSize.width > 0 else {
            return
        }
        if scrollView.contentOffset.x + scrollView.bounds.width >= scrollView.contentSize.width - 24 {
            requestMoreCandidatesIfNeeded()
        }
    }

    private func rebuildToolbarButtons() {
        for subview in toolbarStack.arrangedSubviews {
            toolbarStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        let tint = UIColor(freeKeyHex: style.textColor, fallback: .label)
        let accent = UIColor(freeKeyHex: style.highlightedBackgroundColor, fallback: .systemBlue)
        let activeItems = toolbarItems.filter { item in
            guard item.isEnabled else { return false }
            if shouldShowFallbackGlobe && item.action == .nextKeyboard {
                return false
            }
            return true
        }
        for item in activeItems {
            let button = UIButton(type: .system)
            var config = UIButton.Configuration.plain()
            let title: String
            var isHighlighted = false
            switch item.kind {
            case .toggleLanguage:
                title = isChineseActive ? "中" : "英"
            case .traditionalChinese:
                title = isTraditionalChinese ? "繁" : "简"
                isHighlighted = isTraditionalChinese
            case .unicodeFont:
                title = unicodeFontStyle.shortBadge
                isHighlighted = (unicodeFontStyle != .normal)
            default:
                title = item.title
            }
            config.title = title
            config.image = UIImage(systemName: item.systemImage)
            config.imagePadding = 3
            config.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4)
            config.baseForegroundColor = isHighlighted ? accent : tint
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 12, weight: isHighlighted ? .semibold : .medium)
                return attrs
            }
            button.configuration = config
            button.accessibilityLabel = title
            button.addAction(UIAction { [weak self] _ in
                self?.onAction?(item.action)
            }, for: .touchUpInside)
            toolbarStack.addArrangedSubview(button)
        }
    }

    private func rebuildCandidateButtons() {
        for view in candidateStack.arrangedSubviews {
            candidateStack.removeArrangedSubview(view)
            view.isHidden = true
        }

        let normalText = UIColor(freeKeyHex: style.textColor, fallback: .label)
        let highlightText = UIColor(freeKeyHex: style.highlightedTextColor, fallback: .white)
        let highlightBg = UIColor(freeKeyHex: style.highlightedBackgroundColor, fallback: .systemBlue)
        let font = UIFont.systemFont(ofSize: CGFloat(style.fontSize), weight: .regular)

        for (offset, candidate) in candidates.enumerated() {
            let button: UIButton
            if offset < candidateButtonPool.count {
                button = candidateButtonPool[offset]
            } else {
                button = UIButton(type: .system)
                button.layer.cornerRadius = 6
                button.clipsToBounds = true
                button.addTarget(self, action: #selector(handleCandidateTap(_:)), for: .touchUpInside)
                let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleCandidateLongPress(_:)))
                longPress.minimumPressDuration = 0.38
                longPress.cancelsTouchesInView = true
                button.addGestureRecognizer(longPress)
                candidateButtonPool.append(button)
            }

            let isHighlighted = (offset == 0)
            button.isHidden = false
            button.tag = candidate.index
            var config = UIButton.Configuration.plain()
            config.title = candidate.text
            config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
            config.baseForegroundColor = isHighlighted ? highlightText : normalText
            config.background.backgroundColor = isHighlighted ? highlightBg : .clear
            config.background.cornerRadius = 6
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = font
                return attrs
            }
            button.configuration = config
            candidateStack.addArrangedSubview(button)
        }
    }

    @objc private func handleCandidateTap(_ sender: UIButton) {
        onSelectCandidate?(sender.tag)
    }

    @objc private func handleCandidateLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let button = gesture.view as? UIButton else { return }
        guard let candidate = candidates.first(where: { $0.index == button.tag }) else { return }
        let canPickChars = candidate.text.count >= 2
        let canDelete = candidate.index >= 0
        guard canPickChars || canDelete else { return }
        presentCandidateActionBar(for: candidate)
    }

    private func presentCandidateActionBar(for candidate: CandidateItem) {
        activeCandidateActionTarget = candidate
        for view in candidateActionStack.arrangedSubviews {
            candidateActionStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let accentBg = UIColor(freeKeyHex: style.highlightedBackgroundColor, fallback: .systemBlue)
        let accentFg = UIColor(freeKeyHex: style.highlightedTextColor, fallback: .white)
        let normalFg = UIColor(freeKeyHex: style.textColor, fallback: .label)

        func makeActionButton(title: String, foreground: UIColor, background: UIColor, handler: @escaping () -> Void) -> UIButton {
            let btn = UIButton(type: .system)
            var cfg = UIButton.Configuration.filled()
            cfg.title = title
            cfg.cornerStyle = .capsule
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
            cfg.baseBackgroundColor = background
            cfg.baseForegroundColor = foreground
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 12, weight: .semibold)
                return attrs
            }
            btn.configuration = cfg
            btn.addAction(UIAction { _ in handler() }, for: .touchUpInside)
            return btn
        }

        if candidate.text.count >= 2, let first = candidate.text.first, let last = candidate.text.last {
            candidateActionStack.addArrangedSubview(makeActionButton(title: "取首字「\(first)」", foreground: accentFg, background: accentBg) { [weak self] in
                self?.activeCandidateActionTarget = nil
                self?.updateVisibility()
                self?.onSelectCandidateCharacter?(candidate.index, true)
            })
            candidateActionStack.addArrangedSubview(makeActionButton(title: "取尾字「\(last)」", foreground: accentFg, background: accentBg) { [weak self] in
                self?.activeCandidateActionTarget = nil
                self?.updateVisibility()
                self?.onSelectCandidateCharacter?(candidate.index, false)
            })
        }

        if candidate.index >= 0 {
            candidateActionStack.addArrangedSubview(makeActionButton(title: "删除该词", foreground: .white, background: .systemRed) { [weak self] in
                self?.activeCandidateActionTarget = nil
                self?.updateVisibility()
                self?.onDeleteCandidate?(candidate.index)
            })
        }

        candidateActionStack.addArrangedSubview(makeActionButton(title: "取消", foreground: normalFg, background: UIColor.black.withAlphaComponent(0.08)) { [weak self] in
            self?.activeCandidateActionTarget = nil
            self?.updateVisibility()
        })

        updateVisibility()
        candidateActionScrollView.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let split = KeyboardTopBarLayout.splitHeights(totalHeight: bounds.height > 0 ? bounds.height : topBarHeight)
        preeditLabel.frame = CGRect(x: 10, y: 0, width: max(0, bounds.width - 20), height: split.preeditHeight)
        separatorLine.frame = CGRect(x: 0, y: split.preeditHeight - 0.5, width: bounds.width, height: 0.5)

        let stripY = split.preeditHeight
        let stripH = split.contentHeight
        let globeWidth: CGFloat = shouldShowFallbackGlobe ? 38 : 0

        if shouldShowFallbackGlobe {
            fallbackGlobeButton.frame = CGRect(x: 4, y: stripY, width: globeWidth - 4, height: stripH)
        }

        let contentX = globeWidth + 4
        let contentWidth = max(0, bounds.width - contentX - 4)
        let contentFrame = CGRect(x: contentX, y: stripY, width: contentWidth, height: stripH)
        let showMore = !candidates.isEmpty && hasMoreCandidates && activeCandidateActionTarget == nil
        let moreWidth: CGFloat = showMore ? 32 : 0
        toolbarScrollView.frame = contentFrame
        toolbarStack.distribution = .fill
        let toolbarFit = toolbarStack.systemLayoutSizeFitting(
            CGSize(width: UIView.layoutFittingCompressedSize.width, height: stripH),
            withHorizontalFittingPriority: .fittingSizeLevel,
            verticalFittingPriority: .required
        )
        if toolbarFit.width <= contentWidth {
            toolbarStack.distribution = .fillEqually
            toolbarStack.frame = CGRect(x: 0, y: 0, width: contentWidth, height: stripH)
            toolbarScrollView.contentSize = CGSize(width: contentWidth, height: stripH)
            toolbarScrollView.isScrollEnabled = false
        } else {
            toolbarStack.distribution = .fill
            toolbarStack.frame = CGRect(x: 0, y: 0, width: toolbarFit.width, height: stripH)
            toolbarScrollView.contentSize = CGSize(width: toolbarFit.width, height: stripH)
            toolbarScrollView.isScrollEnabled = true
        }
        candidateScrollView.frame = CGRect(x: contentX, y: stripY, width: max(0, contentWidth - moreWidth), height: stripH)
        loadMoreButton.frame = CGRect(x: contentFrame.maxX - moreWidth, y: stripY, width: moreWidth, height: stripH)

        let fitSize = candidateStack.systemLayoutSizeFitting(
            CGSize(width: UIView.layoutFittingCompressedSize.width, height: stripH),
            withHorizontalFittingPriority: .fittingSizeLevel,
            verticalFittingPriority: .required
        )
        candidateStack.frame = CGRect(x: 0, y: 0, width: fitSize.width, height: stripH)
        candidateScrollView.contentSize = CGSize(width: fitSize.width, height: stripH)

        candidateActionScrollView.frame = contentFrame
        let actionFit = candidateActionStack.systemLayoutSizeFitting(
            CGSize(width: UIView.layoutFittingCompressedSize.width, height: stripH),
            withHorizontalFittingPriority: .fittingSizeLevel,
            verticalFittingPriority: .required
        )
        candidateActionStack.frame = CGRect(x: 0, y: 0, width: max(contentWidth, actionFit.width), height: stripH)
        candidateActionScrollView.contentSize = CGSize(width: actionFit.width, height: stripH)
    }
}

/// Disables iOS 26 automatic Liquid Glass soft-blur scroll edge effects, which otherwise
/// blur the entire 38 pt candidate strip and compact overlay list.
@MainActor
func disableScrollEdgeEffects(on scrollView: UIScrollView) {
    scrollView.contentInsetAdjustmentBehavior = .never
    scrollView.topEdgeEffect.isHidden = true
    scrollView.bottomEdgeEffect.isHidden = true
    scrollView.leftEdgeEffect.isHidden = true
    scrollView.rightEdgeEffect.isHidden = true
}
#endif
