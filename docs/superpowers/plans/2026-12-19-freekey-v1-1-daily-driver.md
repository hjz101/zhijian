# FreeKey v1.1（阶段 1：日常主力手感与效率跃升）实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在 FreeKey v1.0 基础上交付 v1.1——升级为 6.5 万词 MIT 高频简体词库并支持主 App 导入编译外部 Rime 词库/方案，新增全面屏自动去重 🌐 键、通用 82% 单手模式、4 套合成机械轴音效、免「完全访问」常用语浮层、显式抓取剪贴板历史浮层，并补齐 `PrivacyInfo.xcprivacy` `35F9.1` 声明与重新打包无签名 Release `.ipa`。

**Architecture:** 沿用 v1.0 四层架构（`KeyboardCore` + `InputEngine` + `KeyboardRenderer` + `FreeKeyApp`/`FreeKeyExtension`）。所有主 App 写盘（方案库、`snippets.json`、预编译 `rime_custom/`）经 App Group 对扩展严格只读；扩展私有状态（`userdb`、`clipboard_history.json`、单手模式）留在扩展自有沙盒；外部 Rime `.zip`/`.dict.yaml` 仅在主 App 串行队列内编译与探针验收，杜绝扩展内编译 OOM。

**Tech Stack:** Swift 6.4.2, Xcode 27.2, iOS 26.0+, UIKit/SwiftUI (`@Observable`), `AudioToolbox` (`AudioServicesPlaySystemSound`), `ghostflyby/librime-xcframework` (`1.18.0-pack.0.0.0`, BSD-3-Clause), `weichsel/ZIPFoundation` (`0.9.21`, MIT), `fxsjy/jieba` + `mozillazg/pinyin-data` + `mozillazg/phrase-pinyin-data` (MIT), Python 3.

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-1-daily-driver-design.md`

---

## Global Constraints

- 最低系统版本：**iOS 26.0+**；工具链：**Xcode 27.2 / Swift 6.4.2**；本地模拟器：`iPhone 18 Pro Max`（`0ABF6856-30C5-4D70-89BD-46DF1542E955`，`iOS 27.2`）；无付费 Apple 开发者账号（`CODE_SIGNING_ALLOWED=NO` 打包无签名 Release `.ipa`）。
- 内存与体积红线：Keyboard Extension 稳态内存 **≤ 40 MB**，首帧 **< 100 ms**；内置 `FreeKeyExtension/Resources/RimeData/` 总大小 **≤ 8 MB**；外部 Rime `.zip` 解压上限 **≤ 30 MB**，编译挂载上限 **≤ 20 MB**；4 套机械轴 WAV 单文件 **< 15 KB**，严禁引入 `AVAudioEngine`。
- 许可证合规：全栈内置代码与词库零 GPL/LGPL；`THIRD_PARTY_LICENSES.md` 必须补充 `fxsjy/jieba` MIT 许可；机械轴音效为脚本合成原始 PCM WAV。
- 沙盒与零骚扰：Keyboard Extension 对 App Group 全程**只读**；剪贴板历史存扩展自身 `Library/Application Support/clipboard_history.json`（上限 30 条、单条上限 4,000 字符），严禁 `viewWillAppear` 后台静默读 `UIPasteboard.general`。
- 向后兼容：`KeyboardPreset.schemaVersion` 保持 `1`，全部新增模型字段用 `decodeIfPresent` 默认值，老 v1.0 方案自动一次性补齐 `snippets`/`clipboardHistory`/`oneHandedMode` 3 个顶栏项且用户后续手动关闭后保持关闭。
- iOS 26 视觉规范：键盘扩展内所有新增 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)` 关闭四边 `UIScrollEdgeEffect`。
- 离线命令注意：在本地执行 `swift test` / `xcodebuild` 时优先加 `--disable-automatic-resolution` / `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` 避免 SwiftPM 卡在 GitHub 联网更新。

## Review Focus

1. **v1.0 旧版 `preset.json` / `.kbpack` 升级兼容**（缺失 `autoHideRedundantGlobe`、`soundProfile` 及 3 个新顶栏项）——必须无损解码、自动一次性补齐 3 个新顶栏项，且当用户把它们设为 `isEnabled: false` 后再次解码不会重新启用（测试锚定：Task 1）。
2. **恶意或损坏的外部 Rime 包导入**（含 `../` 路径穿越、> 30 MB zip bomb、或编译后 `a` 键探针无候选的坏包）——必须拒绝导入并回滚临时文件，绝不污染 `RimePackStore`（测试锚定：Task 2）。
3. **通用 82% 单手模式触控命中与横屏切换**——竖屏左/右模式按 82% 画布精准命中不偏移；横屏（`bounds.width > 500`）自动恢复 100% 全宽隐藏侧边栏（测试锚定：Task 3、Task 4）。
4. **剪贴板历史 30 条上限、置顶保护与 4,000 字截断**——超长文本安全截断，重复文本去重前移且保留 `isPinned`，超 30 条优先淘汰最旧未置顶项（测试锚定：Task 1）。
5. **iOS 26 边缘模糊回归**——新增 `SnippetOverlayView` 与 `ClipboardOverlayView` 内的 `UIScrollView` 必须关闭全部四边 `UIScrollEdgeEffect`（测试锚定：Task 4）。

