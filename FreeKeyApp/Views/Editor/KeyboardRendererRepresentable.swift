import InputEngine
import KeyboardCore
import KeyboardRenderer
import SwiftUI
import UIKit

/// Hosts the shared UIKit `FreeCanvasKeyboardView` in either `.editorPreview` or `.interactive` mode.
struct KeyboardRendererRepresentable: UIViewRepresentable {
    let preset: KeyboardPreset
    let activeLayer: LayerId
    let isDarkAppearance: Bool
    let renderMode: FreeCanvasKeyboardView.RenderMode
    var isShifted: Bool = false
    var isCapsLocked: Bool = false
    var preedit: String = ""
    var candidates: [CandidateItem] = []
    var hasMoreCandidates: Bool = false
    var isChineseActive: Bool = true
    var isTraditionalChinese: Bool = false
    var unicodeFontStyle: UnicodeFontStyle = .normal
    var assetResolver: (String) -> URL? = { _ in nil }
    var onKeyAction: ((KeyAction) -> Void)?
    var onSelectCandidate: ((Int) -> Void)?
    var onSelectCandidateCharacter: ((Int, Bool) -> Void)?
    var onDeleteCandidate: ((Int) -> Void)?
    var onRequestMoreCandidates: (() -> Void)?
    var onCursorMove: ((Int) -> Void)?
    var onMoveCursorVertical: ((Int) -> Void)?
    var onTouchSample: ((UUID, Double, Double) -> Void)?

    final class Coordinator {
        var assetResolver: (String) -> URL? = { _ in nil }
        var onKeyAction: ((KeyAction) -> Void)?
        var onSelectCandidate: ((Int) -> Void)?
        var onSelectCandidateCharacter: ((Int, Bool) -> Void)?
        var onDeleteCandidate: ((Int) -> Void)?
        var onRequestMoreCandidates: (() -> Void)?
        var onCursorMove: ((Int) -> Void)?
        var onMoveCursorVertical: ((Int) -> Void)?
        var onTouchSample: ((UUID, Double, Double) -> Void)?
        var lastPreedit: String = ""
        var lastCandidates: [CandidateItem] = []
        var lastHasMoreCandidates: Bool = false
        var lastIsChineseActive: Bool = true
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> FreeCanvasKeyboardView {
        let coordinator = context.coordinator
        coordinator.assetResolver = assetResolver
        coordinator.onKeyAction = onKeyAction
        coordinator.onSelectCandidate = onSelectCandidate
        coordinator.onSelectCandidateCharacter = onSelectCandidateCharacter
        coordinator.onDeleteCandidate = onDeleteCandidate
        coordinator.onRequestMoreCandidates = onRequestMoreCandidates
        coordinator.onCursorMove = onCursorMove
        coordinator.onMoveCursorVertical = onMoveCursorVertical
        coordinator.onTouchSample = onTouchSample
        coordinator.lastPreedit = preedit
        coordinator.lastCandidates = candidates
        coordinator.lastHasMoreCandidates = hasMoreCandidates
        coordinator.lastIsChineseActive = isChineseActive

        let view = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: activeLayer,
            isDarkAppearance: isDarkAppearance,
            needsInputModeSwitchKey: false,
            renderMode: renderMode,
            assetResolver: { [weak coordinator] name in
                coordinator?.assetResolver(name)
            },
            onKeyAction: { [weak coordinator] action in
                coordinator?.onKeyAction?(action)
            },
            onSelectCandidate: { [weak coordinator] index in
                coordinator?.onSelectCandidate?(index)
            },
            onRequestMoreCandidates: { [weak coordinator] in
                coordinator?.onRequestMoreCandidates?()
            },
            onCursorMove: { [weak coordinator] delta in
                coordinator?.onCursorMove?(delta)
            }
        )
        view.onSelectCandidateCharacter = { [weak coordinator] index, pickFirst in
            coordinator?.onSelectCandidateCharacter?(index, pickFirst)
        }
        view.onDeleteCandidate = { [weak coordinator] index in
            coordinator?.onDeleteCandidate?(index)
        }
        view.onMoveCursorVertical = { [weak coordinator] steps in
            coordinator?.onMoveCursorVertical?(steps)
        }
        view.onTouchSample = { [weak coordinator] keyID, dx, dy in
            coordinator?.onTouchSample?(keyID, dx, dy)
        }
        view.isShifted = isShifted
        view.isCapsLocked = isCapsLocked
        view.isTraditionalChinese = isTraditionalChinese
        view.unicodeFontStyle = unicodeFontStyle
        view.updateComposition(
            preedit: preedit,
            candidates: candidates,
            isChineseActive: isChineseActive,
            hasMoreCandidates: hasMoreCandidates
        )
        return view
    }

    func updateUIView(_ uiView: FreeCanvasKeyboardView, context: Context) {
        let coordinator = context.coordinator
        coordinator.assetResolver = assetResolver
        coordinator.onKeyAction = onKeyAction
        coordinator.onSelectCandidate = onSelectCandidate
        coordinator.onSelectCandidateCharacter = onSelectCandidateCharacter
        coordinator.onDeleteCandidate = onDeleteCandidate
        coordinator.onRequestMoreCandidates = onRequestMoreCandidates
        coordinator.onCursorMove = onCursorMove
        coordinator.onMoveCursorVertical = onMoveCursorVertical
        coordinator.onTouchSample = onTouchSample

        if uiView.renderMode != renderMode {
            uiView.renderMode = renderMode
        }
        if uiView.preset != preset {
            uiView.preset = preset
        }
        if uiView.activeLayer != activeLayer {
            uiView.activeLayer = activeLayer
        }
        if uiView.isDarkAppearance != isDarkAppearance {
            uiView.isDarkAppearance = isDarkAppearance
        }
        if uiView.isShifted != isShifted {
            uiView.isShifted = isShifted
        }
        if uiView.isCapsLocked != isCapsLocked {
            uiView.isCapsLocked = isCapsLocked
        }
        if uiView.isTraditionalChinese != isTraditionalChinese {
            uiView.isTraditionalChinese = isTraditionalChinese
        }
        if uiView.unicodeFontStyle != unicodeFontStyle {
            uiView.unicodeFontStyle = unicodeFontStyle
        }
        if coordinator.lastPreedit != preedit
            || coordinator.lastCandidates != candidates
            || coordinator.lastHasMoreCandidates != hasMoreCandidates
            || coordinator.lastIsChineseActive != isChineseActive {
            coordinator.lastPreedit = preedit
            coordinator.lastCandidates = candidates
            coordinator.lastHasMoreCandidates = hasMoreCandidates
            coordinator.lastIsChineseActive = isChineseActive
            uiView.updateComposition(
                preedit: preedit,
                candidates: candidates,
                isChineseActive: isChineseActive,
                hasMoreCandidates: hasMoreCandidates
            )
        }
    }
}
