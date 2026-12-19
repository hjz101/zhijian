# FreeKey v1.2（阶段 2：输入效率与多模态跃升）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task inline with strict TDD.

**Goal:** 交付 FreeKey v1.2——共享单份 1.8 MB MIT 词库新增小鹤双拼、自然码双拼与九宫格（T9）3 套内置 Rime 方案及九宫格模板、3 槽位多方案一键轮切、个人快捷码（`CustomPhraseStore`）、动态变量模板（`TemplateExpander`）、标点自动配对（`PunctuationPairer`）、候选栏 `=算式` 实时求值（`InlineCalculator`）、退格左滑删整词/右滑撤销（`SmartBackspaceEngine`）、本地 MIT 拼音搜 Emoji 与自定义 Emoji/颜文字浮层（`EmojiCatalog` / `EmojiOverlayView`），全量测试通过并产出无签名 Release `.ipa`。

**Architecture:** 沿用四层架构（`KeyboardCore` + `InputEngine` + `KeyboardRenderer` + `FreeKeyApp`/`FreeKeyExtension`）。所有纯逻辑工具（模板展开、递归下降算式、标点配对、语义退格、Emoji 映射）放在 `KeyboardCore` 保证 macOS 毫秒级单测；多模态内置方案通过共享 `freekey_pinyin.table.bin` + 独立 `.prism.bin` 将 `RimeData` 控制在 ~2.0 MB；内置方案切换在 `RimeInputEngine` 串行队列内走 `select_schema` < 1 ms 原地完成；个人快捷码、算式与 Emoji 候选在 `InputCoordinator` 层通过虚拟候选映射统一编排。

**Tech Stack:** Swift 6.4.2, Xcode 27.2, iOS 26.0+, UIKit/SwiftUI (`@Observable`), `ghostflyby/librime-xcframework` (`1.18.0-pack.0.0.0`, BSD-3-Clause), `weichsel/ZIPFoundation` (`0.9.21`, MIT), Python 3.

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-2-efficiency-multimodal-design.md`

---

## Global Constraints

- 最低系统版本：**iOS 26.0+**；本地模拟器：`iPhone 18 Pro Max`（`0ABF6856-30C5-4D70-89BD-46DF1542E955`）；无付费账号（`CODE_SIGNING_ALLOWED=NO` 打包无签名 Release `.ipa`）。
- 体积与内存红线：`RimeData/` 总大小 **≤ 8 MB**；扩展稳态内存 **≤ 40 MB**；首帧 **< 100 ms**；零 GPL/LGPL。
- 沙盒与零骚扰：App Group 对扩展严格只读；退格撤销栈仅存内存（上限 5 条）切窗清空；`{{clipboard}}` 未开完全访问时安全降级不弹窗骚扰。
- 向后兼容：`schemaVersion == 1`，所有新增模型字段用 `decodeIfPresent` 默认值，老 v1.0 / v1.1 数据无损解码。
- iOS 26 视觉规范：`EmojiOverlayView` 内全部 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)`，所有浮层位于 `topBarView` 下方保持互斥。
- 离线命令参数：本地 `swift test` / `xcodebuild` 均附带 `--disable-automatic-resolution` / `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution`。

## Review Focus

1. **多模态内置方案编译与切换（全拼 / 小鹤 / 自然码 / T9）**：4 套方案共享单一 `freekey_pinyin.table.bin`（`RimeData/` ≤ 8 MB），`freekey_t9` 输入 `64426` 首页出 `"你好"`、`34` 出 `"电话"`/`"对话"`；`freekey_xiaohe` / `freekey_ziranma` 输入 `nihc` 首页出 `"你好"`；`selectSchema(_:)` 受 `runtimeGeneration` 保护。
2. **个人快捷码 + 动态变量 + 算式 + 标点配对 + Emoji 混合编排**：快捷码排第 0 位且支持 `{{date}}` 展开；Emoji 候选注入第 2–3 位绝不抢占中文首选；`=128*15` 输出 `1920` 且防除零/深嵌套/非算式误吞 `=`；标点自动配对仅空组合态触发并返回 `cursorOffsetAfterInsert == -1`。
3. **退格左滑删整词 + 右滑撤销**：`MultiTouchKeyTracker` 识别 `-28 pt` / `+28 pt` 并取消长按连删；`SmartBackspaceEngine` 正确处理英文单词与中文标点/短语边界（上限 12 字）；撤销栈上限 5 条且在切换宿主输入框时清空。
4. **v1.0 / v1.1 向后兼容**：缺失 `autoPairPunctuation`、`enableEmojiCandidates`、`defaultSchemaId`、`quickSlots`、`activeBuiltinSchemaId` 的旧 JSON 均无损解码；`ToolbarItemSpec` 补齐 12 项且不覆盖用户已关闭的项。
5. **iOS 26 边缘模糊与互斥浮层**：`EmojiOverlayView` 位于 `topBarView` 下方、与其余 3 个浮层严格互斥，且其全部 `UIScrollView` 四边 `UIScrollEdgeEffect.isHidden == true`。

