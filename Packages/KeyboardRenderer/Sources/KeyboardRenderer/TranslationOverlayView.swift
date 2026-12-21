#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// F12 Live Translation overlay positioned beneath `topBarView` and mutually exclusive with other overlays.
/// Privacy & safety: never auto-overwrites user text; requires explicit tap on "替换原文" or "追加上屏".
public final class TranslationOverlayView: UIView {
    public var onSelectTargetLanguage: ((TranslationLanguage) -> Void)?
    public var onRequestTranslate: ((String, TranslationLanguage) -> Void)?
    public var onRefreshContext: (() -> Void)?
    public var onReplaceText: ((String, String) -> Void)?
    public var onAppendText: ((String) -> Void)?
    public var onCancel: (() -> Void)?
    public var onDismiss: (() -> Void)?

    public private(set) var sourceText: String = ""
    public private(set) var translatedText: String = ""
    public private(set) var targetLanguage: TranslationLanguage = .en
    public private(set) var isLoading: Bool = false

    private var isDarkAppearance: Bool = false

    private let headerStack = UIStackView()
    private let titleLabel = UILabel()
    private let languageButton = UIButton(type: .system)
    private let translateButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    private let sourceCard = UIView()
    private let sourceLabel = UILabel()
    private let refreshButton = UIButton(type: .system)

    private let resultScrollView = UIScrollView()
    private let resultLabel = UILabel()
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private let footerStack = UIStackView()
    private let replaceButton = UIButton(type: .system)
    private let appendButton = UIButton(type: .system)

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupViews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(
        sourceText: String,
        targetLanguage: TranslationLanguage,
        isDarkAppearance: Bool
    ) {
        self.sourceText = sourceText
        self.targetLanguage = targetLanguage
        self.isDarkAppearance = isDarkAppearance
        applyAppearance()
        updateLanguageButtonTitle()
        updateSourceDisplay()
        if !isLoading && translatedText.isEmpty {
            statusLabel.text = sourceText.isEmpty
                ? "请先在输入框输入文本，再点「翻译」"
                : "点击「翻译」将上文译为\(targetLanguage.displayName)"
            resultLabel.text = ""
        }
        updateActionButtons()
    }

    public func applyAppearance(isDarkAppearance: Bool) {
        self.isDarkAppearance = isDarkAppearance
        applyAppearance()
    }

    public func setLoading(_ loading: Bool, statusMessage: String? = nil) {
        isLoading = loading
        if loading {
            translatedText = ""
            resultLabel.text = ""
            statusLabel.text = statusMessage ?? "正在翻译为\(targetLanguage.displayName)…"
            spinner.startAnimating()
            translateButton.setTitle("取消", for: .normal)
        } else {
            spinner.stopAnimating()
            translateButton.setTitle("翻译", for: .normal)
        }
        updateActionButtons()
        setNeedsLayout()
    }

    public func setResult(_ text: String, engineLabel: String) {
        isLoading = false
        spinner.stopAnimating()
        translateButton.setTitle("翻译", for: .normal)
        translatedText = text
        resultLabel.text = text
        statusLabel.text = "译文预览（\(engineLabel)）· 点击下方确认上屏"
        statusLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel
        updateActionButtons()
        setNeedsLayout()
    }

    public func setError(_ message: String) {
        isLoading = false
        spinner.stopAnimating()
        translateButton.setTitle("翻译", for: .normal)
        translatedText = ""
        resultLabel.text = ""
        statusLabel.text = message
        statusLabel.textColor = .systemOrange
        updateActionButtons()
        setNeedsLayout()
    }

