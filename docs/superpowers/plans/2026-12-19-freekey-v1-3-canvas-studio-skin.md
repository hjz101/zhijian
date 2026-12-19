# FreeKey v1.3 — Canvas Studio & Pro Skin Engine Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task in an isolated worktree (`.worktrees/freekey-v1-3`, branch `feat/freekey-v1-3`). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver FreeKey v1.3 ("极致千人千面画布与高级皮肤"): 4-way swipe keys + long-press multi-candidate bubble, irregular key shapes + SF Symbol icons + CN/EN & per-layer status colors, advanced skin engine (glass materials, 4 system font families, keycap image textures, press animations), full-canvas cursor trackpad mode, canvas multi-select batch align/distribute, and strictly local opt-in touch-offset heatmap with one-tap ergonomic micro-adjustment.

**Architecture:** Extend `KeyboardCore` models strictly backward-compatibly (`schemaVersion == 1`, all new fields via `decodeIfPresent`), keep all layout/navigation/ergonomic math in pure Swift (`CanvasBatchLayoutEngine`, `TrackpadLineNavigator`, `TouchHeatmapStore`, `ErgonomicLayoutOptimizer`, `TrackpadGestureCalculator`), render shapes/textures/glass/animations using lightweight `CALayer` sublayers (single shared backdrop blur view — zero per-key `UIVisualEffectView`), and wire both `FreeKeyExtension` and `FreeKeyApp`'s WYSIWYG editor to the shared renderer.