---

## File Structure Map

```text
/Users/a138/Desktop/2/
├── THIRD_PARTY_LICENSES.md                                  # Modify: 补充 fxsjy/jieba (MIT) 许可声明
├── Scripts/
│   ├── build_mit_pinyin_dict.py                             # Modify: 融合 jieba 前 65,000 高频简体词与真实单字词频
│   └── generate_key_sounds.py                               # Create: 确定性合成 4 套 <15KB 16-bit 44.1kHz PCM WAV
├── Packages/
│   ├── KeyboardCore/
│   │   ├── Sources/KeyboardCore/
│   │   │   ├── Models/CanvasKeySpec.swift                   # Modify: KeyAction 新增 toggleOneHanded / openSnippets / openClipboardHistory
│   │   │   ├── Models/KeyboardPreset.swift                  # Modify: OneHandedMode, 10 种 ToolbarItemKind, autoHideRedundantGlobe, v1.0 顶栏迁移
│   │   │   ├── Models/SkinSpec.swift                        # Modify: FeedbackConfig 新增 SoundProfile (backward-compat decode)
│   │   │   └── Storage/
│   │   │       ├── SnippetStore.swift                       # Create: 常用语模型与 App Group 原子存储 + 4 条示范项
│   │   │       ├── ClipboardHistoryStore.swift              # Create: 剪贴板历史存储（30 条/4000 字/置顶/去重）
│   │   │       └── RimePackStore.swift                      # Create: 外部编译词库索引与原子管理（index-first 删除）
│   │   └── Tests/KeyboardCoreTests/
│   │       └── V11CoreModelsAndStoresTests.swift            # Create: v1.0 兼容迁移、Snippet/Clipboard/RimePack 单测
│   ├── InputEngine/
│   │   ├── Package.swift                                    # Modify: 添加 ZIPFoundation 0.9.21 供 RimePackImporter 流式解压校验
│   │   ├── Sources/InputEngine/
│   │   │   ├── RimeInputEngine.swift                        # Modify: RimeRuntime 新增 compilePack(sourceDir:outputDir:) 串行独占编译 + 探针
│   │   │   └── RimePackImporter.swift                       # Create: .zip / .dict.yaml 导入、安全校验、default.custom.yaml 防翻页补丁
│   │   └── Tests/InputEngineTests/
│   │       ├── InputEngineTests.swift                       # Modify: 补充 dh/jintian/xiexie/lv 高频词与字频断言
│   │       └── RimePackImporterTests.swift                  # Create: dict-only/zip 导入、路径穿越、30MB 超限、坏包回滚测试
│   └── KeyboardRenderer/
│       ├── Package.swift                                    # Modify: KeyboardRenderer target 声明 resources: [.process("Resources")]
│       ├── Sources/KeyboardRendererCore/
│       │   ├── EffectiveKeyMapper.swift                     # Create: 全面屏三层去重 🌐 替换纯函数
│       │   └── OneHandedLayoutCalculator.swift              # Create: 82% 单手画布 + 18% 侧栏 / 横屏自动还原纯函数
│       ├── Sources/KeyboardRenderer/
│       │   ├── Resources/Sounds/*.wav                       # Create: 4 套合成短 WAV (<15KB each)
│       │   ├── KeySoundPlayer.swift                         # Create: AudioServicesPlaySystemSound 懒注册与内存警告释放
│       │   ├── OneHandedSideRailView.swift                  # Create: 单手模式全宽还原 + 切换左右手侧栏
│       │   ├── SnippetOverlayView.swift                     # Create: 常用语浮层（关闭 UIScrollEdgeEffect）
│       │   ├── ClipboardOverlayView.swift                   # Create: 剪贴板历史浮层（显式抓取/置顶/删除/清空，关闭 UIScrollEdgeEffect）
│       │   ├── KeyboardTopBarView.swift                     # Modify: 暴露 disableScrollEdgeEffects 复用 + 新顶栏动作图标兼容
│       │   └── FreeCanvasKeyboardView.swift                 # Modify: 集成去重 🌐、单手缩放与侧栏、三互斥浮层与回调
│       └── Tests/KeyboardRendererCoreTests/
│           └── V11RendererCoreTests.swift                   # Create: EffectiveKeyMapper + OneHandedLayoutCalculator 单测
├── FreeKeyApp/
│   ├── PrivacyInfo.xcprivacy                                # Modify: 补充 NSPrivacyAccessedAPICategorySystemBootTime (35F9.1)
│   ├── AppState/
│   │   ├── SnippetLibraryViewModel.swift                    # Create: @Observable 常用语 App Group 同步状态
│   │   └── DictionaryManagerViewModel.swift                 # Create: @Observable 词库管理、异步导入编译与切换
│   └── Views/
│       ├── GalleryView.swift                                # Modify: 顶部入口直达「常用语」与「词库」
│       ├── SnippetsView.swift                               # Create: 常用语分类筛选与 CRUD 页面
│       ├── DictionaryManagerView.swift                      # Create: 内置词库与外部 Rime 导入管理页
│       └── Editor/
│           ├── CanvasInspectorPanel.swift                   # Modify: 全面屏去重 🌐 开关 + 合并补齐全部 10 项顶栏开关
│           ├── SkinInspectorPanel.swift                     # Modify: SoundProfile 选择器 + 实时试听按钮
│           ├── KeyInspectorPanel.swift                      # Modify: 动作列表新增单手/常用语/剪贴板历史
│           └── FreeCanvasEditorView.swift                   # Modify: LiveTestSession 优先挂载当前激活外部词库（仍 ephemeral）
├── FreeKeyExtension/
│   ├── PrivacyInfo.xcprivacy                                # Modify: 补充 NSPrivacyAccessedAPICategorySystemBootTime (35F9.1)
│   ├── Resources/RimeData/*                                 # Modify: 重新编译的 65,000 词 MIT 高频词库 (≤ 8 MB)
│   └── KeyboardViewController.swift                         # Modify: 外部词库热切与回退、单手持久化、KeySoundPlayer、常用语与剪贴板浮层
└── FreeKeyTests/
    ├── ExtensionIntegrationTests.swift                      # Modify: 断言 dh->电话、三层去重 🌐、单手布局、新浮层关闭 EdgeEffect、PrivacyInfo 35F9.1
    └── V11AppStoresTests.swift                              # Create: Snippet/Dictionary ViewModel 与 10 项顶栏合并单测
```

