#if canImport(UIKit)
import Foundation
import KeyboardCore
import UIKit

/// F13 AI Writing Assistant overlay (polish / tone / summarize / continue) positioned beneath `topBarView`.
/// Privacy & safety: only invokes inference on explicit prompt tap; shows preview before user taps "替换原文" or "追加上屏".
public final class AIAssistOverlayView: UIView {
    public var onSelectPrompt: ((AIPromptPreset, String) -> Void)?
    public var onRefreshContext: (() -> Void)?
    public var onReplaceText: ((String, String) -> Void)?
    public var onAppendText: ((String) -> Void)?
    public var onCancel: (() -> Void)?
    public var onDismiss: (() -> Void)?

    public private(set) var contextText: String = ""
    public private(set) var generatedText: String = ""
    public private(set) var presets: [AIPromptPreset] = AIPromptPreset.defaultPresets
    public private(set) var selectedPreset: AIPromptPreset?
    public private(set) var isLoading: Bool = false

    private var isDarkAppearance: Bool = false

    private let headerStack = UIStackView()
    private let titleLabel = UILabel()
    private let refreshButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    private let chipScrollView = UIScrollView()
    private let chipStack = UIStackView()

    private let resultScrollView = UIScrollView()
    private let statusLabel = UILabel()
    private let resultLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private let footerStack = UIStackView()
    private let replaceButton = UIButton(type: .system)
    private let appendButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupViews()
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func configure(
        contextText: String,
        presets: [AIPromptPreset],
        isDarkAppearance: Bool
    ) {
        self.contextText = contextText
        self.presets = presets.isEmpty ? AIPromptPreset.defaultPresets : presets
        self.isDarkAppearance = isDarkAppearance
        rebuildPromptChips()
        applyAppearance()
        if !isLoading && generatedText.isEmpty {
            if contextText.isEmpty {
                statusLabel.text = "未读取到光标前文本，请先输入文字再点击上方指令。"
                resultLabel.text = ""
            } else {
                statusLabel.text = "已截取光标前 \(contextText.count) 字 · 选择指令开始生成"
                resultLabel.text = contextText
            }
        }
        updateActionButtons()
        setNeedsLayout()
    }

    public func applyAppearance(isDarkAppearance: Bool) {
        self.isDarkAppearance = isDarkAppearance
        applyAppearance()
        rebuildPromptChips()
    }