**Tech Stack:** Swift 6.4.2, UIKit (`CALayer`, `UIVisualEffectView`, `ImageIO`), SwiftUI, Xcode 27.2, iOS 26.0+, XCTest (`KeyboardCoreTests`, `InputEngineTests`, `KeyboardRendererCoreTests`, `FreeKeyTests`).

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-3-canvas-studio-skin-design.md`

---

## Global Constraints

- **Deployment Floor:** iOS 26.0+, Swift 6.4.2, Apple Silicon macOS, Xcode 27.2.
- **Offline Build Flags (Mandatory):** Always pass `--disable-automatic-resolution` to `swift test` and `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` to `xcodebuild`.
- **No Paid Apple Developer Account:** Unsigned Release arm64 build (`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`) packaged as `DerivedData/FreeKey-unsigned.ipa`.
- **Zero GPL/LGPL:** No new external dependencies; fonts use native `UIFontDescriptor.SystemDesign`.
- **Backward Compatibility:** `KeyboardPreset.schemaVersion` MUST stay `1`. Every new field MUST use `decodeIfPresent` with a default matching v1.2 behavior.
- **Extension RAM ≤ 40 MB:** Never create per-key `UIVisualEffectView`s. Keycap textures downsampled to ≤ 256 px and ≤ 256 KB, cached in a 2 MB / 16-entry `NSCache` purged on `handleMemoryWarning()`.
- **Privacy & Sandbox:** `CanvasConfig.touchHeatmapEnabled` defaults to `false`. `TouchHeatmapStore` NEVER stores typed characters, word sequences, or timestamps; writes atomically only to isolated `AppGroup/heatmap/<presetId>.json`. Never silently read `UIPasteboard.general`.
- **iOS 26 Visual Rule:** Every `UIScrollView` in `FreeKeyExtension` / `KeyboardRenderer` MUST call `disableScrollEdgeEffects(on:)`.
- **Xcode File Discovery:** `FreeKey.xcodeproj` uses `PBXFileSystemSynchronizedRootGroup`; new `.swift` files under `FreeKeyApp/`, `FreeKeyExtension/`, and `FreeKeyTests/` are auto-discovered without editing `.pbxproj`.

## Review Focus

1. **v1.2 Preset Backward Compatibility & Asset Path Safety:** Decoding a v1.2 `preset.json` lacking all v1.3 fields MUST succeed with exact v1.2 defaults (`keyShape == .roundedRect`, `keySurfaceMaterial == .solid`, `fontFamily == .system`, `pressAnimation == .none`, `touchHeatmapEnabled == false`); malicious `textureAssetName` values like `"../secret.png"` MUST be stripped to `nil` by `sanitized()` (pinned in Task 1).
2. **Backspace Swipe vs. 4-Way Swipe & Long-Press Candidate Precedence:** A backspace key with `swipeLeftAction` MUST still prioritize its dedicated word-delete/undo swipe; a key with both `longPressCandidates` and `longPressAction` MUST open the candidate bubble and commit the selected item on finger lift without double-firing `primaryAction` or `longPressAction` (pinned in Task 2).
3. **Trackpad Vertical Jump on Mixed Newlines & Wrapped CJK/Latin:** `TrackpadLineNavigator` MUST align to the same column on `\n`-delimited lines, clamp cleanly when the target line is shorter or at document boundaries (returning `0`), and never crash on multi-scalar Emoji/CJK grapheme clusters (pinned in Task 1).
4. **Ergonomic Micro-Adjustment Overlap & NaN/Inf Safety:** `TouchHeatmapStore` MUST reject NaN/Inf offsets and clamp samples to `[-0.75, 0.75]`; `ErgonomicLayoutOptimizer` MUST ignore keys with `< 5` samples or `< 0.08` bias, cap per-click movement to `±0.025`, and never introduce new overlaps with neighbor keys (pinned in Task 1).
5. **Keycap Texture Persistence & Multi-Select Single-Step Undo:** `EditorViewModel.assetsToPersist()` and `PresetGalleryStore.collectReferencedAssets(for:)` MUST collect global + per-key `textureAssetName` alongside background images so `.kbpack` export/import never drops textures; batch align/distribute and ergonomic adjustment MUST each push exactly one Undo snapshot (pinned in Task 4).

---

## File Map

| Layer | Action | Path | Responsibility |
| :--- | :--- | :--- | :--- |
| `KeyboardCore` | Modify | `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift` | Add `.toggleTrackpad`, `KeyShape`, 4-way swipe fields, `longPressCandidates`, `symbolName`, `KeyStyleOverride.keyShape`/`.textureAssetName` |
| `KeyboardCore` | Modify | `Packages/KeyboardCore/Sources/KeyboardCore/Models/SkinSpec.swift` | Add `KeySurfaceMaterial`, `KeyFontFamily`, `KeyPressAnimation`, `KeyStyle.keyShape`/`.textureAssetName`, `ThemePalette` glass/font/animation/status colors |
| `KeyboardCore` | Modify | `Packages/KeyboardCore/Sources/KeyboardCore/Models/KeyboardPreset.swift` | Add `ToolbarItemKind.trackpad`, `CanvasConfig.touchHeatmapEnabled` |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/CanvasBatchLayoutEngine.swift` | Pure multi-select align (6 modes) & distribute/match-size (4 modes) |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/Storage/TouchHeatmapStore.swift` | Opt-in privacy-preserving per-key offset statistics store (`heatmap/<uuid>.json`) |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/ErgonomicLayoutOptimizer.swift` | Collision-safe damped key micro-shift optimizer from heatmap stats |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/TrackpadLineNavigator.swift` | Newline-aware + CJK/Latin width-estimated vertical cursor offset calculator |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Tests/KeyboardCoreTests/V13CoreModelsAndEnginesTests.swift` | Full unit suite for all v1.3 core models & pure engines |
| `KeyboardRendererCore` | Modify | `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/MultiTouchKeyTracker.swift` | 4-way swipe resolution + long-press candidate drag selection state |
| `KeyboardRendererCore` | Create | `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/TrackpadGestureCalculator.swift` | Horizontal/vertical trackpad drag accumulator with axis damping |
| `KeyboardRendererCore` | Create | `Packages/KeyboardRenderer/Tests/KeyboardRendererCoreTests/V13RendererTouchAndTrackpadTests.swift` | Unit tests for 4-way swipe, long-press candidates, and trackpad math |
| `KeyboardRenderer` | Modify | `Packages/KeyboardRenderer/Sources/KeyboardRenderer/BackgroundImageCache.swift` | Add bounded 2 MB / 16-entry `loadKeycapTexture(assetURL:maxPixelSize:scale:)` + purge |
| `KeyboardRenderer` | Create | `Packages/KeyboardRenderer/Sources/KeyboardRenderer/LongPressCandidatePopupView.swift` | Reusable horizontal multi-candidate bubble popup clamped to keyboard bounds |
| `KeyboardRenderer` | Create | `Packages/KeyboardRenderer/Sources/KeyboardRenderer/TrackpadOverlayView.swift` | Full-canvas trackpad overlay with drag surface, nudge buttons, and exit button |
| `KeyboardRenderer` | Modify | `Packages/KeyboardRenderer/Sources/KeyboardRenderer/FreeCanvasKeyboardView.swift` | Render 4-corner labels, shapes, SF Symbols, glass sheen/backdrop, fonts, textures, status accents, press animations, overlays, and touch-offset callback |
| `FreeKeyExtension` | Modify | `FreeKeyExtension/KeyboardViewController.swift` | Wire `.toggleTrackpad`, `onMoveCursorVertical`, debounced opt-in `TouchHeatmapStore` flush |
| `FreeKeyApp` | Modify | `FreeKeyApp/AppState/PresetGalleryStore.swift` | Collect keycap texture assets in `collectReferencedAssets(for:)` |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/EditorViewModel.swift` | Multi-select state & batch ops, keycap texture import/persistence, heatmap load/sample/optimize/reset |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift` | Multi-select toggle + align/distribute bar, heatmap overlay visualization, `LiveTestSession` trackpad/vertical/heatmap wiring |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift` | SF Symbol, left/right swipe, long-press candidates, per-key shape & texture controls |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/SkinInspectorPanel.swift` | Backdrop glass, surface material, font family, press animation, global shape/texture, CN/EN & layer accent colors |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/CanvasInspectorPanel.swift` | Local heatmap toggle, sample counter, overlay toggle, ergonomic adjust & reset buttons |
| `FreeKeyTests` | Create | `FreeKeyTests/V13EditorAndExtensionTests.swift` | Integration tests for EditorViewModel v1.3 ops and FreeCanvasKeyboardView v1.3 overlays/callbacks |

---

### Task 1: `KeyboardCore` v1.3 Models & Pure Engines

**Files:**
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/SkinSpec.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/KeyboardPreset.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/CanvasBatchLayoutEngine.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/TouchHeatmapStore.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/ErgonomicLayoutOptimizer.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/TrackpadLineNavigator.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/V13CoreModelsAndEnginesTests.swift`

