# FreeKey v1.3 Design Spec — 极致「千人千面」画布与高级皮肤

**Date:** 2026-12-19  
**Target Version:** FreeKey v1.3  
**Base Commit:** `main` (`d5aacf7`, FreeKey v1.2)  
**Platform Constraints:** iOS 26.0+, Swift 6.4.2, Xcode 27.2, zero GPL/LGPL, unsigned Release arm64 `.ipa` (no paid Apple Developer account), Keyboard Extension steady-state RAM ≤ 40 MB, `KeyboardPreset.schemaVersion == 1` backward-compatible.

---

## 1. Intent & Goals

FreeKey v1.0–v1.2 established the free-canvas editor, multi-schema Rime engine, and multimodal input efficiency. **v1.3** doubles down on FreeKey's core differentiator — **“千人千面”** — across gesture richness, visual craft, ergonomic editing, and tactile navigation:

1. **4-Way Swipe Keys & Long-Press Multi-Candidate Popup**: Every key supports up/down/left/right swipe actions with 4-corner sub-labels, plus an optional long-press candidate bubble (`longPressCandidates`) with slide-to-select.
2. **Irregular Key Shapes, SF Symbol Icon Keys & Status-Aware Accents**: Support `.roundedRect`, `.capsule`, and `.circle` keycap geometries; SF Symbol vector icons on any key; subtle visual accents reflecting active CN/EN mode and active canvas layer (`.main` / `.symbols` / `.numbers`).
3. **Advanced Skin Engine**: Frosted / Liquid Glass keycap materials & optional single-layer backdrop glass blur, 4 native system font families (System / Rounded / Serif / Monospaced — 0 bytes binary overhead), global & per-key keycap image textures (≤ 256 px, 2 MB bounded cache), and configurable key press animations (`.none` / `.scaleBounce` / `.glowPulse`).
4. **Full-Canvas Cursor Trackpad Mode**: Dedicated trackpad overlay (`KeyAction.toggleTrackpad`, toolbar item `.trackpad`) with exact horizontal character stepping and smart newline/line-width-aware vertical cursor jumps.
5. **Canvas Batch Align & Distribute**: Multi-select mode in `FreeCanvasEditorView` with 1-tap alignment (6 edges/centers), even distribution (horizontal/vertical), and size matching (equal width/height) backed by single-step Undo.
6. **Local Opt-In Touch-Offset Heatmap & One-Tap Ergonomic Micro-Adjustment**: Strictly privacy-preserving aggregate touch-offset stats (no text, no timestamps, no network, opt-in default OFF), visualized in the editor with collision-safe one-tap ergonomic key shifting.

### Non-Goals / Anti-Goals
- No third-party font file bundling (avoids license ambiguity and `.ipa` bloat).
- No per-key `UIVisualEffectView` (40+ blur views would exceed Extension RAM/GPU budgets).
- No keystroke text logging, timing sequences, or telemetry networking in the heatmap.
- No breaking change to `KeyboardPreset.schemaVersion` (stays `1`).

---

## 2. Approaches Considered