    public func setLoading(_ loading: Bool, preset: AIPromptPreset? = nil) {
        isLoading = loading
        if let preset {
            selectedPreset = preset
        }
        cancelButton.isHidden = !loading
        if loading {
            generatedText = ""
            resultLabel.text = ""
            statusLabel.text = "正在执行「\(selectedPreset?.title ?? "AI 助手")」…"
            statusLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        updateActionButtons()
        setNeedsLayout()
    }

    public func setResult(_ text: String, engineLabel: String) {
        isLoading = false
        cancelButton.isHidden = true
        spinner.stopAnimating()
        generatedText = text
        resultLabel.text = text
        statusLabel.text = "「\(selectedPreset?.title ?? "AI")」预览（\(engineLabel)）· 请确认上屏"
        statusLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel
        updateActionButtons()
        setNeedsLayout()
    }

    public func setError(_ message: String) {
        isLoading = false
        cancelButton.isHidden = true
        spinner.stopAnimating()
        generatedText = ""
        resultLabel.text = ""
        statusLabel.text = message
        statusLabel.textColor = .systemOrange
        updateActionButtons()
        setNeedsLayout()
    }

    public func resetTransientOutput() {
        isLoading = false
        cancelButton.isHidden = true
        spinner.stopAnimating()
        generatedText = ""
        resultLabel.text = ""
        updateActionButtons()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = 10
        let width = max(0, bounds.width - pad * 2)
        let headerH: CGFloat = 28
        let chipH: CGFloat = 32
        let footerH: CGFloat = 34

        headerStack.frame = CGRect(x: pad, y: 6, width: width, height: headerH)
        chipScrollView.frame = CGRect(x: pad, y: headerStack.frame.maxY + 6, width: width, height: chipH)

        let chipSize = chipStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        chipStack.frame = CGRect(x: 0, y: 0, width: max(width, chipSize.width), height: chipH)
        chipScrollView.contentSize = CGSize(width: chipStack.frame.width, height: chipH)

        let footerY = max(chipScrollView.frame.maxY + 8, bounds.height - footerH - 8)
        footerStack.frame = CGRect(x: pad, y: footerY, width: width, height: footerH)

        let resultY = chipScrollView.frame.maxY + 6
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
        titleLabel.text = "AI 润色助手"
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)

        refreshButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        refreshButton.accessibilityLabel = "刷新光标上下文"
        refreshButton.addTarget(self, action: #selector(tapRefresh), for: .touchUpInside)

        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        cancelButton.layer.cornerRadius = 7
        cancelButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        cancelButton.isHidden = true
        cancelButton.addTarget(self, action: #selector(tapCancel), for: .touchUpInside)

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
        headerStack.addArrangedSubview(refreshButton)
        headerStack.addArrangedSubview(spacer)
        headerStack.addArrangedSubview(cancelButton)
        headerStack.addArrangedSubview(closeButton)
        addSubview(headerStack)

        chipScrollView.showsHorizontalScrollIndicator = false
        chipScrollView.alwaysBounceHorizontal = true
        disableScrollEdgeEffects(on: chipScrollView)
        chipStack.axis = .horizontal
        chipStack.alignment = .center
        chipStack.spacing = 6
        chipScrollView.addSubview(chipStack)
        addSubview(chipScrollView)

        resultScrollView.layer.cornerRadius = 9
        resultScrollView.alwaysBounceVertical = true
        disableScrollEdgeEffects(on: resultScrollView)
        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.numberOfLines = 0
        resultLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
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

        retryButton.setTitle("重试", for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        retryButton.layer.cornerRadius = 8
        retryButton.addTarget(self, action: #selector(tapRetry), for: .touchUpInside)

        footerStack.axis = .horizontal
        footerStack.alignment = .fill
        footerStack.distribution = .fillEqually
        footerStack.spacing = 8
        footerStack.addArrangedSubview(replaceButton)
        footerStack.addArrangedSubview(appendButton)
        footerStack.addArrangedSubview(retryButton)
        addSubview(footerStack)

        rebuildPromptChips()
        applyAppearance()
        updateActionButtons()
    }

    private func rebuildPromptChips() {
        for subview in chipStack.arrangedSubviews {
            chipStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        let chipBg = isDarkAppearance ? UIColor(white: 0.24, alpha: 1.0) : UIColor.white
        let chipFg = isDarkAppearance ? UIColor.white : UIColor.label

        for preset in presets {
            let btn = UIButton(type: .system)
            var config = UIButton.Configuration.filled()
            config.title = preset.title
            let isSelected = (preset.id == selectedPreset?.id)
            config.baseBackgroundColor = isSelected ? .systemBlue : chipBg
            config.baseForegroundColor = isSelected ? .white : chipFg
            config.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
            config.cornerStyle = .medium
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var attrs = incoming
                attrs.font = .systemFont(ofSize: 12, weight: .medium)
                return attrs
            }
            btn.configuration = config
            btn.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.selectedPreset = preset
                self.rebuildPromptChips()
                self.onSelectPrompt?(preset, self.contextText)
            }, for: .touchUpInside)
            chipStack.addArrangedSubview(btn)
        }
    }

    private func applyAppearance() {
        backgroundColor = isDarkAppearance
            ? UIColor(white: 0.12, alpha: 0.97)
            : UIColor(white: 0.92, alpha: 0.97)

        titleLabel.textColor = isDarkAppearance ? .white : .label
        refreshButton.tintColor = isDarkAppearance ? UIColor(white: 0.72, alpha: 1.0) : .secondaryLabel

        let btnBg = isDarkAppearance ? UIColor(white: 0.24, alpha: 1.0) : UIColor.white
        let btnFg = isDarkAppearance ? UIColor.white : UIColor.label

        cancelButton.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.2)
        cancelButton.setTitleColor(.systemOrange, for: .normal)
        closeButton.backgroundColor = btnBg
        closeButton.setTitleColor(btnFg, for: .normal)

        resultScrollView.backgroundColor = isDarkAppearance ? UIColor(white: 0.17, alpha: 1.0) : UIColor.white
        resultLabel.textColor = isDarkAppearance ? .white : .label
        statusLabel.textColor = isDarkAppearance ? UIColor(white: 0.68, alpha: 1.0) : .secondaryLabel
        spinner.color = isDarkAppearance ? .white : .gray

        replaceButton.backgroundColor = .systemBlue
        replaceButton.setTitleColor(.white, for: .normal)
        appendButton.backgroundColor = btnBg
        appendButton.setTitleColor(btnFg, for: .normal)
        retryButton.backgroundColor = btnBg
        retryButton.setTitleColor(btnFg, for: .normal)
    }

    private func updateActionButtons() {
        let hasOutput = !generatedText.isEmpty && !isLoading
        replaceButton.isEnabled = hasOutput && !contextText.isEmpty
        replaceButton.alpha = replaceButton.isEnabled ? 1.0 : 0.4
        appendButton.isEnabled = hasOutput
        appendButton.alpha = appendButton.isEnabled ? 1.0 : 0.4
        retryButton.isEnabled = !isLoading && selectedPreset != nil && !contextText.isEmpty
        retryButton.alpha = retryButton.isEnabled ? 1.0 : 0.4
    }

    @objc private func tapRefresh() {
        onRefreshContext?()
    }

    @objc private func tapCancel() {
        onCancel?()
        setLoading(false)
        statusLabel.text = "已取消本次 AI 请求。"
    }

    @objc private func tapReplace() {
        guard !generatedText.isEmpty else { return }
        onReplaceText?(contextText, generatedText)
    }

    @objc private func tapAppend() {
        guard !generatedText.isEmpty else { return }
        onAppendText?(generatedText)
    }

    @objc private func tapRetry() {
        guard let preset = selectedPreset else { return }
        onSelectPrompt?(preset, contextText)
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