---

## Tasks

### Task 1: `KeyboardCore` v1.1 模型向后兼容扩展与 `SnippetStore` / `ClipboardHistoryStore` / `RimePackStore`

**Files:**
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/KeyboardPreset.swift`
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/SkinSpec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/SnippetStore.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/ClipboardHistoryStore.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/RimePackStore.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/V11CoreModelsAndStoresTests.swift`

**Interfaces:**
- Produces:
  - `KeyAction`: 新增 `.toggleOneHanded`, `.openSnippets`, `.openClipboardHistory`
  - `OneHandedMode: String, Codable, Hashable, Sendable, CaseIterable` (`.off`, `.left`, `.right`)
  - `ToolbarItemKind`: 新增 `.oneHandedMode`, `.snippets`, `.clipboardHistory`；`ToolbarItemSpec.defaultItems` 含全部 10 项（6 启 4 闭），`ToolbarItemSpec.mergedWithAllKinds(_ existing: [ToolbarItemSpec]) -> [ToolbarItemSpec]`
  - `CanvasConfig.autoHideRedundantGlobe: Bool`（默认 `true`，`decodeIfPresent` 兼容 v1.0；解码 v1.0 `toolbarItems` 若 3 个 v1.1 新 kind 全缺失则一次性追加 3 个启用项）
  - `FeedbackConfig.SoundProfile: String, Codable, Hashable, Sendable, CaseIterable` (`.system`, `.mechanicalClick`, `.mechanicalThock`, `.typewriter`, `.softPop`) + `FeedbackConfig.soundProfile: SoundProfile`（默认 `.system`，`decodeIfPresent` 兼容 v1.0）
  - `SnippetItem(id: UUID, title: String, content: String, category: String, updatedAt: Date)`、`SnippetStore(rootDirectory: URL)`（`loadAll()`, `saveAll(_:)`, `upsert(_:)`, `delete(id:)`, `seedStarterItemsIfEmpty()`）
  - `ClipboardEntry(id: UUID, text: String, isPinned: Bool, capturedAt: Date)`、`ClipboardHistoryStore(fileURL: URL, maxEntries: Int = 30, maxCharacterCount: Int = 4000)`（`loadEntries()`, `record(_:)`, `togglePin(id:)`, `delete(id:)`, `clearUnpinned()`）
  - `RimePackSummary(id: UUID, name: String, schemaId: String, compiledSizeBytes: Int64, importedAt: Date)`、`RimePackIndex(activePackId: UUID?, version: UInt64, packs: [RimePackSummary])`、`RimePackStore(rootDirectory: URL)`（`loadIndex()`, `packDirectory(id:)`, `registerCompiledPack(_:stagingDirectory:)`, `setActivePack(id:)`, `deletePack(id:)`）

- [ ] **Step 1: 编写失败单元测试 `V11CoreModelsAndStoresTests.swift`**