**Interfaces:**
- Produces:
  - `KeyAction.toggleTrackpad`
  - `KeyShape` (`roundedRect`, `capsule`, `circle`), `KeySurfaceMaterial` (`solid`, `frostedGlass`, `liquidGlass`), `KeyFontFamily` (`system`, `rounded`, `serif`, `monospaced`), `KeyPressAnimation` (`none`, `scaleBounce`, `glowPulse`)
  - `CanvasKeySpec`: `swipeLeftLabel`, `swipeLeftAction`, `swipeRightLabel`, `swipeRightAction`, `longPressCandidates`, `symbolName`
  - `KeyStyleOverride`: `keyShape`, `textureAssetName`
  - `KeyStyle`: `keyShape`, `textureAssetName`
  - `ThemePalette`: `keySurfaceMaterial`, `backdropGlassEnabled`, `fontFamily`, `pressAnimation`, `englishAccentColor`, `layerAccentColors`
  - `ToolbarItemKind.trackpad`, `CanvasConfig.touchHeatmapEnabled`
  - `CanvasBatchLayoutEngine.align(_:selectedIDs:alignment:) -> [CanvasKeySpec]` and `.distribute(_:selectedIDs:mode:) -> [CanvasKeySpec]`
  - `TouchHeatmapStore`: `load(presetId:) -> PresetTouchHeatmap`, `recordBatch(presetId:samples:)` where sample is `(keyId: UUID, layerId: LayerId, dx: Double, dy: Double)`, `reset(presetId:)`
  - `ErgonomicLayoutOptimizer.optimize(keys:layerId:heatmap:) -> (keys: [CanvasKeySpec], adjustedCount: Int)`
  - `TrackpadLineNavigator.characterOffset(direction: .up | .down, beforeCursor: String, afterCursor: String) -> Int`