| Decision Area | Chosen Approach | Rejected Alternatives & Why |
| :--- | :--- | :--- |
| **Frosted / Liquid Glass Keycaps** | Single optional `UIVisualEffectView` backdrop behind `canvasContainerView` + lightweight `CALayer` specular rim/gradient sheen on each `KeyCapLayerNode`. | Spawning a `UIVisualEffectView` per keycap (30–40 blur passes) blows Extension GPU/RAM budgets and causes frame drops during rapid roll-over typing. |
| **Vertical Trackpad Movement** | Pure-Swift `TrackpadLineNavigator` inspecting `documentContextBeforeInput` / `documentContextAfterInput` for real `\n` column alignment, falling back to CJK/Latin width-weighted line length estimation (~24 CJK / ~36 Latin chars) on wrapped lines. | Fixed `±25` offset breaks on short newline-delimited paragraphs; private UIKit SPIs violate App Store / sandbox boundaries. |
| **Heatmap Cross-Process Sync** | Opt-in `TouchHeatmapStore` writing debounced, quantized aggregate stats (`keyId`, `layerId`, `meanDx`, `meanDy`, `sampleCount`) atomically to an isolated `heatmap/<presetId>.json` inside the App Group (when Full Access allows), plus recording inside Main App's `LiveTestSession`. | Storing only in Extension private sandbox makes the Main App editor unable to read real typing data; storing inside `preset.json` would violate Extension read-only separation from user presets. |
| **Keycap Image Textures** | Downsample on import in `EditorViewModel` to ≤ 256 px and ≤ 256 KB; store alongside preset `assets/` so `.kbpack` and `PresetLibraryStore` work uniformly; decode via bounded 2 MB `NSCache` clipped to an inner `textureLayer`. | Full-resolution textures per key would trigger iOS Jetsam kills in the Keyboard Extension. |

---

## 3. Detailed Architecture & Data Model

All new fields MUST decode via `decodeIfPresent` with defaults preserving v1.2 behavior.

### 3.1 `KeyboardCore` Models & Pure Engines

1. **`CanvasKeySpec.swift`**:
   - Add `KeyAction.toggleTrackpad`.
   - Add `KeyShape: String, Codable, Hashable, Sendable, CaseIterable` (`roundedRect`, `capsule`, `circle`).
   - Extend `KeyStyleOverride` (with explicit `init(from:)` using `decodeIfPresent`):
     - `keyShape: KeyShape?`
     - `textureAssetName: String?` (validated via `PresetPackageCodec.isSafeAssetName` in `sanitized()`)
   - Extend `CanvasKeySpec` (with explicit `init(from:)` using `decodeIfPresent`):
     - `swipeLeftLabel: String?`, `swipeLeftAction: KeyAction?`
     - `swipeRightLabel: String?`, `swipeRightAction: KeyAction?`
     - `longPressCandidates: [String]?` (sanitized: trimmed non-empty, capped at 10 entries; empty normalized to `nil`)
     - `symbolName: String?` (sanitized: trimmed, max 64 chars; empty normalized to `nil`)

2. **`SkinSpec.swift`**:
   - Add `KeySurfaceMaterial: String, Codable, Hashable, Sendable, CaseIterable` (`.solid`, `.frostedGlass`, `.liquidGlass`).
   - Add `KeyFontFamily: String, Codable, Hashable, Sendable, CaseIterable` (`.system`, `.rounded`, `.serif`, `.monospaced`).
   - Add `KeyPressAnimation: String, Codable, Hashable, Sendable, CaseIterable` (`.none`, `.scaleBounce`, `.glowPulse`).
   - Extend `KeyStyle` (explicit `init(from:)` with `decodeIfPresent`):
     - `keyShape: KeyShape = .roundedRect`
     - `textureAssetName: String? = nil`
   - Extend `ThemePalette` (explicit `init(from:)` with `decodeIfPresent`):
     - `keySurfaceMaterial: KeySurfaceMaterial = .solid`
     - `backdropGlassEnabled: Bool = false`
     - `fontFamily: KeyFontFamily = .system`
     - `pressAnimation: KeyPressAnimation = .none`
     - `englishAccentColor: HexColor? = nil`
     - `layerAccentColors: [LayerId: HexColor]? = nil`

3. **`KeyboardPreset.swift`**:
   - Add `ToolbarItemKind.trackpad` (appended to `ToolbarItemSpec.defaultItems` with `title: "触控板"`, `systemImage: "hand.draw"`, `isEnabled: false`, `action: .toggleTrackpad`).
   - Add `CanvasConfig.touchHeatmapEnabled: Bool = false` (`decodeIfPresent ?? false`).

