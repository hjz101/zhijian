# FreeKey v1.2（阶段 2：输入效率与多模态跃升）设计文档

- **日期**：2026-12-19
- **基线版本**：FreeKey v1.1（`main` `195f46e`，68/68 自动化测试通过，无签名 Release `.ipa` 4.6 MB）
- **目标平台**：iOS 26.0+（Swift 6.4.2 / Xcode 27.2，免付费 Apple 开发者账号）
- **核心约束**：
  - Keyboard Extension 稳态内存 **≤ 40 MB**，首帧 **< 100 ms**
  - 内置 `FreeKeyExtension/Resources/RimeData/` 编译总大小 **≤ 8 MB**（实际预计 ~2.0 MB）
  - 全栈零 GPL/LGPL 依赖，所有新数据与算法为 MIT / BSD / 原创代码
  - Keyboard Extension 对 App Group 全程**只读**，不依赖「完全访问」的功能必须在关闭完全访问时完整可用
  - `KeyboardPreset.schemaVersion` 保持 `1`，所有新增配置字段向后兼容 `decodeIfPresent` 默认值
  - iOS 26 键盘扩展内所有新增 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)`

---

## 1. 目标与范围

FreeKey v1.2 聚焦**输入内核能力与高频日常效率**，把 FreeKey 从「可用全拼自定义键盘」升级为「全拼 / 双拼 / 九宫格多模态 + 个人快捷码 + 动态模板 + 智能算式/配对/退格手势 + Emoji/颜文字面板」的全能主力输入法：

1. **多模态内置 Rime 方案 + 多方案槽位一键轮切**
   - 共享单一 `freekey_pinyin.table.bin`（1.8 MB），新增 3 套零词典重复的内置方案（仅增加轻量 `.prism.bin`）：
     - `freekey_pinyin`（全拼，默认）
     - `freekey_xiaohe`（小鹤双拼）
     - `freekey_ziranma`（自然码双拼）
     - `freekey_t9`（九宫格 9 键拼音，复用 `freekey_pinyin` 6.5 万词库）
   - 新增内置起手模板 `StarterTemplates.t9NineKey()`（`九宫格 9 键`，含 3×3 数字字母键、左侧常用标点列、右侧退格/清空/换行）。
   - 新增 `RimeSlotStore`（或扩展 `RimePackIndex` 的向后兼容 `slots` 字段），允许用户配置最多 3 个快捷轮切槽位（内置方案与外部导入 Rime 包自由混排）；内置方案间切换通过 `RimeInputEngine.selectSchema(_:)` 在 **< 1 ms** 内原地热切，无需重启 `librime`。
2. **个人造词 / 快捷码（`CustomPhraseStore`）**
   - App Group 原子文件 `AppGroup/custom_phrases.json`（主 App CRUD，扩展只读，免完全访问）。
   - 在 `InputCoordinator` 层按编码实时匹配并置顶注入候选第 1 位，**零编译延迟**、自动覆盖全拼/双拼/九宫格及所有外部导入词库，且支持动态变量展开。
3. **动态变量模板（`TemplateExpander`）**
   - 常用语（`SnippetItem`）与个人快捷码（`CustomPhrase`）统一支持占位符实时展开：`{{date}}`、`{{time}}`、`{{datetime}}`、`{{weekday}}`、`{{clipboard}}`。
   - 当模板含 `{{clipboard}}` 且未开启「完全访问」时，不触发崩溃或弹窗骚扰，展开为空并弹出一次顶栏提示。
4. **标点自动配对（`PunctuationPairer`）与候选栏实时算式求值（`InlineCalculator`）**
   - 输入 `(` `[` `{` `"` `（` `【` `「` `《` `“` 时自动补全闭合符并将光标回退 1 位居中（`CanvasConfig.autoPairPunctuation`，默认开启）。
   - 输入 `=` 后紧跟数字或 `(` 进入轻量算式模式（如 `=128*15`、`=(12+8)/4`），纯 Swift 递归下降解析器（无 `NSExpression` 崩溃风险）实时在候选栏输出「结果」与「完整等式」，点击直接上屏；支持 `+ - * / × ÷ ()` 与小数、防除零/溢出/深层嵌套。
5. **退格左滑删整词 + 右滑撤销（`SmartBackspaceEngine`）**
   - 在 `MultiTouchKeyTracker` 为 `.backspace` 键增加水平滑动识别（左滑 `-28 pt` 触发 `.backspaceSwipeDeleteWord`，右滑 `+28 pt` 触发 `.backspaceSwipeUndo`）。
   - 基于 `UITextDocumentProxy.documentContextBeforeInput` 识别英文单词边界与中文短语/标点边界（单次最多删 12 字符防误清整段），维护最多 5 步内存撤销栈（新输入或切换宿主 App 自动清空防串文本）。
6. **本地拼音搜 Emoji + 自定义 Emoji / 颜文字面板（`EmojiCatalog` + `EmojiOverlayView`）**
   - 内置轻量原创 MIT 映射表（~350 常用 Emoji 含拼音关键词 + ~60 颜文字 + ~40 常用箭头/数学/货币符号），总内存占用 < 100 KB，零联网。
   - `InputCoordinator` 在中文候选页第 2–3 位（绝不抢占第 0 位中文首选）智能插入最多 2 个匹配 Emoji（`CanvasConfig.enableEmojiCandidates`，默认开启）。
   - `EmojiOverlayView` 作为第 4 个互斥浮层（位于 `topBarView` 下方，所有 `UIScrollView` 调用 `disableScrollEdgeEffects(on:)`），含「最近」「Emoji」「颜文字」3 个标签，最近使用存扩展自有 `UserDefaults.standard`。

---

## 2. 架构与模块改动

### 2.1 `KeyboardCore`（纯 Swift，无 UIKit）
- **`CanvasKeySpec.swift`**：`KeyAction` 新增 `.openEmojiPanel`、`.cycleInputSchema`。
- **`KeyboardPreset.swift`**：
  - `ToolbarItemKind` 新增 `.emoji`（默认开启？为防顶栏拥挤，`.emoji` 默认开启、`.cycleSchema` 默认关闭可手开；总计 12 项；保留 v1.0→v1.1 一次性迁移且不覆盖用户已关闭项）。
  - `CanvasConfig` 新增 `autoPairPunctuation: Bool = true`、`enableEmojiCandidates: Bool = true`、`defaultSchemaId: String? = nil`（全部 `decodeIfPresent` 默认值）。
- **`StarterTemplates.swift`**：新增 `StarterTemplates.t9NineKey()`（`defaultSchemaId = "freekey_t9"`，3×3 T9 键面，各键输出 `2`..`9` 字符，保留主/符号/数字 3 层）。
- **`Storage/CustomPhraseStore.swift`**：`CustomPhrase(id, code, text, priority)` + 原子读写 `AppGroup/custom_phrases.json` + 3 条示例快捷码（`yx`/`rq`/`sj`，其中 `rq -> {{date}}`、`sj -> {{time}}` 直接演示动态变量）。
- **`Storage/RimePackStore.swift`**：扩展 `RimePackIndex` 增加可选 `quickSlots: [RimeSchemaSlot]`（`enum RimeSchemaSlot: Codable, Hashable, Sendable { case builtin(schemaId: String, name: String); case external(packId: UUID) }`），`decodeIfPresent` 默认 3 槽位：`[全拼, 小鹤双拼, 九宫格]`；新增 `setQuickSlots(_:)`、`setActiveBuiltinSchema(_:)`（扩展 `activeBuiltinSchemaId: String?`，`activePackId == nil` 时生效）。
- **`InputUtilities/TemplateExpander.swift`**：`expand(_:now:clipboardText:) -> (text: String, missingClipboard: Bool)`。
- **`InputUtilities/InlineCalculator.swift`**：安全递归下降四则运算器 `evaluate(_ expression: String) -> String?`（整数去 `.0`，小数最多保留 6 位去尾零）。
- **`InputUtilities/PunctuationPairer.swift`**：`closingPair(for opening: String) -> String?`。
- **`InputUtilities/SmartBackspaceEngine.swift`**：`wordDeletion(before context: String) -> (deleteCount: Int, deletedText: String)`。
- **`InputUtilities/EmojiCatalog.swift`**：内置 Emoji（含分组与拼音检索词）+ 颜文字 + 符号表，`matchingEmojis(forPinyin:limit:)`。

### 2.2 `InputEngine`
- **`Scripts/build_mit_pinyin_dict.py` & `RimeDictCompiler`**：
  - 产出 `default.yaml`（`schema_list` 含 `freekey_pinyin`、`freekey_xiaohe`、`freekey_ziranma`、`freekey_t9`）及 4 个 `.schema.yaml`。
  - 编译出共享 `freekey_pinyin.table.bin` + 4 个 `.prism.bin`，断言总大小 **≤ 8 MB**。
- **`RimeInputEngine.swift`**：新增 `selectSchema(_ schemaId: String) -> Bool`（在串行队列校验 `runtimeGeneration` 后直接调 `api.pointee.select_schema(sessionId, schemaId)`，`< 1 ms` 原地切换）。
- **`InputCoordinator.swift`**：
  - 集成 `customPhrases: [CustomPhrase]`（按小写前缀/精确码置顶注入候选，支持 `TemplateExpander`）、`enableEmojiCandidates`（在索引 2–3 位注入最多 2 个匹配 Emoji）、`autoPairPunctuation`（返回 `CoordinatorOutput.cursorOffsetAfterInsert: Int`）、`InlineCalculator`（`=` 算式实时候选）与 `selectSchema(_:)`。
  - 引入内部虚拟候选映射（`CoordinatorCandidateEntry`: `.customPhrase` / `.calculator` / `.emoji` / `.rime(Int)`），确保点击任意混合候选都能精准上屏并正确清理或推进 Rime 组合。

### 2.3 `KeyboardRendererCore` & `KeyboardRenderer`
- **`MultiTouchKeyTracker.swift`**：`TouchKeyEvent` 新增 `.backspaceSwipeDeleteWord`、`.backspaceSwipeUndo`；当按下键为 `.backspace` 时监听水平位移（`-28 pt` 触发删整词，支持步进继续左滑；`+28 pt` 触发撤销，并取消长按连续退格定时器）。
- **`EmojiOverlayView.swift`**：独立互斥浮层（位于 `topBarView` 下方），3 分段标签（最近 / Emoji / 颜文字），内部 `UIScrollView` 调用 `disableScrollEdgeEffects(on:)`。
- **`FreeCanvasKeyboardView.swift`**：
  - 接入 `emojiOverlay`（与 `presetSwitcherOverlay` / `snippetOverlay` / `clipboardOverlay` 四者互斥）、`recentEmojis`、`onSelectEmoji`、`onBackspaceSwipeDeleteWord`、`onBackspaceSwipeUndo`。

### 2.4 `FreeKeyExtension` & `FreeKeyApp`
- **`KeyboardViewController.swift`**：
  - 挂载 `CustomPhraseStore`（只读）、`TemplateExpander`、`SmartBackspaceEngine`（5 步撤销栈）、`EmojiOverlayView`（最近 Emoji 存 `UserDefaults.standard`）。
  - 支持 `.cycleInputSchema` 在 `quickSlots` 中轮切（内置方案原地 `selectSchema` + 顶栏提示 `"已切换：小鹤双拼"`；外部包触发既有安全热切）；若当前方案自带 `preset.canvas.defaultSchemaId`（如九宫格模板 `freekey_t9`），切预设时自动同步对应内置 schema。
  - 执行 `output.cursorOffsetAfterInsert`（标点自动配对光标居中）。
- **`FreeKeyApp`**：
  - 新增 `CustomPhrasesViewModel` + `CustomPhrasesView`（快捷码 CRUD）。
  - 升级 `DictionaryManagerView`：支持在内置 4 方案（全拼 / 小鹤双拼 / 自然码 / 九宫格）与外部导入词库间切换，并配置 3 个快捷轮切槽位。
  - 升级 `CanvasInspectorPanel`：增加「自动配对括号/引号」「中文候选显示 Emoji」开关，并展示全部 12 项顶栏按钮。
  - 升级 `KeyInspectorPanel` & `FreeCanvasEditorView`：支持绑定 `.openEmojiPanel`、`.cycleInputSchema`，试打区同步支持快捷码、算式与配对。

---

## 3. 边界条件与风险控制

- **算式模式误触发**：仅在输入 `=` 且紧跟 `0-9` 或 `(` 时进入算式缓冲；若输入 `=` 后紧跟其他字符或空格/回车，立即原样输出 `=` 不吞字。
- **标点配对不干扰组合**：拼音组合态（`!currentPreedit.isEmpty`）下输入标点先按既有逻辑提交首选再上屏标点，不强行回退光标打乱语境；仅空组合态触发配对居中。
- **退格撤销栈隐私隔离**：撤销栈仅驻留内存（上限 5 条，不落盘），在 `textDidChange` 切换输入框或 `viewWillDisappear` 时清空，杜绝跨 App 泄露上一文本框内容。
- **T9 9 键规则一致性**：在 `InputEngineTests` 中实测 `freekey_t9` 输入 `64426` (`nihao`) 输出 `"你好"`、`34` (`dh`) 输出 `"电话"`/`"对话"`，并实测 `freekey_xiaohe`（`ni hc` -> `"你好"`）与 `freekey_ziranma`（`ni hc` -> `"你好"`）。
- **无破坏性向后兼容**：老 v1.0 / v1.1 的 `preset.json` 与 `rime_index.json` 均能无损解码，既有 68 项测试保持全绿。