- [ ] **Step 1: Write failing tests in `V13CoreModelsAndEnginesTests.swift`**
  Cover:
  - `testLegacyV12JSONDecodesWithV13Defaults`: decode a raw v1.2 preset JSON string missing all v1.3 keys; assert `keyShape == .roundedRect`, `keySurfaceMaterial == .solid`, `backdropGlassEnabled == false`, `fontFamily == .system`, `pressAnimation == .none`, `touchHeatmapEnabled == false`, `swipeLeftAction == nil`, `longPressCandidates == nil`.
  - `testSanitizeStripsUnsafeTexturePathAndClampsCandidates`: assert `textureAssetName: "../evil.png"` becomes `nil`, `longPressCandidates` of 15 items trims empties and caps at 10, `symbolName` trims whitespace and caps at 64 chars.
  - `testBatchAlignmentAllSixModesAndDistribution`: verify `.left`/`.centerX`/`.right`/`.top`/`.centerY`/`.bottom` on 3 keys, `.horizontal`/`.vertical` even spacing preserving outer anchors, `.equalWidth`/`.equalHeight` averaging and clamping to `[0, 1]`.
  - `testTrackpadLineNavigatorNewlineColumnAndWrappedFallback`:
    - `beforeCursor: "hello\nwor"`, `afterCursor: "ld\n12345"` -> `.up` returns `-6` (column 3 on `"hello"`), `.down` returns `+6` (column 3 on `"12345"`).
    - Short target line `"ab\n12345"` with cursor at end -> `.up` clamps to end of `"ab"`.
    - Single long CJK line (60 Chinese chars, no `\n`) -> `.up` returns `-24`; 60 ASCII chars -> `.up` returns `-48` (clamped `[12, 48]`).
    - Empty `beforeCursor` on `.up` / empty `afterCursor` on `.down` returns `0`.
  - `testTouchHeatmapStoreAtomicMergeClampingAndReset`: record valid samples + NaN/Inf/out-of-range (`2.0`) samples; assert NaN/Inf ignored, `2.0` clamped to `0.75`, running mean accurate across two batches, `reset(presetId:)` removes file.
  - `testErgonomicOptimizerThresholdsCapAndOverlapGuard`: key with 4 samples skipped; key with 10 samples and `meanDx = +0.5` shifts right by `<= 0.025`; key whose shift would overlap an adjacent key scales down or skips so zero new overlaps occur.

- [ ] **Step 2: Run tests to verify RED**
  Run: `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution --filter V13CoreModelsAndEnginesTests`
  Expected: FAIL (missing symbols/types).

- [ ] **Step 3: Implement model extensions in `CanvasKeySpec.swift`, `SkinSpec.swift`, and `KeyboardPreset.swift`**
  - Add explicit `init(from decoder:)` using `decodeIfPresent` on `KeyStyleOverride`, `CanvasKeySpec`, `KeyStyle`, `ThemePalette`, and `CanvasConfig`.
  - Validate `textureAssetName` with `PresetPackageCodec.isSafeAssetName(_:)` inside `sanitized()`.
  - Add `ToolbarItemKind.trackpad` to `ToolbarItemSpec.defaultItems` (`isEnabled: false`, `title: "触控板"`, `systemImage: "hand.draw"`, `action: .toggleTrackpad`).
  - Update any existing exhaustive switches in `KeyboardCore` (none) or `InputEngine` (`InputCoordinator.swift` — add `case .toggleTrackpad: return stateOutput()`) so all packages compile cleanly.

- [ ] **Step 4: Implement `CanvasBatchLayoutEngine.swift`, `TouchHeatmapStore.swift`, `ErgonomicLayoutOptimizer.swift`, and `TrackpadLineNavigator.swift`**
  - Keep `ErgonomicLayoutOptimizer` deterministic: `minSamples = 5`, `minBiasMagnitude = 0.08`, `damping = 0.5`, `maxNormalizedShift = 0.025`; check overlap via `CanvasAlignmentEngine.evaluate(..., magneticSnapEnabled: false)` and halve shift up to 3 times if overlap count increases.
  - Keep `TouchHeatmapStore` capped at 200 entries per preset (evicting smallest `sampleCount` if exceeded) and writing `.atomic` JSON under `rootDirectory.appendingPathComponent("heatmap/\(presetId.uuidString).json")`.