4. **`CanvasBatchLayoutEngine.swift`** (new in `KeyboardCore/Geometry/`):
   - `BatchAlignment`: `.left`, `.centerX`, `.right`, `.top`, `.centerY`, `.bottom`.
   - `BatchDistribution`: `.horizontal`, `.vertical`, `.equalWidth`, `.equalHeight`.
   - Pure functions taking `(keys: [CanvasKeySpec], selectedIDs: Set<UUID>) -> [CanvasKeySpec]` clamping all output rects into `[0, 1]`.

5. **`TouchHeatmapStore.swift` & `ErgonomicLayoutOptimizer.swift`** (new in `KeyboardCore/Storage/` and `KeyboardCore/Geometry/`):
   - `KeyTouchOffsetStat`: `keyId: UUID`, `layerId: LayerId`, `sampleCount: Int`, `meanDxNormalized: Double`, `meanDyNormalized: Double`.
   - `PresetTouchHeatmap`: `presetId: UUID`, `updatedAt: Date`, `stats: [KeyTouchOffsetStat]` (capped at 200 entries).
   - `TouchHeatmapStore`: atomic read/merge-save/reset at `<root>/heatmap/<presetId>.json`. Running mean update clamps single-sample offsets to `[-0.75, 0.75]` and rejects NaN/Inf.
   - `ErgonomicLayoutOptimizer`: filters stats with `sampleCount >= 5` and `hypot(meanDx, meanDy) >= 0.08`; shifts each key by `damping = 0.5` capped at `±0.025` normalized canvas distance; verifies against `CanvasAlignmentEngine` so shifts never introduce new overlaps with neighbor keys (binary-halves shift up to 3 times or skips if still overlapping).

6. **`TrackpadLineNavigator.swift`** (new in `KeyboardCore/InputUtilities/`):
   - Computes character offset delta for `moveUp` / `moveDown` given `(beforeCursor: String, afterCursor: String)`:
     - Uses real `\n` line boundaries when available to preserve visual column offset;
     - Otherwise estimates wrapped visual line width using weighted character units (`CJK/fullwidth = 2.0`, `ASCII = 1.0`, target visual width `48.0` units ≈ 24 CJK or 48 narrow chars, clamped to `[12, 48]` characters).

### 3.2 `KeyboardRendererCore` & `KeyboardRenderer`

1. **`MultiTouchKeyTracker.swift`**:
   - Add `TouchKeyEvent.longPressCandidatesChanged(keyID: UUID?, candidates: [String], selectedIndex: Int?)`.
   - Extend `resolve(key:start:end:)` to support 4-way swipes:
     - Vertical dominant (`abs(dy) >= abs(dx)`): `dy <= -swipeThresholdPt` -> `swipeUpAction`, `dy >= swipeThresholdPt` -> `swipeDownAction`.
     - Horizontal dominant (`abs(dx) > abs(dy)`): `dx <= -swipeThresholdPt` -> `swipeLeftAction`, `dx >= swipeThresholdPt` -> `swipeRightAction`.
     - Backspace keeps its dedicated word-delete / undo horizontal swipe behavior.
   - Long-press precedence:
     - `.backspace` -> repeat delete;
     - `.space` -> cursor drag mode;
     - non-empty `key.longPressCandidates` -> enters candidate-popup drag mode (tracks horizontal finger movement across candidate cells `cellWidthPt = 38`, emits `.longPressCandidatesChanged`, commits `.insertText(candidates[idx])` on lift);
     - `key.longPressAction` -> fires single action once.
   - Emit touch-offset sample callback (`onTouchSample: ((UUID, Double, Double) -> Void)?`) from `FreeCanvasKeyboardView` on clean primary tap release (non-swipe, non-cursor, non-longpress) when `preset.canvas.touchHeatmapEnabled == true`, passing `(key.id, normalizedDx, normalizedDy)` relative to the hit key's rect.

2. **`TrackpadGestureCalculator.swift`** (new in `KeyboardRendererCore`):
   - Pure accumulator converting `(dx, dy)` drags into discrete `horizontalSteps: Int` (`9 pt/char`) and `verticalSteps: Int` (`22 pt/line`), with dominant-axis damping so horizontal drags don't accidentally jump lines.