    public func resetTransientOutput() {
        isLoading = false
        spinner.stopAnimating()
        translateButton.setTitle("翻译", for: .normal)
        translatedText = ""
        resultLabel.text = ""
        updateActionButtons()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 10
        let width = max(0, bounds.width - pad * 2)
        let headerH: CGFloat = 30
        let sourceH: CGFloat = 32
        let footerH: CGFloat = 34

        headerStack.frame = CGRect(x: pad, y: 7, width: width, height: headerH)
        sourceCard.frame = CGRect(x: pad, y: headerStack.frame.maxY + 6, width: width, height: sourceH)

        let refreshW: CGFloat = 30
        refreshButton.frame = CGRect(x: max(0, sourceCard.bounds.width - refreshW - 4), y: 2, width: refreshW, height: sourceH - 4)
        sourceLabel.frame = CGRect(x: 8, y: 2, width: max(0, refreshButton.frame.minX - 10), height: sourceH - 4)

        let footerY = max(sourceCard.frame.maxY + 8, bounds.height - footerH - 8)
        footerStack.frame = CGRect(x: pad, y: footerY, width: width, height: footerH)

        let resultY = sourceCard.frame.maxY + 6
        let resultH = max(32, footerY - resultY - 6)
        resultScrollView.frame = CGRect(x: pad, y: resultY, width: width, height: resultH)

        let contentW = max(0, resultScrollView.bounds.width - 16)
        let statusFit = statusLabel.sizeThatFits(CGSize(width: contentW, height: .greatestFiniteMagnitude))
        statusLabel.frame = CGRect(x: 8, y: 6, width: contentW, height: ceil(statusFit.height))

        if isLoading {
            spinner.center = CGPoint(x: resultScrollView.bounds.midX, y: max(statusLabel.frame.maxY + 18, resultScrollView.bounds.midY + 6))
            resultLabel.frame = .zero
            resultScrollView.contentSize = CGSize(width: resultScrollView.bounds.width, height: max(resultH, statusLabel.frame.maxY + 32))
        } else {
            let textY = statusLabel.frame.maxY + 4
            let textFit = resultLabel.sizeThatFits(CGSize(width: contentW, height: .greatestFiniteMagnitude))
            resultLabel.frame = CGRect(x: 8, y: textY, width: contentW, height: ceil(textFit.height))
            resultScrollView.contentSize = CGSize(
                width: resultScrollView.bounds.width,
                height: max(resultH, resultLabel.frame.maxY + 8)
            )
        }
    }

    private func setupViews() {
        titleLabel.text = "边打边译"
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)

        languageButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        languageButton.layer.cornerRadius = 7
        languageButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        languageButton.addTarget(self, action: #selector(tapCycleLanguage), for: .touchUpInside)

        translateButton.setTitle("翻译", for: .normal)
        translateButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        translateButton.layer.cornerRadius = 7
        translateButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        translateButton.addTarget(self, action: #selector(tapTranslateOrCancel), for: .touchUpInside)

        closeButton.setTitle("完成", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        closeButton.layer.cornerRadius = 7
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        closeButton.setContentHuggingPriority(.required, for: .horizontal)
        closeButton.addTarget(self, action: #selector(tapClose), for: .touchUpInside)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        headerStack.axis = .horizontal
        headerStack.alignment = .center
        headerStack.spacing = 6
        headerStack.addArrangedSubview(titleLabel)
        headerStack.addArrangedSubview(languageButton)
        headerStack.addArrangedSubview(spacer)
        headerStack.addArrangedSubview(translateButton)
        headerStack.addArrangedSubview(closeButton)
        addSubview(headerStack)

        sourceCard.layer.cornerRadius = 8
        sourceLabel.font = .systemFont(ofSize: 12, weight: .regular)
        sourceLabel.lineBreakMode = .byTruncatingHead
        sourceCard.addSubview(sourceLabel)

        refreshButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        refreshButton.accessibilityLabel = "刷新待译文本"
        refreshButton.addTarget(self, action: #selector(tapRefresh), for: .touchUpInside)
        sourceCard.addSubview(refreshButton)
        addSubview(sourceCard)

        resultScrollView.layer.cornerRadius = 9
        resultScrollView.alwaysBounceVertical = true
        disableScrollEdgeEffects(on: resultScrollView)
        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.numberOfLines = 0
        resultLabel.font = .systemFont(ofSize: 14, weight: .regular)
        resultLabel.numberOfLines = 0
        spinner.hidesWhenStopped = true
        resultScrollView.addSubview(statusLabel)
        resultScrollView.addSubview(resultLabel)
        resultScrollView.addSubview(spinner)
        addSubview(resultScrollView)

        replaceButton.setTitle("替换原文", for: .normal)
        replaceButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        replaceButton.layer.cornerRadius = 8
        replaceButton.addTarget(self, action: #selector(tapReplace), for: .touchUpInside)

        appendButton.setTitle("追加上屏", for: .normal)
        appendButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        appendButton.layer.cornerRadius = 8
        appendButton.addTarget(self, action: #selector(tapAppend), for: .touchUpInside)

        footerStack.axis = .horizontal
        footerStack.alignment = .fill
        footerStack.distribution = .fillEqually
        footerStack.spacing = 8
        footerStack.addArrangedSubview(replaceButton)
        footerStack.addArrangedSubview(appendButton)
        addSubview(footerStack)

        applyAppearance()
        updateLanguageButtonTitle()
        updateActionButtons()
    }

    private func applyAppearance() {
        backgroundColor = isDarkAppearance
            ? UIColor(white: 0.12, alpha: 0.97)
            : UIColor(white: 0.92, alpha: 0.97)

        titleLabel.textColor = isDarkAppearance ? .white : .label
        let chipBg = isDarkAppearance ? UIColor(white: 0.24, alpha: 1.0) : UIColor.white
        let chipFg = isDarkAppearance ? UIColor.white : UIColor.label

        languageButton.backgroundColor = chipBg
        languageButton.setTitleColor(chipFg, for: .normal)

        translateButton.backgroundColor = .systemBlue
        translateButton.setTitleColor(.white, for: .normal)

        closeButton.backgroundColor = chipBg
        closeButton.setTitleColor(chipFg, for: .normal)

        sourceCard.backgroundColor = isDarkAppearance ? UIColor(white: 0.18, alpha: 1.0) : UIColor.white.withAlphaComponent(0.85)
        sourceLabel.textColor = isDarkAppearance ? UIColor(white: 0.85, alpha: 1.0) : .label
        refreshButton.tintColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1.0) : .secondaryLabel

        resultScrollView.backgroundColor = isDarkAppearance ? UIColor(white: 0.17, alpha: 1.0) : UIColor.white
        resultLabel.textColor = isDarkAppearance ? .white : .label
        statusLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel
        spinner.color = isDarkAppearance ? .white : .gray

        replaceButton.backgroundColor = .systemBlue
        replaceButton.setTitleColor(.white, for: .normal)
        appendButton.backgroundColor = chipBg
        appendButton.setTitleColor(chipFg, for: .normal)
    }

    private func updateLanguageButtonTitle() {
        languageButton.setTitle("译为：\(targetLanguage.displayName) ▾", for: .normal)
    }

    private func updateSourceDisplay() {
        if sourceText.isEmpty {
            sourceLabel.text = "原文：（空，先输入文字或点右侧刷新）"
        } else {
            sourceLabel.text = "原文：\(sourceText)"
        }
    }

    private func updateActionButtons() {
        let hasOutput = !translatedText.isEmpty && !isLoading
        replaceButton.isEnabled = hasOutput && !sourceText.isEmpty
        replaceButton.alpha = replaceButton.isEnabled ? 1.0 : 0.4
        appendButton.isEnabled = hasOutput
        appendButton.alpha = appendButton.isEnabled ? 1.0 : 0.4
    }

    @objc private func tapCycleLanguage() {
        let all = TranslationLanguage.allCases
        guard let idx = all.firstIndex(of: targetLanguage) else { return }
        targetLanguage = all[(idx + 1) % all.count]
        updateLanguageButtonTitle()
        onSelectTargetLanguage?(targetLanguage)
    }

    @objc private func tapTranslateOrCancel() {
        if isLoading {
            onCancel?()
            setLoading(false)
            statusLabel.text = "已取消翻译。"
            return
        }
        onRequestTranslate?(sourceText, targetLanguage)
    }

    @objc private func tapRefresh() {
        onRefreshContext?()
    }

    @objc private func tapReplace() {
        guard !translatedText.isEmpty else { return }
        onReplaceText?(sourceText, translatedText)
    }

    @objc private func tapAppend() {
        guard !translatedText.isEmpty else { return }
        onAppendText?(translatedText)
    }

    @objc private func tapClose() {
        if isLoading {
            onCancel?()
            setLoading(false)
        }
        onDismiss?()
    }
}
#endif