- [ ] **Step 5: Run `KeyboardCore` and `InputEngine` tests to verify GREEN**
  Run:
  ```bash
  swift test --package-path Packages/KeyboardCore --disable-automatic-resolution
  swift test --package-path Packages/InputEngine --disable-automatic-resolution
  ```
  Expected: All existing + new tests PASS.

- [ ] **Step 6: Commit**
  ```bash
  git add Packages/KeyboardCore Packages/InputEngine/Sources/InputEngine/InputCoordinator.swift
  git commit -m "feat(core): add v1.3 key shapes, 4-way swipes, skin engine models, batch layout, heatmap, and trackpad navigator"
  ```

---

### Task 2: `KeyboardRendererCore` & `KeyboardRenderer` (Gestures, Visuals, Overlays)

**Files:**
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/MultiTouchKeyTracker.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/TrackpadGestureCalculator.swift`
- Create: `Packages/KeyboardRenderer/Tests/KeyboardRendererCoreTests/V13RendererTouchAndTrackpadTests.swift`
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/BackgroundImageCache.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/LongPressCandidatePopupView.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/TrackpadOverlayView.swift`
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/FreeCanvasKeyboardView.swift`

**Interfaces:**
- Consumes: Task 1 types (`KeyShape`, `KeySurfaceMaterial`, `KeyFontFamily`, `KeyPressAnimation`, `CanvasKeySpec` v1.3 fields, `ThemePalette` v1.3 fields, `KeyAction.toggleTrackpad`).
- Produces:
  - `TouchKeyEvent.longPressCandidatesChanged(keyID: UUID?, candidates: [String], selectedIndex: Int?)`
  - `TrackpadGestureCalculator.update(deltaX: CGFloat, deltaY: CGFloat) -> (horizontalSteps: Int, verticalSteps: Int)` and `.reset()`
  - `BackgroundImageCache.loadKeycapTexture(assetURL: URL, maxPixelSize: Int = 256, scale: CGFloat) -> UIImage?`
  - `FreeCanvasKeyboardView.onMoveCursorVertical: ((Int) -> Void)?` (passes `-1` for up, `+1` for down per step)
  - `FreeCanvasKeyboardView.onTouchSample: ((UUID, Double, Double) -> Void)?` (keyID, normalizedDx, normalizedDy)
  - `FreeCanvasKeyboardView.presentTrackpadOverlay()` (mutually exclusive with snippet/clipboard/emoji/preset overlays; dismissed by `dismissAllOverlays()`)

- [ ] **Step 1: Write failing tests in `V13RendererTouchAndTrackpadTests.swift`**
  Cover:
  - `testFourWaySwipeResolutionLeftRightUpDown`: verify horizontal swipe `<= -22pt` fires `swipeLeftAction`, `>= +22pt` fires `swipeRightAction`, vertical swipe fires `swipeUpAction`/`swipeDownAction`, and missing direction falls back to `primaryAction`.
  - `testBackspaceSwipeStillPrioritizesWordDeleteAndUndoOverSwipeLeftRight`: backspace key with `swipeLeftAction` still emits `.backspaceSwipeDeleteWord` / `.backspaceSwipeUndo`.
  - `testLongPressCandidatesDragSelectionAndCommit`: trigger `handleLongPressTick` on key with `longPressCandidates: ["。", "，", "？", "！"]` and `longPressAction: .insertText("X")` -> emits `.longPressCandidatesChanged(keyID: ..., candidates: [...], selectedIndex: 0)`, dragging right by `+40pt` updates `selectedIndex` to `1`, lifting emits `.action(.insertText("，"))` and clears popup without firing `longPressAction` or `primaryAction`.
  - `testTrackpadGestureCalculatorHorizontalAndVerticalStepsWithDamping`: horizontal drag `27pt` emits `horizontalSteps == 3, verticalSteps == 0`; vertical drag `-44pt` emits `verticalSteps == -2, horizontalSteps == 0`; diagonal drag suppresses minor axis.

- [ ] **Step 2: Run tests to verify RED**
  Run: `swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution --filter V13RendererTouchAndTrackpadTests`
  Expected: FAIL.

- [ ] **Step 3: Implement `MultiTouchKeyTracker` updates & `TrackpadGestureCalculator.swift`**
  - Add `isLongPressCandidateMode: Bool`, `longPressCandidates: [String]`, `longPressSelectedIndex: Int`, `longPressAnchorX: CGFloat` to `ActiveTouch`.
  - Update `scheduleLongPressIfNeeded` in `FreeCanvasKeyboardView` so keys with non-empty `longPressCandidates` also schedule the `0.38s` long-press timer!
  - In `FreeCanvasKeyboardView`, record clean primary-tap touch offsets `(dx, dy)` relative to key rect when `preset.canvas.touchHeatmapEnabled` is true and touch ends as primary tap (not swipe/cursor/long-press).

- [ ] **Step 4: Implement `BackgroundImageCache.loadKeycapTexture`, `LongPressCandidatePopupView`, `TrackpadOverlayView`, and `FreeCanvasKeyboardView` visual upgrades**
  - `KeyCapLayerNode`: split outer `container` (shadow) and clipped `surfaceLayer` (`masksToBounds = true`) containing `textureLayer`, `sheenLayer` (`CAGradientLayer`), `symbolLayer`, `mainLabel`, and 4 corner sub-labels (`swipeUpLabel` top-right, `swipeDownLabel` bottom-right, `swipeLeftLabel` top-left, `swipeRightLabel` bottom-left).
  - Add bounded SF Symbol `CGImage` cache (`NSCache`, `countLimit: 64`, cleared on `handleMemoryWarning()`).
  - Add single `backdropBlurView: UIVisualEffectView` toggled by `palette.backdropGlassEnabled`.
  - Add `UIFont.freeKeyFont(family:size:weight:)` supporting `.system`/`.rounded`/`.serif`/`.monospaced`.
  - Apply `KeyShape` (`.roundedRect`, `.capsule`, `.circle` centered inscribed square) to `surfaceLayer` + shadow path.
  - Apply `palette.englishAccentColor` (when `!isChineseMode`) and `palette.layerAccentColors?[activeLayer]` to status/layer indicator borders.
  - Apply `KeyPressAnimation` (`.scaleBounce` `0.93` transform, `.glowPulse` highlight border animation) outside `CATransaction.setDisableActions(true)`.
  - Ensure `TrackpadOverlayView` has zero unguarded `UIScrollView`s, lays out below `topBarView`, and is dismissed when switching presets/overlays.

- [ ] **Step 5: Run `KeyboardRendererCoreTests` to verify GREEN**
  Run: `swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution`
  Expected: All existing + new tests PASS.

- [ ] **Step 6: Commit**
  ```bash
  git add Packages/KeyboardRenderer
  git commit -m "feat(renderer): add 4-way swipes, long-press candidates, shapes, glass/font/texture skin engine, and trackpad overlay"
  ```

---

### Task 3: `FreeKeyExtension` Wiring (Trackpad & Opt-In Heatmap)

**Files:**
- Modify: `FreeKeyExtension/KeyboardViewController.swift`

**Interfaces:**
- Consumes: `FreeCanvasKeyboardView.presentTrackpadOverlay()`, `onMoveCursorVertical`, `onTouchSample`, `TrackpadLineNavigator`, `TouchHeatmapStore`.
- Produces: Complete end-to-end trackpad vertical navigation and debounced atomic heatmap recording inside the system keyboard extension.

- [ ] **Step 1: Wire `KeyAction.toggleTrackpad` and `onMoveCursorVertical` in `KeyboardViewController.swift`**
  - In `handleKeyAction(_:)`: `case .toggleTrackpad: keyboardView.presentTrackpadOverlay()` (also clear active composition or commit? Dismiss overlays and present trackpad; clear swipe-delete undo stack).
  - In `viewDidLoad()`: set `keyboardView.onMoveCursorVertical = { [weak self] steps in ... }`: iterate `abs(steps)` times calling `TrackpadLineNavigator.characterOffset(direction: steps < 0 ? .up : .down, beforeCursor: proxy.documentContextBeforeInput ?? "", afterCursor: proxy.documentContextAfterInput ?? "")` and `proxy.adjustTextPosition(byCharacterOffset: offset)` when `offset != 0`.

- [ ] **Step 2: Wire opt-in debounced `TouchHeatmapStore` recorder in `KeyboardViewController.swift`**
  - Maintain `private var pendingHeatmapSamples: [(keyId: UUID, layerId: LayerId, dx: Double, dy: Double)] = []`.
  - In `keyboardView.onTouchSample`: guard `currentPreset.canvas.touchHeatmapEnabled` is `true`, append sample; flush when `pendingHeatmapSamples.count >= 20`.
  - Flush in `viewWillDisappear(_:)` and before switching presets (`handleSelectPreset(id:)`).
  - Flush writes to `TouchHeatmapStore(rootDirectory: appGroupRoot)` ONLY when `hasFullAccess` is true and App Group URL resolves; otherwise silently drops buffer without error or alert.

- [ ] **Step 3: Build `FreeKeyExtension` target (Simulator) to verify compilation**
  Run:
  ```bash
  xcodebuild -project FreeKey.xcodeproj -scheme FreeKey \
    -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' \
    -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
    build-for-testing
  ```
  Expected: `BUILD SUCCEEDED`.

- [ ] **Step 4: Commit**
  ```bash
  git add FreeKeyExtension/KeyboardViewController.swift
  git commit -m "feat(extension): wire v1.3 trackpad vertical navigation and opt-in local heatmap recorder"
  ```

---

### Task 4: `FreeKeyApp` Canvas Studio, Advanced Skin UI, & Integration Tests

**Files:**
- Modify: `FreeKeyApp/AppState/PresetGalleryStore.swift`
- Modify: `FreeKeyApp/Views/Editor/EditorViewModel.swift`
- Modify: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`
- Modify: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/SkinInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/CanvasInspectorPanel.swift`
- Test: `FreeKeyTests/V13EditorAndExtensionTests.swift`

**Interfaces:**
- Consumes: Task 1 & Task 2 public APIs.
- Produces:
  - `EditorViewModel`: `isMultiSelectMode`, `selectedKeyIDs`, `toggleKeySelection(id:)`, `selectAllKeysInActiveLayer()`, `clearMultiSelection()`, `alignSelectedKeys(_:)`, `distributeSelectedKeys(_:)`, `setKeycapTexture(_:target:)` (`enum TextureTarget { case globalNormal, globalSpecial, selectedKey }`), `touchHeatmap`, `showHeatmapOverlay`, `reloadHeatmap()`, `recordLiveTestTouchSample(keyId:dx:dy:)`, `applyErgonomicAdjustment() -> Int`, `resetHeatmap()`.

- [ ] **Step 1: Write failing tests in `FreeKeyTests/V13EditorAndExtensionTests.swift`**
  Cover:
  - `testMultiSelectAlignAndDistributeAreSingleStepUndoable`: select 3 keys in `EditorViewModel`, call `alignSelectedKeys(.top)` and `distributeSelectedKeys(.horizontal)`, assert aligned/distributed coordinates, call `undo()` once and verify restoration.
  - `testKeycapTextureDownsampleAndAssetPersistenceCollection`: import synthetic 600×600 PNG via `setKeycapTexture(_:target: .selectedKey)` and `.globalNormal`; assert `assetsToPersist()` includes both texture asset names + background assets, and `PresetGalleryStore.exportKBPack` preserves them on round-trip import.
  - `testErgonomicAdjustmentAppliesAndUndoes`: seed `TouchHeatmapStore` with biased samples (`sampleCount: 12`, `meanDx: 0.45`), call `viewModel.reloadHeatmap()` then `viewModel.applyErgonomicAdjustment()`; assert `adjustedCount == 1`, key shifted right, and `undo()` restores original frame.
  - `testKeyboardViewPresentsTrackpadOverlayAndEmitsHeatmapSamples`: instantiate `FreeCanvasKeyboardView`, toggle trackpad overlay (verify visible & mutually exclusive with emoji overlay), enable `touchHeatmapEnabled`, simulate clean tap on a key and verify `onTouchSample` fires with bounded `dx`/`dy`.

- [ ] **Step 2: Implement `PresetGalleryStore.collectReferencedAssets(for:)` and `EditorViewModel` v1.3 state & actions**
  - Extend `collectReferencedAssets(for:)` and `assetsToPersist()` to collect:
    - `light`/`dark` background image assets;
    - `light`/`dark` `keyStyle.textureAssetName` and `specialKeyStyle.textureAssetName`;
    - all layers' keys' `styleOverride?.textureAssetName`.
  - Downsample keycap textures to `maxPixelSize = 256`, `maxBytes = 256 * 1024` (PNG if alpha channel present & fits within 256 KB, else JPEG).

- [ ] **Step 3: Upgrade `FreeCanvasEditorView`, `KeyInspectorPanel`, `SkinInspectorPanel`, and `CanvasInspectorPanel`**
  - `FreeCanvasEditorView`:
    - Add **"多选"** button in canvas top strip; show compact align/distribute toolbar when `selectedKeyIDs.count >= 2` (左/居中/右/顶/垂直中/底/水平均分/垂直均分/同宽/同高/全选).
    - Render multi-select borders and optional heatmap landing-offset overlay (warm dot + center-to-landing vector) in `CanvasEditOverlay`.
    - Wire `LiveTestSession` to handle `.toggleTrackpad`, vertical cursor stepping via `TrackpadLineNavigator`, and `viewModel.recordLiveTestTouchSample(...)`.
  - `KeyInspectorPanel`: add SF Symbol field + quick icon chips, Left/Right swipe editors, `longPressCandidates` editor + quick preset chips (`标点变体`, `拼音声调`), per-key `KeyShape` picker, per-key keycap texture picker/clear.
  - `SkinInspectorPanel`: add Backdrop Glass toggle, Surface Material picker, Font Family picker, Press Animation picker, Global Key Shape picker, Global Keycap Texture picker/clear, English Accent Color & Per-Layer Accent Colors.
  - `CanvasInspectorPanel`: add "人体工学热力图（纯本地）" section (opt-in toggle, sample count, overlay toggle, "一键人体工学微调" with result toast/message, "清空热力图数据").

- [ ] **Step 4: Run all 4 test suites to verify GREEN**
  Run:
  ```bash
  swift test --package-path Packages/KeyboardCore --disable-automatic-resolution
  swift test --package-path Packages/InputEngine --disable-automatic-resolution
  swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution
  xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey \
    -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' \
    -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution
  ```
  Expected: 100% PASS across all 4 suites.

- [ ] **Step 5: Commit**
  ```bash
  git add FreeKeyApp FreeKeyTests
  git commit -m "feat(app): add v1.3 multi-select align/distribute, pro skin studio, 4-way/icon/shape inspectors, and heatmap UI"
  ```

---

### Task 5: Whole-Branch Audit, Release arm64 `.ipa` & Sign-Off

- [ ] **Step 1: Dispatch fresh whole-branch code review**
  Verify every item in `Global Constraints` and `Review Focus`, especially:
  - Zero per-key `UIVisualEffectView` allocations;
  - Zero silent `UIPasteboard.general` reads;
  - `schemaVersion == 1` backward compatibility;
  - Heatmap stores zero typed text/timestamps and defaults OFF;
  - Every `UIScrollView` in `KeyboardRenderer` calls `disableScrollEdgeEffects(on:)`.

- [ ] **Step 2: Build unsigned Release arm64 `.ipa` and verify bundle**
  ```bash
  xcodebuild -project FreeKey.xcodeproj -scheme FreeKey -configuration Release \
    -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
    -derivedDataPath DerivedData build

  rm -rf DerivedData/Payload DerivedData/FreeKey-unsigned.ipa
  mkdir -p DerivedData/Payload
  cp -R DerivedData/Build/Products/Release-iphoneos/FreeKey.app DerivedData/Payload/
  (cd DerivedData && zip -qry FreeKey-unsigned.ipa Payload)
  ls -lh DerivedData/FreeKey-unsigned.ipa
  du -sh DerivedData/Payload/FreeKey.app/PlugIns/FreeKeyExtension.appex/RimeData
  ```
  Expected: `BUILD SUCCEEDED`, `FreeKey-unsigned.ipa` created (~5 MB), `RimeData` ≤ 8 MB, `PrivacyInfo.xcprivacy` (`35F9.1`) present in both `.app` and `.appex`.