3. **`FreeCanvasKeyboardView.swift`**:
   - **4-Corner Sub-Labels**: `swipeUpLabel` (top-right), `swipeDownLabel` (bottom-right), `swipeLeftLabel` (top-left), `swipeRightLabel` (bottom-left).
   - **Key Shapes & Clipping**: `KeyCapLayerNode` separates outer `container` (shadow) and clipped `surfaceLayer` (`masksToBounds = true`, fill/texture/glass sheen), applying `.roundedRect` / `.capsule` / `.circle` geometry (for `.circle`, centers an inscribed square `side = min(w, h)` inside `key.frame` while keeping `key.frame` for hit-testing).
   - **SF Symbol Icon Layer**: `symbolLayer: CALayer` renders cached tinted `UIImage(systemName:)` when `key.symbolName` resolves; hides `mainLabel` when symbol renders, falls back to `mainLabel` if symbol invalid.
   - **Skin Engine**:
     - Single `backdropBlurView: UIVisualEffectView` (`systemThinMaterialLight` / `systemThinMaterialDark`) toggled by `palette.backdropGlassEnabled`.
     - `KeySurfaceMaterial.frostedGlass` / `.liquidGlass`: adds translucent glass top-highlight `CAGradientLayer` (`sheenLayer`) + crisp luminous rim border on `surfaceLayer`.
     - `KeyFontFamily`: helper `UIFont.freeKeyFont(family:size:weight:)` using `UIFontDescriptor.withDesign(...)`.
     - Keycap textures: `BackgroundImageCache.shared.loadKeycapTexture(assetURL:maxPixelSize:scale:)` (2 MB / 16-entry cache, purged on memory warning).
     - Status accents: applies `palette.englishAccentColor` (when `!isChineseMode`) to `.toggleLanguage` / spacebar border accent, and `palette.layerAccentColors?[activeLayer]` to active layer switch key / top-bar accent indicator.
     - Press animations: `.scaleBounce` animates `container.transform` (`0.93` on press -> identity on release); `.glowPulse` briefly animates `surfaceLayer.borderWidth`/`borderColor` highlight.
   - **Overlays**:
     - `LongPressCandidatePopupView`: horizontal pill strip positioned above the active key, clamped to `bounds`.
     - `TrackpadOverlayView`: full-canvas overlay below `topBarView` (mutually exclusive with snippet/clipboard/emoji/preset overlays), wired to `onMoveCursor: ((Int) -> Void)?` and `onMoveCursorVertical: ((Int) -> Void)?` + 4 nudge buttons + "完成" button.

### 3.3 `FreeKeyExtension`

- Wire `KeyAction.toggleTrackpad` -> `keyboardView.presentTrackpadOverlay()`.
- Wire `keyboardView.onMoveCursorVertical` -> calls `TrackpadLineNavigator.characterOffset(direction:beforeCursor:afterCursor:)` using `textDocumentProxy.documentContextBeforeInput ?? ""` and `documentContextAfterInput ?? ""`, then invokes `textDocumentProxy.adjustTextPosition(byCharacterOffset:)`.
- Wire `keyboardView.onTouchSample`: when `currentPreset.canvas.touchHeatmapEnabled` is true, buffer samples in memory (`TouchHeatmapRecorder`) and flush atomically to `AppGroup/heatmap/<presetId>.json` every 20 taps and in `viewWillDisappear` (silently skipping if App Group unavailable).

### 3.4 `FreeKeyApp` (Main App Editor)