---

### Task 1: `KeyboardCore` v1.2 模型、T9 起手模板、`CustomPhraseStore`、`RimePackStore` 槽位与 5 个纯逻辑输入工具

**Files:**
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/KeyboardPreset.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/StarterTemplates.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/CustomPhraseStore.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/RimePackStore.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/TemplateExpander.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/InlineCalculator.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/PunctuationPairer.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/SmartBackspaceEngine.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/EmojiCatalog.swift`
- Modify: `Packages/KeyboardCore/Tests/KeyboardCoreTests/KeyboardPresetTests.swift`
- Create: `Packages/KeyboardCore/Tests/KeyboardCoreTests/V12CoreUtilitiesAndStoresTests.swift`

**Steps:**
- [ ] Step 1: 编写失败测试 `V12CoreUtilitiesAndStoresTests.swift`（覆盖 Review Focus #2/#3/#4：模板变量展开与无剪贴板降级、递归下降算式与除零/非法式安全拒绝、标点配对、中英文语义退格上限 12 字、Emoji 拼音匹配、`CustomPhraseStore` 种子与 CRUD、`RimePackStore` 3 槽位持久化与旧索引兼容、v1.1 `KeyboardPreset` 解码兼容与 `StarterTemplates.t9NineKey()`）。
- [ ] Step 2: 运行 `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution` 确认 RED。
- [ ] Step 3: 实现所有模型扩展、T9 模板、存储与 5 个 `InputUtilities` 工具。
- [ ] Step 4: 运行 `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution` 验证全部通过（0 警告）。
- [ ] Step 5: Commit `feat(core): add v1.2 multimodal models, T9 template, custom phrases, slots, and input utilities`。

---

### Task 2: `InputEngine` 多模态 Rime 方案编译（全拼/小鹤/自然码/T9）、`selectSchema` 与 `InputCoordinator` 统一编排

**Files:**
- Modify: `Scripts/build_mit_pinyin_dict.py`
- Modify: `Packages/InputEngine/Sources/RimeDictCompiler/main.swift`
- Modify: `FreeKeyExtension/Resources/RimeData/*`（重新编译，含 4 套 `.schema.yaml` + 4 套 `.prism.bin` + 共享 `freekey_pinyin.table.bin`，总大小 ≤ 8 MB）
- Modify: `Packages/InputEngine/Sources/InputEngine/InputMethodEngine.swift`
- Modify: `Packages/InputEngine/Sources/InputEngine/RimeInputEngine.swift`
- Modify: `Packages/InputEngine/Sources/InputEngine/InputCoordinator.swift`
- Create: `Packages/InputEngine/Tests/InputEngineTests/V12MultimodalAndCoordinatorTests.swift`

**Steps:**
- [ ] Step 1: 扩展 `Scripts/build_mit_pinyin_dict.py` 与 `RimeDictCompiler` 产出并编译 4 套共享表方案，验证 `FreeKeyExtension/Resources/RimeData` 总大小 ≤ 8 MB。
- [ ] Step 2: 编写失败测试 `V12MultimodalAndCoordinatorTests.swift`（覆盖 Review Focus #1/#2：小鹤 `nihc` -> `"你好"`、自然码 `nihc` -> `"你好"`、T9 `64426` -> `"你好"` 与 `34` -> `"电话"`/`"对话"`、`selectSchema` 切换与 stale generation 防护、快捷码首位注入 + 变量展开、`=128*15` 算式候选与独立 `=` 透传、标点配对 `cursorOffsetAfterInsert == -1`、Emoji 注入第 2–3 位不抢中文首选）。
- [ ] Step 3: 运行 `swift test --package-path Packages/InputEngine --disable-automatic-resolution --filter V12MultimodalAndCoordinatorTests` 确认 RED。
- [ ] Step 4: 实现 `RimeInputEngine.selectSchema(_:)` 与 `InputCoordinator` 全量 v1.2 混合候选/算式/配对编排。
- [ ] Step 5: 运行 `swift test --package-path Packages/InputEngine --disable-automatic-resolution` 验证全绿。
- [ ] Step 6: Commit `feat(engine): compile 4 shared-table Rime schemas and wire coordinator v1.2 features`。

---

### Task 3: `KeyboardRenderer` 退格滑删/滑撤手势与 `EmojiOverlayView` 互斥浮层

**Files:**
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/MultiTouchKeyTracker.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/EmojiOverlayView.swift`
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/FreeCanvasKeyboardView.swift`
- Create: `Packages/KeyboardRenderer/Tests/KeyboardRendererCoreTests/V12RendererTouchTests.swift`

**Steps:**
- [ ] Step 1: 编写失败测试 `V12RendererTouchTests.swift`（覆盖 Review Focus #3：退格左滑 `-28 pt` 触发 `.backspaceSwipeDeleteWord`、继续左滑步进触发、右滑 `+28 pt` 触发 `.backspaceSwipeUndo`、普通轻点仍输出 `.backspace`）。
- [ ] Step 2: 运行 `swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution --filter V12RendererTouchTests` 确认 RED。
- [ ] Step 3: 实现 `MultiTouchKeyTracker` 退格水平滑动、`EmojiOverlayView`（3 分段标签、所有 `UIScrollView` 调用 `disableScrollEdgeEffects(on:)`）与 `FreeCanvasKeyboardView` 四浮层互斥集成。
- [ ] Step 4: 运行 macOS 单测 + iOS Simulator `KeyboardRenderer` 构建验证 GREEN。
- [ ] Step 5: Commit `feat(renderer): add backspace swipe delete/undo gesture and Emoji/Kaomoji overlay`。

---

### Task 4: `FreeKeyExtension` 接入全套 v1.2 运行时能力

**Files:**
- Modify: `FreeKeyExtension/KeyboardViewController.swift`
- Modify: `FreeKeyTests/ExtensionIntegrationTests.swift`
- Modify: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`（最小详尽分支保持编译）
- Modify: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`（最小详尽分支保持编译）

**Steps:**
- [ ] Step 1: 在 `FreeKeyTests/ExtensionIntegrationTests.swift` 新增测试（覆盖 Review Focus #1/#5：验证包内 4 套 Rime 方案均存在且可拼出 `"你好"`、`EmojiOverlayView` 位于 `topBarView` 下方且四边 `UIScrollEdgeEffect.isHidden == true` 且与其余浮层互斥、`StarterTemplates.t9NineKey()` 首帧布局）。
- [ ] Step 2: 运行 `ExtensionIntegrationTests` 确认 RED。
- [ ] Step 3: 更新 `KeyboardViewController.swift` 接入 `CustomPhraseStore`（只读）、`TemplateExpander`（常用语与快捷码统一展开）、`SmartBackspaceEngine`（5 步内存撤销栈 + 切输入框清空）、`EmojiOverlayView`（最近 Emoji 存 `UserDefaults.standard`）、`quickSlots` 轮切与 `preset.canvas.defaultSchemaId` 同步、`cursorOffsetAfterInsert` 光标居中。
- [ ] Step 4: 运行 `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey` 验证 GREEN。
- [ ] Step 5: Commit `feat(extension): wire v1.2 custom phrases, templates, calculator, auto-pair, smart backspace, emoji, and schema slots`。

---

### Task 5: `FreeKeyApp` 个人快捷码管理、多方案/槽位词库管理与 v1.2 编辑器面板

**Files:**
- Create: `FreeKeyApp/AppState/CustomPhrasesViewModel.swift`
- Create: `FreeKeyApp/Views/CustomPhrasesView.swift`
- Modify: `FreeKeyApp/AppState/DictionaryManagerViewModel.swift`
- Modify: `FreeKeyApp/Views/DictionaryManagerView.swift`
- Modify: `FreeKeyApp/Views/GalleryView.swift`
- Modify: `FreeKeyApp/Views/Editor/CanvasInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`
- Create: `FreeKeyTests/V12AppStoresTests.swift`

**Steps:**
- [ ] Step 1: 编写失败测试 `V12AppStoresTests.swift`（验证 `CustomPhrasesViewModel` 种子与 CRUD、`DictionaryManagerViewModel` 切换内置 4 方案与管理 3 槽位、12 项 `ToolbarItemSpec.mergedWithAllKinds`）。
- [ ] Step 2: 运行 `V12AppStoresTests` 确认 RED。
- [ ] Step 3: 实现 `CustomPhrasesViewModel` / `CustomPhrasesView`、升级 `DictionaryManagerView`（4 内置方案 + 外部词库 + 快捷轮切槽位配置）、升级 `GalleryView` / `CanvasInspectorPanel` / `KeyInspectorPanel` / `LiveTestSession`。
- [ ] Step 4: 运行全量 `FreeKeyTests` 验证 GREEN。
- [ ] Step 5: Commit `feat(app): add custom phrases manager, multimodal schema slots UI, and v1.2 editor settings`。

---

### Task 6: 全量 4 套件回归校验、无签名 Release v1.2 `.ipa` 打包与全分支 Pro 审查

**Steps:**
- [ ] Step 1: 运行全部 4 个测试套件（`KeyboardCore` + `InputEngine` + `KeyboardRenderer` + `FreeKeyTests`）确认零失败。
- [ ] Step 2: 构建 Release `generic/platform=iOS` 无签名 `.ipa`，核检 `RimeData/` ≤ 8 MB、4 套 `.prism.bin` + 4 个 WAV + 双目标 `35F9.1` + 单一 `RimeDynamic.framework`。
- [ ] Step 3: 生成全分支 `review-package` 并派发 Pro 审查员全检，按需执行一轮 TDD 修复与全量复测重打 `.ipa`。