覆盖 Review Focus #1 与 #4：
- `testV10PresetJsonDecodesWithDefaultsAndMigratesV11ToolbarOnce`：手工构造不含 `autoHideRedundantGlobe`、`soundProfile` 且仅含 5 个 v1.0 `toolbarItems` 的旧 JSON，验证解码后 `autoHideRedundantGlobe == true`、`soundProfile == .system` 且追加了 `snippets`/`clipboardHistory`/`oneHandedMode`；再将三者置 `isEnabled = false` 编码重解，验证保持 `false` 不会重复开启。
- `testSnippetStoreSeedsFourItemsAndPersistsCRUD`：空目录初始化 4 条示例，执行新增/修改/删除并重读验证原子落盘。
- `testClipboardHistoryCaps30EvictsUnpinnedTruncates4000AndDeduplicates`：写入 4,500 字文本验证截断到 4,000 字；忽略纯空白；写入 35 条（含 3 条置顶）验证保留 30 条、3 条置顶全留且排最前；重复写入已有置顶项验证时间更新且保持置顶。
- `testRimePackStoreActivatesIncrementsVersionAndDeletesIndexFirst`：注册两个包，切换激活态验证 `version` 单调递增，切回 `nil` 恢复内置词库，删除激活包自动回退 `activePackId = nil` 并清理目录。

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution --filter V11CoreModelsAndStoresTests`
Expected: FAIL（新增类型/属性未定义）。

- [ ] **Step 3: 扩展 `CanvasKeySpec.swift`、`KeyboardPreset.swift`、`SkinSpec.swift` 并实现 3 个 Store**

`RimePackStore.deletePack(id:)` 坚持 index-first 原子更新后删目录并按 `Set<UUID>` 清理孤儿目录（沿用 Task 3 修复后的并发只读安全规范）。

- [ ] **Step 4: 运行 `KeyboardCore` 全量单测验证通过**

Run: `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution`
Expected: PASS（既有 21 项 + 新增 v1.1 测试全部通过，0 警告）。

- [ ] **Step 5: Commit**

```bash
git add Packages/KeyboardCore
git commit -m "feat(core): add v1.1 models, backward-compat migration, and snippet/clipboard/rime-pack stores"
```

---

### Task 2: MIT 6.5 万词高频简体词库升级与 `RimePackImporter` 外部词库导入编译（`InputEngine`）

**Files:**
- Modify: `THIRD_PARTY_LICENSES.md`
- Modify: `Scripts/build_mit_pinyin_dict.py`
- Modify: `FreeKeyExtension/Resources/RimeData/*`（由脚本+编译器重新生成，总大小 ≤ 8 MB）
- Modify: `Packages/InputEngine/Package.swift`
- Modify: `Packages/InputEngine/Sources/InputEngine/RimeInputEngine.swift`
- Create: `Packages/InputEngine/Sources/InputEngine/RimePackImporter.swift`
- Modify: `Packages/InputEngine/Tests/InputEngineTests/InputEngineTests.swift`
- Create: `Packages/InputEngine/Tests/InputEngineTests/RimePackImporterTests.swift`

**Interfaces:**
- Consumes: `RimePackStore`, `RimePackSummary`（Task 1）, `ZIPFoundation` (`0.9.21`)
- Produces:
  - `FreeKeyExtension/Resources/RimeData/`（65,000 高频 2–4 字词 + 真实词频单字，总体积 ≤ 8 MB）
  - `RimePackImportError` (`archiveTooLarge`, `pathTraversalDetected`, `missingSchemaOrDict`, `compileFailed(String)`, `compiledPackTooLarge`, `probeProducedNoCandidates`, `corruptArchive`)
  - `RimePackImporter.importPack(from sourceURL: URL, displayName: String?, into store: RimePackStore) throws -> RimePackSummary`（同时支持 `.zip` 完整方案与单个 `.dict.yaml`）
  - `RimeInputEngine.compileExternalPack(sourceDir: URL, schemaId: String, outputDir: URL) throws`（通过 `RimeRuntime` 串行队列协调独占维护编译 + `a` 键探针）

- [ ] **Step 1: 更新 `THIRD_PARTY_LICENSES.md` 与 `Scripts/build_mit_pinyin_dict.py` 并重新编译 `RimeData`**

`Scripts/build_mit_pinyin_dict.py` 拉取 `fxsjy/jieba` `jieba/dict.txt`（MIT）+ `mozillazg/phrase-pinyin-data`（MIT）+ `mozillazg/pinyin-data`（MIT），按语料词频给常用单字加权并筛选前 65,000 条 2–4 字全简体词条，经 `RimeDictCompiler` 编译到 `FreeKeyExtension/Resources/RimeData/`，断言总字节 **≤ 8 MB**。

Run: `python3 Scripts/build_mit_pinyin_dict.py --out /tmp/freekey_rime_v11_src && swift run --package-path Packages/InputEngine --disable-automatic-resolution RimeDictCompiler --src /tmp/freekey_rime_v11_src --out FreeKeyExtension/Resources/RimeData && du -sh FreeKeyExtension/Resources/RimeData`
Expected: `RimeData` 总大小 ≤ 8 MB，无报错。

- [ ] **Step 2: 编写失败测试（高频词断言 + `RimePackImporterTests.swift`）**

覆盖 Review Focus #2：
- 在 `InputEngineTests.swift` 增加 `testUpgradedMITDictionaryRanksDailyWordsOnPageZero`：`dh` 首页包含 `"电话"` 或 `"对话"`，`jintian` 首选 `"今天"`，`xiexie` 首选 `"谢谢"`，`lv` 首页包含 `"绿"`。
- 在 `RimePackImporterTests.swift` 覆盖：
  1. 导入单个 `.dict.yaml`（含自定义词如 `ceshici -> 测试词`），验证自动包裹 schema 编译成功、写入 `RimePackStore` 且用编译产物挂载 `RimeInputEngine` 可拼出 `"测试词"`；
  2. 导入含嵌套根目录的 `.zip` 方案（含 `default.yaml` 绑了 comma/period 翻页），验证自动剥离顶层目录、注入 `default.custom.yaml` 屏蔽移动端逗号翻页，并编译通过；
  3. 含 `../evil` 或 symlink 的 `.zip` 抛 `.pathTraversalDetected` 且不污染 `RimePackStore`；
  4. 解压超过 30 MB 的高压缩比 zip bomb 抛 `.archiveTooLarge`；
  5. 无法产生候选的坏 schema 抛 `.probeProducedNoCandidates` 或 `.compileFailed` 且回滚清理。

- [ ] **Step 3: 运行测试确认失败**

Run: `swift test --package-path Packages/InputEngine --disable-automatic-resolution --filter RimePackImporterTests`
Expected: FAIL（`RimePackImporter` 未定义）。

- [ ] **Step 4: 实现 `RimeInputEngine.compileExternalPack` 与 `RimePackImporter.swift`**

关键安全与并发细节：
- `Packages/InputEngine/Package.swift` 为 `InputEngine` 引入 `ZIPFoundation`（`0.9.21`）；
- `RimeRuntime` 串行队列执行维护前先安全清理现有 session 并 `finalize()`，编译完再 `finalize()` 复位 `initialized = false`，确保后续 `RimeInputEngine` 正常重建；
- 校验编译产出目录内全部运行时必需文件（所有 `.bin`、`.yaml`、`opencc/`、`lua/`）总字节 **≤ 20 MB**，然后做一次 `a` 键探针确认至少输出 1 个候选词。

- [ ] **Step 5: 运行 `InputEngine` 全量单测验证通过**

Run: `swift test --package-path Packages/InputEngine --disable-automatic-resolution`
Expected: PASS（原有 6 项 + 高频词测试 + `RimePackImporterTests` 全部通过）。

- [ ] **Step 6: Commit**

```bash
git add THIRD_PARTY_LICENSES.md Scripts/build_mit_pinyin_dict.py FreeKeyExtension/Resources/RimeData Packages/InputEngine
git commit -m "feat(engine): upgrade MIT dict with jieba frequencies and add RimePackImporter"
```

---

### Task 3: 4 套合成机械轴 WAV、`KeySoundPlayer` 与 `KeyboardRenderer`（去重 🌐、单手 82% 模式、常用语/剪贴板浮层）

**Files:**
- Create: `Scripts/generate_key_sounds.py`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds/mechanical_click.wav`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds/mechanical_thock.wav`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds/typewriter.wav`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds/soft_pop.wav`
- Modify: `Packages/KeyboardRenderer/Package.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/EffectiveKeyMapper.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/OneHandedLayoutCalculator.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/KeySoundPlayer.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/OneHandedSideRailView.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/SnippetOverlayView.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/ClipboardOverlayView.swift`
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/KeyboardTopBarView.swift`
- Modify: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/FreeCanvasKeyboardView.swift`
- Test: `Packages/KeyboardRenderer/Tests/KeyboardRendererCoreTests/V11RendererCoreTests.swift`

**Interfaces:**
- Consumes: `OneHandedMode`, `FeedbackConfig.SoundProfile`, `SnippetItem`, `ClipboardEntry`, `KeyAction`, `ToolbarItemKind`（Task 1）
- Produces:
  - `EffectiveKeyMapper.effectiveKeys(for keys: [CanvasKeySpec], layer: LayerId, needsInputModeSwitchKey: Bool, autoHideRedundantGlobe: Bool, isChineseActive: Bool) -> [CanvasKeySpec]`
  - `OneHandedLayoutGeometry(keyAreaFrame: CGRect, sideRailFrame: CGRect?, effectiveMode: OneHandedMode)`
  - `OneHandedLayoutCalculator.layout(bounds: CGRect, topBarHeight: CGFloat, requestedMode: OneHandedMode) -> OneHandedLayoutGeometry`
  - `KeySoundPlayer.shared`（`play(_ profile: FeedbackConfig.SoundProfile)`、`disposeIfInitialized()`）
  - `FreeCanvasKeyboardView` 新增配置与回调：`oneHandedMode: OneHandedMode`、`onChangeOneHandedMode: ((OneHandedMode) -> Void)?`、`snippets: [SnippetItem]`、`clipboardEntries: [ClipboardEntry]`、`onCaptureClipboard: (() -> Void)?`、`onToggleClipboardPin: ((UUID) -> Void)?`、`onDeleteClipboardEntry: ((UUID) -> Void)?`、`onClearUnpinnedClipboard: (() -> Void)?`、`presentSnippetOverlay()`、`presentClipboardOverlay()`、`dismissAllOverlays()`

- [ ] **Step 1: 编写 `Scripts/generate_key_sounds.py` 并生成 4 个 < 15 KB WAV**

纯 Python 标准库（`wave` + `struct` + `math`）合成 4 套听感截然不同的 44.1 kHz / 16-bit mono 短促 WAV（25–45 ms），确认每个文件 `< 15360` 字节。

Run: `python3 Scripts/generate_key_sounds.py --out Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds && ls -lh Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds`
Expected: 4 个 `.wav` 文件生成，单个均 < 15 KB。

- [ ] **Step 2: 编写失败测试 `V11RendererCoreTests.swift`**

覆盖 Review Focus #3：
- `effectiveKeyMapperReplacesGlobeAcrossMainSymbolsNumbersWhenRedundant`：当 `needsInputModeSwitchKey == false && autoHideRedundantGlobe == true` 时，验证 `.main` 替逗号/上划句号（中英联动）、`.symbols` 替 `、`/`/`、`.numbers` 替 `00` 且保留原 `id`/`frame`；当 `needsInputModeSwitchKey == true` 或 `autoHideRedundantGlobe == false` 时保持原 `.nextKeyboard` 不变。
- `oneHandedCalculatorShrinksTo82PercentInPortraitAndRestoresFullWidthInLandscape`：验证 393×284 竖屏下 `.right` 产生 `keyAreaFrame.width == floor(393 * 0.82)` 贴右且 `sideRailFrame` 在左侧，`.left` 相反；验证 852×224 横屏下自动返回 `effectiveMode == .off`、`sideRailFrame == nil` 且全宽。

- [ ] **Step 3: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution --filter V11RendererCoreTests`
Expected: FAIL（`EffectiveKeyMapper` / `OneHandedLayoutCalculator` 未定义）。

- [ ] **Step 4: 实现 `KeyboardRendererCore` 纯函数、4 个 UIKit 新视图及 `FreeCanvasKeyboardView` 集成**

关键约束：
- `SnippetOverlayView` 与 `ClipboardOverlayView` 内的 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)`；
- 三个浮层（`presetSwitcherOverlay` / `snippetOverlay` / `clipboardOverlay`）保持互斥：打开任一浮层时立即隐藏其余两个；
- `FreeCanvasKeyboardView` 在 `.editorPreview` 模式中跳过 `EffectiveKeyMapper` 替换（让用户始终看见并编辑原始 🌐 键），并在 `handleMemoryWarning()` 中调用 `KeySoundPlayer.disposeIfInitialized()`。

- [ ] **Step 5: 运行 macOS 单测 + iOS 模拟器 `KeyboardRenderer` 构建验证**

Run:
```bash
swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution && \
(cd Packages/KeyboardRenderer && xcodebuild build -scheme KeyboardRenderer -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955') | tail -n 10
```
Expected: `KeyboardRendererCoreTests` 全 PASS，iOS Simulator `** BUILD SUCCEEDED **` 且 0 警告。

- [ ] **Step 6: Commit**

```bash
git add Scripts/generate_key_sounds.py Packages/KeyboardRenderer
git commit -m "feat(renderer): add mechanical key sounds, redundant globe mapping, one-handed layout, and snippet/clipboard overlays"
```

---

### Task 4: `FreeKeyExtension` 接入全套 v1.1 运行时能力与 `PrivacyInfo.xcprivacy` 补齐

**Files:**
- Modify: `FreeKeyApp/PrivacyInfo.xcprivacy`
- Modify: `FreeKeyExtension/PrivacyInfo.xcprivacy`
- Modify: `FreeKeyExtension/KeyboardViewController.swift`
- Modify: `FreeKeyTests/ExtensionIntegrationTests.swift`

**Interfaces:**
- Consumes: `SnippetStore`, `ClipboardHistoryStore`, `RimePackStore`, `OneHandedMode`（Task 1）, `KeySoundPlayer`, `FreeCanvasKeyboardView` v1.1 回调（Task 3）
- Produces:
  - `FreeKeyExtension` 支持外部 Rime 词库热切与 ≤ 20 MB / 失败自动回退、单手模式 `UserDefaults` 持久化、机械轴音效播放与内存释放、常用语只读浮层、显式抓取剪贴板历史浮层（`Library/Application Support/clipboard_history.json`）。
  - 双目标 `PrivacyInfo.xcprivacy` 均含 `CA92.1`、`C617.1`、`35F9.1`。

- [ ] **Step 1: 为双目标 `PrivacyInfo.xcprivacy` 补充 `NSPrivacyAccessedAPICategorySystemBootTime` (`35F9.1`) 并编写扩展集成测试**

在 `FreeKeyTests/ExtensionIntegrationTests.swift` 新增测试（覆盖 Review Focus #3 与 #5）：
- `testBundledMITDictRanksDianhuaForDH`：验证内置 `RimeData` 输入 `dh` 首页含 `"电话"` 或 `"对话"`；
- `testInteractiveRedundantGlobeSubstitutionAndOneHandedLayout`：验证 `needsInputModeSwitchKey == false` 渲染替换与单手 `.right` 82% 布局；
- `testSnippetAndClipboardOverlaysDisableScrollEdgeEffects`：实例化 `FreeCanvasKeyboardView` 分别打开常用语与剪贴板浮层，验证其内部所有 `UIScrollView` 四边 `UIScrollEdgeEffect.isHidden == true`；
- `testPrivacyManifestsDeclareSystemBootTimeReason35F9`：解析 `FreeKeyApp.app/PrivacyInfo.xcprivacy` 与 `FreeKeyExtension.appex/PrivacyInfo.xcprivacy` 确认包含 `35F9.1`。

- [ ] **Step 2: 运行测试确认新用例 RED**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -only-testing:FreeKeyTests/ExtensionIntegrationTests -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO | tail -n 25`
Expected: FAIL（新断言尚未实现）。

- [ ] **Step 3: 更新 `FreeKeyExtension/KeyboardViewController.swift`**

关键逻辑：
- 词库解析：读取 `RimePackStore(rootDirectory: appGroupURL).loadIndex()`；记录 `loadedRimePackVersion` 与 `loadedRimePackID`，`viewWillAppear` 版本变化时热重建 `RimeInputEngine`；外部目录不存在、总大小 > 20 MB 或 `prepareIfNeeded()` 抛错时自动切回内置 `Bundle/RimeData` 并弹出一次 `"外部词库加载失败，已回退内置词库"`。
- 单手模式：读取/写入 `UserDefaults.standard` 的 `"extensionOneHandedMode"`，`.toggleOneHanded` 按 `.off → .right → .left → .off` 循环。
- 音效：`hasFullAccess && soundEnabled` 时，`.system` 走 `UIDevice.current.playInputClick()`，其余 4 种音色走 `KeySoundPlayer.shared.play(profile)`。
- 常用语：`.openSnippets` 从 App Group 只读刷新 `SnippetStore`（失败/无 App Group 时回退内置示范项）并展示 `SnippetOverlayView`。
- 剪贴板：`.openClipboardHistory` 读取扩展自身 `Library/Application Support/clipboard_history.json` 并展示 `ClipboardOverlayView`；仅在用户点「抓取当前剪贴板」时检查 `hasFullAccess` 并读 `UIPasteboard.general.string` 记录入库。

- [ ] **Step 4: 运行模拟器全量测试验证 GREEN**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO | tail -n 30`
Expected: PASS（0 失败，0 新警告）。

- [ ] **Step 5: Commit**

```bash
git add FreeKeyApp/PrivacyInfo.xcprivacy FreeKeyExtension/PrivacyInfo.xcprivacy FreeKeyExtension/KeyboardViewController.swift FreeKeyTests/ExtensionIntegrationTests.swift
git commit -m "feat(extension): wire external Rime packs, one-handed mode, mechanical sounds, snippets, clipboard, and 35F9.1 privacy"
```

---

### Task 5: `FreeKeyApp` — 常用语管理、外部词库管理、编辑器检查器升级与试打区外部词库支持

**Files:**
- Create: `FreeKeyApp/AppState/SnippetLibraryViewModel.swift`
- Create: `FreeKeyApp/AppState/DictionaryManagerViewModel.swift`
- Create: `FreeKeyApp/Views/SnippetsView.swift`
- Create: `FreeKeyApp/Views/DictionaryManagerView.swift`
- Modify: `FreeKeyApp/Views/GalleryView.swift`
- Modify: `FreeKeyApp/Views/Editor/CanvasInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/SkinInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`
- Test: `FreeKeyTests/V11AppStoresTests.swift`

**Interfaces:**
- Consumes: `SnippetStore`, `RimePackStore`, `ToolbarItemSpec.mergedWithAllKinds`, `FeedbackConfig.SoundProfile`（Task 1）, `RimePackImporter`（Task 2）, `KeySoundPlayer`（Task 3）
- Produces:
  - `SnippetLibraryViewModel` + `SnippetsView`（常用语 CRUD + 分类筛选 + App Group 同步）
  - `DictionaryManagerViewModel` + `DictionaryManagerView`（内置 MIT 词库 + 外部 `.zip`/`.dict.yaml` 异步导入编译、切换激活、删除）
  - 升级后的 `CanvasInspectorPanel`（全面屏去重 🌐 开关 + 全部 10 项顶栏开关）、`SkinInspectorPanel`（音色选择 + 即时试听）、`KeyInspectorPanel`（支持绑定新动作）、`FreeCanvasEditorView`（`LiveTestSession` 优先加载当前激活外部词库，仍为 `isEphemeral: true`）。

- [ ] **Step 1: 编写失败测试 `V11AppStoresTests.swift`**

验证：
- `SnippetLibraryViewModel` 首次加载种子、新增/编辑/删除并持久化；
- `DictionaryManagerViewModel` 导入临时 `.dict.yaml`、切换激活态与切回内置词库、删除包、坏包记录可读错误不破坏原列表；
- `ToolbarItemSpec.mergedWithAllKinds` 对 5 项旧列表补全全部 10 项并保留旧项启用状态。

- [ ] **Step 2: 运行测试确认失败**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -only-testing:FreeKeyTests/V11AppStoresTests -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO | tail -n 20`
Expected: FAIL（`SnippetLibraryViewModel` / `DictionaryManagerViewModel` 未定义）。

- [ ] **Step 3: 实现全部 ViewModel 与 SwiftUI 视图并更新编辑器面板**

关键细节：
- `DictionaryManagerViewModel.importPack(from:)` 正确配对 `startAccessingSecurityScopedResource()` / `defer` 并在 `Task.detached(priority: .userInitiated)` 中执行 `RimePackImporter.importPack`，UI 显示编译中进度条不卡主线程；
- `GalleryView` 保持单一 `@State activeAlert` 枚举，不叠加多 `.alert`；
- `SkinInspectorPanel` 点击「试听」直接调用 `KeySoundPlayer.shared.play(profile)`（`.system` 播放系统轻点击 `AudioServicesPlaySystemSound(1104)` 方便在主 App 试听）。

- [ ] **Step 4: 运行全量模拟器测试验证 GREEN**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO | tail -n 30`
Expected: PASS（全部 `FreeKeyTests` 通过，0 警告）。

- [ ] **Step 5: Commit**

```bash
git add FreeKeyApp FreeKeyTests
git commit -m "feat(app): add snippets manager, external Rime dictionary manager, and v1.1 editor inspectors"
```

---

### Task 6: 全量 4 套件回归校验与 v1.1 无签名 Release `.ipa` 打包

**Files:**
- Verify: 全部 4 套测试 + `DerivedData/FreeKey-unsigned.ipa`（gitignored）

**Interfaces:**
- Consumes: Tasks 1–5 全部改动

- [ ] **Step 1: 运行全部 4 个测试套件确认零失败**

Run:
```bash
swift test --package-path Packages/KeyboardCore --disable-automatic-resolution && \
swift test --package-path Packages/InputEngine --disable-automatic-resolution && \
swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution && \
xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO | tail -n 30
```
Expected: 4/4 套件全 PASS。

- [ ] **Step 2: 构建无签名 Release arm64 `.ipa` 并做产物全检**

Run:
```bash
xcodebuild build \
  -project FreeKey.xcodeproj \
  -scheme FreeKey \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath DerivedData/ios-release \
  -onlyUsePackageVersionsFromResolvedFile \
  -disableAutomaticPackageResolution \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" && \
APP="DerivedData/ios-release/Build/Products/Release-iphoneos/FreeKeyApp.app" && \
STAGE="DerivedData/ipa-stage" && OUT="DerivedData/FreeKey-unsigned.ipa" && \
rm -rf "$STAGE" "$OUT" && mkdir -p "$STAGE/Payload" && cp -R "$APP" "$STAGE/Payload/FreeKeyApp.app" && \
(cd "$STAGE" && zip -qry "../FreeKey-unsigned.ipa" Payload) && rm -rf "$STAGE" && \
ls -lh "$OUT" && du -sh "$APP" "$APP/PlugIns/FreeKeyExtension.appex" "$APP/PlugIns/FreeKeyExtension.appex/RimeData" && \
find "$APP" -name "*.wav" -exec ls -lh {} + && \
plutil -p "$APP/PlugIns/FreeKeyExtension.appex/PrivacyInfo.xcprivacy" | grep -q "35F9.1" && echo "OK: 35F9.1" && \
test ! -d "$APP/PlugIns/FreeKeyExtension.appex/Frameworks" && echo "OK: single RimeDynamic"
```
Expected: `FreeKey-unsigned.ipa` 产出，`RimeData/` ≤ 8 MB，4 个 WAV < 15 KB 均打入包内，`35F9.1` 存在，无重复 `RimeDynamic.framework`。