1. **`EditorViewModel.swift`**:
   - Multi-select state: `isMultiSelectMode: Bool`, `selectedKeyIDs: Set<UUID>` (kept synchronized with `selectedKeyID` when single-selecting).
   - Batch actions: `alignSelectedKeys(_:)`, `distributeSelectedKeys(_:)`, `selectAllKeysInActiveLayer()`, `clearMultiSelection()`.
   - Keycap texture import: `setKeycapTexture(_:target:)` (global normal / global special / selected key), downsampling to ≤ 256 px and ≤ 256 KB; extend `assetsToPersist()` to retain all referenced background + keycap texture assets.
   - Heatmap integration: `touchHeatmap: PresetTouchHeatmap?`, `showHeatmapOverlay: Bool`, `reloadHeatmap()`, `recordLiveTestTouchSample(keyId:dx:dy:)`, `applyErgonomicAdjustment() -> Int` (returns count of adjusted keys, pushes 1 undo snapshot), `resetHeatmap()`.
2. **`FreeCanvasEditorView.swift`**:
   - Multi-select toggle button + batch align/distribute toolbar strip when `selectedKeyIDs.count >= 2`.
   - Heatmap overlay toggle visualizing per-key average landing-offset dot + vector arrow on `CanvasEditOverlay`.
   - Wire `LiveTestSession` to support `toggleTrackpad`, vertical cursor stepping on `testText`, and live heatmap sampling when `touchHeatmapEnabled` is on.
3. **`KeyInspectorPanel.swift`**:
   - Add SF Symbol picker/input (`symbolName`, with quick common icon chips), left/right swipe editors (`swipeLeft*`, `swipeRight*`), long-press multi-candidate editor (comma/space separated list + quick preset chips like `标点变体`/`声调`), per-key `KeyShape` picker, and per-key keycap texture photo picker/clear button.
4. **`SkinInspectorPanel.swift`**:
   - Add Backdrop Glass toggle (`backdropGlassEnabled`), Key Surface Material picker (`.solid` / `.frostedGlass` / `.liquidGlass`), Font Family picker (`.system` / `.rounded` / `.serif` / `.monospaced`), Press Animation picker (`.none` / `.scaleBounce` / `.glowPulse`), Global Key Shape picker, Global Keycap Texture photo picker/clear, and Status Colors section (English accent color + per-layer accent colors).
5. **`CanvasInspectorPanel.swift`**:
   - Add `.trackpad` in toolbar customization list (automatic via `ToolbarItemSpec.defaultItems`).
   - Add "人体工学热力图（纯本地）" section: opt-in toggle (`touchHeatmapEnabled`), sample count display, show/hide overlay toggle, "一键人体工学微调" button, and "清空热力图数据" button.

---

## 4. Verification Plan

- **Unit Tests**:
  - `KeyboardCoreTests` (`V13CoreModelsAndEnginesTests`): v1.2 JSON backward-compat decoding, 4-way swipe + `longPressCandidates` + `KeyShape` + `SkinSpec` sanitization & round-trip, `CanvasBatchLayoutEngine` (all 6 alignments, H/V distribute, equal W/H, clamping), `TrackpadLineNavigator` (newline column preservation + CJK/Latin wrapped line estimation), `TouchHeatmapStore` (atomic merge/reset, NaN/Inf clamping), `ErgonomicLayoutOptimizer` (threshold filtering, max shift cap, overlap prevention).
  - `KeyboardRendererCoreTests` (`V13RendererTouchAndTrackpadTests`): 4-way swipe disambiguation, backspace swipe priority, long-press candidate drag selection & commit, `TrackpadGestureCalculator` horizontal/vertical accumulation.
  - `FreeKeyTests` (`V13EditorAndExtensionTests`): `EditorViewModel` multi-select align/distribute + Undo, texture asset persistence collection, ergonomic adjustment + Undo, `FreeCanvasKeyboardView` Trackpad overlay & `LongPressCandidatePopupView` & heatmap sample emission.
- **Build & Artifact Verification**:
  - All 4 test suites passing (`KeyboardCore`, `InputEngine`, `KeyboardRendererCore`, `FreeKeyTests`).
  - Unsigned Release arm64 build + `.ipa` packaging + bundle verification (privacy manifests, single `RimeDynamic.framework`, `RimeData` ≤ 8 MB, no temp bloat).
