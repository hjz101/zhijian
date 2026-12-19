# FreeKey v1.3 & v1.4 完整研发移交单文件（All-in-One）

> **说明：** 本文档为单文件完整版，整合了项目基线与工程红线、v1.3 设计规格与 TDD 实施计划、v1.4 设计规格与 TDD 实施计划，以及构建打包与 QA 验收清单，可直接转发给接手研发或 AI 编程代理使用。

## 目录
- [第一部分：项目基线、环境命令、工程红线与验收清单](#part-1)
- [第二部分：FreeKey v1.3 设计规格（极致画布与高级皮肤）](#part-2)
- [第三部分：FreeKey v1.3 详细 TDD 实施计划](#part-3)
- [第四部分：FreeKey v1.4 设计规格（生态分享、宏与全量离线备份）](#part-4)
- [第五部分：FreeKey v1.4 详细 TDD 实施计划](#part-5)

---

<a id="part-1"></a>
# 第一部分：项目基线、环境命令、工程红线与验收清单

## FreeKey v1.3 & v1.4 研发移交文档（Engineering Handoff）

**项目名称：** FreeKey（iOS 26+ 原生自由画布 DIY 定制键盘，“千人千面”）  
**基线版本：** FreeKey v1.2（已合入 `main` 分支 `d5aacf7`，85/85 测试全绿，未签名 `.ipa` 4.9 MB）  
**文档用途：** 面向接手开发 FreeKey **v1.3** 与 **v1.4** 的工程师或 AI 研发团队，提供完整环境说明、架构约束、避坑指南、详细规格、分步 TDD 实施计划与验收标准。

---

### 1. 文档导航（本仓库内）

接手时请按以下顺序阅读：

1. **本文档（总览与交接规范）：** `docs/handoff/FREEKEY-V1.3-V1.4-HANDOFF.md`
2. **FreeKey v1.3 设计规格：** `docs/superpowers/specs/2026-12-19-freekey-v1-3-canvas-studio-skin-design.md`
3. **FreeKey v1.3 TDD 实施计划：** `docs/superpowers/plans/2026-12-19-freekey-v1-3-canvas-studio-skin.md`
4. **FreeKey v1.4 设计规格：** `docs/superpowers/specs/2026-12-19-freekey-v1-4-sharing-macros-backup-design.md`
5. **FreeKey v1.4 TDD 实施计划：** `docs/superpowers/plans/2026-12-19-freekey-v1-4-sharing-macros-backup.md`

> **严格交付顺序：** 必须先完成并合并 **v1.3** 至 `main`，再基于合并后的 `main` 切分支开发 **v1.4**。  
> 原因：v1.4 的 `PresetShareCodec` 需要剥离 v1.3 新增的 `textureAssetName`，且 v1.4 的 `FullBackupCodec` 需要完整备份/恢复 v1.3 新增的按键贴图资源。

---

### 2. 当前代码库基线与架构总览（v1.2）

#### 2.1 已交付能力（v1.0 – v1.2）
- **自由画布编辑器 & 方案库：** 任意拖拽/缩放按键、8 向锚点、磁吸对齐、重叠预警、50 步 Undo/Redo、`.kbpack` 方案包导入/导出、5 套内置起始模板（含 26 键、单手、数字、T9 九宫格等）。
- **多模式 Rime 引擎：** 内置 4 套共享词库表的 Rime 方案（全拼 `freekey_pinyin`、小鹤双拼 `freekey_xiaohe`、自然码双拼 `freekey_ziranma`、T9 九宫格 `freekey_t9`），共享 1.8 MB MIT 词库，内置 `RimeData/` 总计 1.84 MB；支持 3 槽位快捷切方案与外部 Rime `.zip` 词库编译导入。
- **高效输入工具链：** 自定义短语（`CustomPhraseStore`）、动态模板变量（`{{date}}`/`{{time}}`/`{{datetime}}`/`{{clipboard}}`）、中英文成对标点自动补全与光标回退、行内计算器（`=1+2*3`）、退格左划按词删除 / 右划撤销、4 分类 Emoji/颜文字/符号面板、常用语面板、剪贴板历史、82% 竖屏单手模式、4 套合成机械轴 WAV 音效（每条 < 4 KB）。

#### 2.2 仓库目录与模块边界

```text
FreeKey/
├── FreeKey.xcodeproj/                   # objectVersion 77 (PBXFileSystemSynchronizedRootGroup: 新增 .swift 自动识别，无需手改 .pbxproj)
├── FreeKeyApp/                          # 主 App（SwiftUI）：方案库、自由画布编辑器、词库/常用语/自定义短语管理
│   ├── AppState/                        # PresetGalleryStore, DictionaryManagerViewModel, CustomPhrasesViewModel, SnippetLibraryViewModel
│   ├── Views/                           # GalleryView, SnippetsView, CustomPhrasesView, DictionaryManagerView, OnboardingSheet
│   └── Views/Editor/                    # FreeCanvasEditorView (+ LiveTestSession), EditorViewModel, Key/Skin/CanvasInspectorPanel
├── FreeKeyExtension/                    # 系统键盘扩展（UIKit）：KeyboardViewController + Resources/RimeData/
├── FreeKeyTests/                        # Host App & Extension 集成测试
├── Packages/
│   ├── KeyboardCore/                    # 纯 Swift 模型、几何、输入工具、文件存储（零 UIKit 依赖，macOS 直接跑 swift test）
│   ├── InputEngine/                     # Rime C-API 封装 (librime-xcframework 1.18.0) + InputCoordinator + RimeDictCompiler
│   └── KeyboardRenderer/                # KeyboardRendererCore (纯 Swift 触控状态机/布局) + KeyboardRenderer (UIKit CALayer 渲染器)
├── Scripts/                             # MIT 词库构建脚本 build_mit_pinyin_dict.py
└── DerivedData/FreeKey-unsigned.ipa     # 最新未签名 Release arm64 自签包
```

---

### 3. 构建、测试与打包命令（直接复用）

#### 3.1 环境要求
- macOS（Apple Silicon），Xcode 27.2，Swift 6.4.2，最低部署目标 **iOS 26.0+**。
- **离线参数必填**：仓库已锁定 `Package.resolved`，执行所有 `swift test` 与 `xcodebuild` 命令时**必须**携带离线防解析参数，避免 SwiftPM 尝试联网卡死。

#### 3.2 四套测试全量验证命令

```bash
# 1. KeyboardCore（纯 Swift）
swift test --package-path Packages/KeyboardCore --disable-automatic-resolution

# 2. InputEngine（含 Rime 4 方案实测）
swift test --package-path Packages/InputEngine --disable-automatic-resolution

# 3. KeyboardRendererCore（触控与手势状态机）
swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution

# 4. FreeKeyTests（iOS Simulator 集成测试；若本机模拟器 UDID 不同请先运行 xcrun simctl list devices available 替换）
xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution
```

#### 3.3 无付费开发者账号：未签名 Release arm64 `.ipa` 打包命令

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
```

---

### 4. 不可妥协的工程红线与避坑指南

接手团队在开发 v1.3 和 v1.4 时，**必须**守住以下硬约束（前序版本曾踩坑并已通过评审加固）：

| 类别 | 硬性约束 | 原因与避坑说明 |
| :--- | :--- | :--- |
| **开源协议** | **零 GPL / LGPL 依赖** | 仅允许 MIT / BSD / Apache-2.0 / BSL-1.0 或 Apple 系统框架（如 `Compression`、`CoreImage`、`VisionKit`）。v1.3 与 v1.4 **无需新增任何第三方依赖**。 |
| **无付费账号** | **零 CloudKit / 推送能力** | 备份与同步必须 100% 离线，通过 `.freekeybackup` + Files / iCloud Drive / AirDrop 实现。 |
| **向后兼容** | **`KeyboardPreset.schemaVersion == 1`** | 所有新增模型字段必须通过 `decodeIfPresent` 提供默认值，确保 v1.0/v1.1/v1.2 的 `preset.json` 与 `.kbpack` 无损解码。 |
| **内存上限** | **键盘扩展常驻 RAM ≤ 40 MB** | 1) 严禁给每个按键挂载独立 `UIVisualEffectView`（仅允许背景一层共享）；<br>2) 按键贴图导入强制降采样至 ≤ 256 px、≤ 256 KB，缓存上限 2 MB / 16 张；<br>3) `didReceiveMemoryWarning()` 必须清空图片与 SF Symbol 缓存。 |
| **隐私与剪贴板** | **严禁静默读取 `UIPasteboard.general`** | iOS 16–26 读取剪贴板会弹出系统横幅/授权框。仅当模板明确含 `{{clipboard}}` 或用户主动点击粘贴按钮时才读一次（宏内多次引用也最多读 1 次）。 |
| **热力图隐私** | **默认关闭，绝不记录文字或时序** | `touchHeatmapEnabled` 默认 `false`；仅保存聚合 `(keyId, layerId, meanDx, meanDy, sampleCount)` 到独立目录 `AppGroup/heatmap/<presetId>.json`，且绝不打入 `.freekeybackup`。 |
| **ZIP / 解压安全** | **防路径穿越、符号链接与 Zip-Bomb** | 1) 所有压缩包字节计数使用 `UInt64` 防 ZIP64 溢出；<br>2) 解压前先全量校验所有 entry 路径与 symlink；<br>3) `PresetShareCodec` 流式解压上限 256 KB；<br>4) `.freekeybackup` 覆盖恢复必须先在临时目录 100% 校验通过后再切换。 |
| **iOS 26 视觉** | **所有扩展内 `UIScrollView` 禁用边缘模糊** | 必须调用 `disableScrollEdgeEffects(on:)`，防止 iOS 26 顶部/底部 `UIScrollEdgeEffect` 糊掉候选词或工具栏。 |
| **Subview 顺序** | **`candidateScrollView` 先于 `toolbarScrollView`** | 现有集成测试通过 `topBarView.subviews.compactMap { $0 as? UIScrollView }.first` 查找候选栏，切勿打乱添加顺序。 |

---

### 5. FreeKey v1.3 需求与开发摘要（极致「千人千面」画布与高级皮肤）

> 详细接口、逐文件改动与 TDD 测试清单见：`docs/superpowers/plans/2026-12-19-freekey-v1-3-canvas-studio-skin.md`

#### 5.1 六大功能清单

| # | 功能模块 | 核心实现要点 |
| :-: | :--- | :--- |
| 1 | **四向划动键 + 长按多候选气泡** | `CanvasKeySpec` 新增 `swipeLeft*`、`swipeRight*`、`longPressCandidates`（最多 10 项）；四角副标渲染；`MultiTouchKeyTracker` 支持四向判定（退格键保留词删/撤销优先）与长按横向滑动选词松手上屏；新增 `LongPressCandidatePopupView`。 |
| 2 | **不规则形态 + SF Symbol + 状态色** | `KeyShape`（`roundedRect` / `capsule` / `circle`，正圆居中渲染且保留完整矩形点击热区）；`CanvasKeySpec.symbolName`（带 64 条上限 `CGImage` 缓存）；`ThemePalette` 新增 `englishAccentColor` 与 `layerAccentColors`。 |
| 3 | **高级皮肤引擎** | 1) 背景单层 `UIVisualEffectView` 开关 + 按键表层 `KeySurfaceMaterial`（`solid` / `frostedGlass` / `liquidGlass` 轻量 `CALayer` 高光边）；<br>2) 4 套原生字体族 `KeyFontFamily`（系统/圆润/衬线/等宽）；<br>3) 全局与单键按键贴图 `textureAssetName`（≤ 256 px、≤ 256 KB，随 `.kbpack` 导出）；<br>4) 按键动效 `KeyPressAnimation`（`none` / `scaleBounce` / `glowPulse`）。 |
| 4 | **全画布光标触控板** | `KeyAction.toggleTrackpad` + 工具栏 `.trackpad`；`TrackpadOverlayView` 覆盖画布（与其他浮层互斥）；左右按 `9 pt/字符` 精确步进，上下按 `22 pt/行` 经 `TrackpadLineNavigator`（真 `\n` 列对齐 + 中英文宽度估算回退）跳转；底部附 4 向微调键与「完成」。 |
| 5 | **画布多选批量对齐与均分** | `CanvasBatchLayoutEngine` 实现 6 向对齐 + 水平/垂直均分 + 同宽/同高；编辑器增加「多选」模式与快捷对齐工具条，批量操作单步 Undo。 |
| 6 | **本地点击偏移热力图 + 一键人体工学微调** | `TouchHeatmapStore`（默认关闭，防抖原子写 `AppGroup/heatmap/<uuid>.json`，主 App 试打也采样）；编辑器可视化落点偏移矢量；`ErgonomicLayoutOptimizer`（样本 ≥ 5、偏移 ≥ 0.08 生效，单次偏移上限 ±0.025 且自动防重叠），支持单步 Undo 与一键清空。 |

#### 5.2 v1.3 任务切分（建议 5 个独立 Commit）
1. `Task 1`：`KeyboardCore` 模型扩展 + 4 个纯算法引擎 + `V13CoreModelsAndEnginesTests`
2. `Task 2`：`KeyboardRendererCore` / `KeyboardRenderer` 四向手势、长按气泡、形态/皮肤/贴图渲染与触控板浮层 + `V13RendererTouchAndTrackpadTests`
3. `Task 3`：`FreeKeyExtension` 接入触控板上下跳转与防抖热力图采样
4. `Task 4`：`FreeKeyApp` 多选对齐工具、高级皮肤/按键检查器、贴图资源打包、热力图可视化与一键微调 + `V13EditorAndExtensionTests`
5. `Task 5`：全分支审查 + 四套测试全绿 + Release arm64 `.ipa` 验包

---

### 6. FreeKey v1.4 需求与开发摘要（生态分享、宏与全量离线备份）

> 详细接口、逐文件改动与 TDD 测试清单见：`docs/superpowers/plans/2026-12-19-freekey-v1-4-sharing-macros-backup.md`

#### 6.1 三大功能清单

| # | 功能模块 | 核心实现要点 |
| :-: | :--- | :--- |
| 1 | **二维码 / 短码轻量分享** | `PresetShareCodec`：自动剥离图片资产（背景降级纯色、清空贴图），用系统 `Compression` (`COMPRESSION_ZLIB`) + Base64URL 编码为 `FK1:<data>`（标准 26 键约 0.6–1.4 KB，直接适配二维码）；流式解压硬上限 256 KB；导入自动分配新 UUID。主 App 提供 `QRCodeUtility`（`CIQRCodeGenerator` + `CIDetector` 相册识码）+ 可选 `VisionKit` 实时扫码 + 粘贴短码导入。 |
| 2 | **多步宏按键** | `MacroStep`（`.insertText` / `.moveCursor` / `.deleteBackward` / `.enter`，上限 16 步）+ `KeyAction.macro([MacroStep])`；`MacroExecutor` 惰性读取剪贴板（最多 1 次，未含 `{{clipboard}}` 零读取）；`KeyboardViewController` 与 `LiveTestSession` 共用执行序列；`KeyInspectorPanel` 提供步骤编辑器与 4 个常用宏模板（代码块、括号居中、日期签、粘贴链接）。 |
| 3 | **全量离线备份恢复（`.freekeybackup`）** | 注册导出类型 `com.freekey.backup`（`.freekeybackup`）并接入 `onOpenURL`；`FullBackupCodec` 打包全量方案+图片、常用语、自定义短语及可选外部 Rime 词库包（总上限 60 MB，严格排除 `clipboard_history.json` 与 `heatmap/`）；支持 **合并恢复（默认，不覆盖）** 与 **先完整暂存校验再原子替换（全量覆盖）**，通过系统 Files / iCloud Drive / AirDrop 跨设备迁移。 |

#### 6.2 v1.4 任务切分（建议 5 个独立 Commit）
1. `Task 1`：`KeyboardCore` 新增 `MacroStep`/`MacroExecutor`/`PresetShareCodec`/`FullBackupCodec` + `V14SharingMacrosBackupTests`
2. `Task 2`：`InputEngine` & `FreeKeyExtension` 接入多步宏执行与前置组词提交
3. `Task 3`：`FreeKeyApp` 注册 `.freekeybackup` UTType、实现二维码分享/导入页、宏步骤编辑器与备份恢复页
4. `Task 4`：`FreeKeyTests/V14AppIntegrationTests.swift`（含真实二维码生成+识别闭环测试）与四套测试全量验证
5. `Task 5`：全分支审查 + Release arm64 `.ipa` 验包

---

### 7. 交付验收清单（QA Sign-Off）

每完成一个版本（v1.3 / v1.4）合入 `main` 前，必须逐项勾选：

- [ ] **测试全绿：** `KeyboardCoreTests`、`InputEngineTests`、`KeyboardRendererCoreTests`、`FreeKeyTests` 100% 通过（0 skip / 0 fail）。
- [ ] **旧数据兼容：** 使用 v1.2 导出的 `.kbpack` 在新版本成功导入，按键位置、配色与工具栏无错位。
- [ ] **无静默剪贴板读取：** 实测输入普通短语、非剪贴板宏、打开导入页时，不触发 iOS 系统剪贴板访问横幅。
- [ ] **扩展内存与流畅度：** 真机（或 Instruments Allocations）打开带毛玻璃 + 按键贴图的皮肤连续打字 1 分钟，键盘扩展常驻内存 ≤ 40 MB、无掉帧/崩溃。
- [ ] **视觉规范（iOS 26）：** 候选词栏、工具栏、表情/常用语/剪贴板/触控板浮层均无顶部/底部异常模糊渐变遮挡。
- [ ] **真机专项校验（v1.3）：** 4 向划动、长按多候选滑选、触控板跨行跳转、开启「完全访问」后扩展热力图回流到主 App 编辑器。
- [ ] **真机专项校验（v1.4）：** 相机扫码与相册识码导入 `FK1:` 方案、多步宏在备忘录/微信中光标精准定位、导出 `.freekeybackup` 至 iCloud Drive 并在另一设备（或清空重装后）完整恢复。
- [ ] **打包产物校验：** `DerivedData/FreeKey-unsigned.ipa` 可正常解压，主 App 与扩展均包含 `PrivacyInfo.xcprivacy`（`35F9.1`），`RimeData/` ≤ 8 MB，仅一份 `RimeDynamic.framework`。

---

<a id="part-2"></a>
# 第二部分：FreeKey v1.3 设计规格（极致画布与高级皮肤）

## FreeKey v1.3 Design Spec — 极致「千人千面」画布与高级皮肤

**Date:** 2026-12-19  
**Target Version:** FreeKey v1.3  
**Base Commit:** `main` (`d5aacf7`, FreeKey v1.2)  
**Platform Constraints:** iOS 26.0+, Swift 6.4.2, Xcode 27.2, zero GPL/LGPL, unsigned Release arm64 `.ipa` (no paid Apple Developer account), Keyboard Extension steady-state RAM ≤ 40 MB, `KeyboardPreset.schemaVersion == 1` backward-compatible.

---

### 1. Intent & Goals

FreeKey v1.0–v1.2 established the free-canvas editor, multi-schema Rime engine, and multimodal input efficiency. **v1.3** doubles down on FreeKey's core differentiator — **“千人千面”** — across gesture richness, visual craft, ergonomic editing, and tactile navigation:

1. **4-Way Swipe Keys & Long-Press Multi-Candidate Popup**: Every key supports up/down/left/right swipe actions with 4-corner sub-labels, plus an optional long-press candidate bubble (`longPressCandidates`) with slide-to-select.
2. **Irregular Key Shapes, SF Symbol Icon Keys & Status-Aware Accents**: Support `.roundedRect`, `.capsule`, and `.circle` keycap geometries; SF Symbol vector icons on any key; subtle visual accents reflecting active CN/EN mode and active canvas layer (`.main` / `.symbols` / `.numbers`).
3. **Advanced Skin Engine**: Frosted / Liquid Glass keycap materials & optional single-layer backdrop glass blur, 4 native system font families (System / Rounded / Serif / Monospaced — 0 bytes binary overhead), global & per-key keycap image textures (≤ 256 px, 2 MB bounded cache), and configurable key press animations (`.none` / `.scaleBounce` / `.glowPulse`).
4. **Full-Canvas Cursor Trackpad Mode**: Dedicated trackpad overlay (`KeyAction.toggleTrackpad`, toolbar item `.trackpad`) with exact horizontal character stepping and smart newline/line-width-aware vertical cursor jumps.
5. **Canvas Batch Align & Distribute**: Multi-select mode in `FreeCanvasEditorView` with 1-tap alignment (6 edges/centers), even distribution (horizontal/vertical), and size matching (equal width/height) backed by single-step Undo.
6. **Local Opt-In Touch-Offset Heatmap & One-Tap Ergonomic Micro-Adjustment**: Strictly privacy-preserving aggregate touch-offset stats (no text, no timestamps, no network, opt-in default OFF), visualized in the editor with collision-safe one-tap ergonomic key shifting.

#### Non-Goals / Anti-Goals
- No third-party font file bundling (avoids license ambiguity and `.ipa` bloat).
- No per-key `UIVisualEffectView` (40+ blur views would exceed Extension RAM/GPU budgets).
- No keystroke text logging, timing sequences, or telemetry networking in the heatmap.
- No breaking change to `KeyboardPreset.schemaVersion` (stays `1`).

---

### 2. Approaches Considered

| Decision Area | Chosen Approach | Rejected Alternatives & Why |
| :--- | :--- | :--- |
| **Frosted / Liquid Glass Keycaps** | Single optional `UIVisualEffectView` backdrop behind `canvasContainerView` + lightweight `CALayer` specular rim/gradient sheen on each `KeyCapLayerNode`. | Spawning a `UIVisualEffectView` per keycap (30–40 blur passes) blows Extension GPU/RAM budgets and causes frame drops during rapid roll-over typing. |
| **Vertical Trackpad Movement** | Pure-Swift `TrackpadLineNavigator` inspecting `documentContextBeforeInput` / `documentContextAfterInput` for real `\n` column alignment, falling back to CJK/Latin width-weighted line length estimation (~24 CJK / ~36 Latin chars) on wrapped lines. | Fixed `±25` offset breaks on short newline-delimited paragraphs; private UIKit SPIs violate App Store / sandbox boundaries. |
| **Heatmap Cross-Process Sync** | Opt-in `TouchHeatmapStore` writing debounced, quantized aggregate stats (`keyId`, `layerId`, `meanDx`, `meanDy`, `sampleCount`) atomically to an isolated `heatmap/<presetId>.json` inside the App Group (when Full Access allows), plus recording inside Main App's `LiveTestSession`. | Storing only in Extension private sandbox makes the Main App editor unable to read real typing data; storing inside `preset.json` would violate Extension read-only separation from user presets. |
| **Keycap Image Textures** | Downsample on import in `EditorViewModel` to ≤ 256 px and ≤ 256 KB; store alongside preset `assets/` so `.kbpack` and `PresetLibraryStore` work uniformly; decode via bounded 2 MB `NSCache` clipped to an inner `textureLayer`. | Full-resolution textures per key would trigger iOS Jetsam kills in the Keyboard Extension. |

---

### 3. Detailed Architecture & Data Model

All new fields MUST decode via `decodeIfPresent` with defaults preserving v1.2 behavior.

#### 3.1 `KeyboardCore` Models & Pure Engines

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

#### 3.2 `KeyboardRendererCore` & `KeyboardRenderer`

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

#### 3.3 `FreeKeyExtension`

- Wire `KeyAction.toggleTrackpad` -> `keyboardView.presentTrackpadOverlay()`.
- Wire `keyboardView.onMoveCursorVertical` -> calls `TrackpadLineNavigator.characterOffset(direction:beforeCursor:afterCursor:)` using `textDocumentProxy.documentContextBeforeInput ?? ""` and `documentContextAfterInput ?? ""`, then invokes `textDocumentProxy.adjustTextPosition(byCharacterOffset:)`.
- Wire `keyboardView.onTouchSample`: when `currentPreset.canvas.touchHeatmapEnabled` is true, buffer samples in memory (`TouchHeatmapRecorder`) and flush atomically to `AppGroup/heatmap/<presetId>.json` every 20 taps and in `viewWillDisappear` (silently skipping if App Group unavailable).

#### 3.4 `FreeKeyApp` (Main App Editor)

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

### 4. Verification Plan

- **Unit Tests**:
  - `KeyboardCoreTests` (`V13CoreModelsAndEnginesTests`): v1.2 JSON backward-compat decoding, 4-way swipe + `longPressCandidates` + `KeyShape` + `SkinSpec` sanitization & round-trip, `CanvasBatchLayoutEngine` (all 6 alignments, H/V distribute, equal W/H, clamping), `TrackpadLineNavigator` (newline column preservation + CJK/Latin wrapped line estimation), `TouchHeatmapStore` (atomic merge/reset, NaN/Inf clamping), `ErgonomicLayoutOptimizer` (threshold filtering, max shift cap, overlap prevention).
  - `KeyboardRendererCoreTests` (`V13RendererTouchAndTrackpadTests`): 4-way swipe disambiguation, backspace swipe priority, long-press candidate drag selection & commit, `TrackpadGestureCalculator` horizontal/vertical accumulation.
  - `FreeKeyTests` (`V13EditorAndExtensionTests`): `EditorViewModel` multi-select align/distribute + Undo, texture asset persistence collection, ergonomic adjustment + Undo, `FreeCanvasKeyboardView` Trackpad overlay & `LongPressCandidatePopupView` & heatmap sample emission.
- **Build & Artifact Verification**:
  - All 4 test suites passing (`KeyboardCore`, `InputEngine`, `KeyboardRendererCore`, `FreeKeyTests`).
  - Unsigned Release arm64 build + `.ipa` packaging + bundle verification (privacy manifests, single `RimeDynamic.framework`, `RimeData` ≤ 8 MB, no temp bloat).

---

<a id="part-3"></a>
# 第三部分：FreeKey v1.3 详细 TDD 实施计划

## FreeKey v1.3 — Canvas Studio & Pro Skin Engine Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task in an isolated worktree (`.worktrees/freekey-v1-3`, branch `feat/freekey-v1-3`). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver FreeKey v1.3 ("极致千人千面画布与高级皮肤"): 4-way swipe keys + long-press multi-candidate bubble, irregular key shapes + SF Symbol icons + CN/EN & per-layer status colors, advanced skin engine (glass materials, 4 system font families, keycap image textures, press animations), full-canvas cursor trackpad mode, canvas multi-select batch align/distribute, and strictly local opt-in touch-offset heatmap with one-tap ergonomic micro-adjustment.

**Architecture:** Extend `KeyboardCore` models strictly backward-compatibly (`schemaVersion == 1`, all new fields via `decodeIfPresent`), keep all layout/navigation/ergonomic math in pure Swift (`CanvasBatchLayoutEngine`, `TrackpadLineNavigator`, `TouchHeatmapStore`, `ErgonomicLayoutOptimizer`, `TrackpadGestureCalculator`), render shapes/textures/glass/animations using lightweight `CALayer` sublayers (single shared backdrop blur view — zero per-key `UIVisualEffectView`), and wire both `FreeKeyExtension` and `FreeKeyApp`'s WYSIWYG editor to the shared renderer.

**Tech Stack:** Swift 6.4.2, UIKit (`CALayer`, `UIVisualEffectView`, `ImageIO`), SwiftUI, Xcode 27.2, iOS 26.0+, XCTest (`KeyboardCoreTests`, `InputEngineTests`, `KeyboardRendererCoreTests`, `FreeKeyTests`).

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-3-canvas-studio-skin-design.md`

---

### Global Constraints

- **Deployment Floor:** iOS 26.0+, Swift 6.4.2, Apple Silicon macOS, Xcode 27.2.
- **Offline Build Flags (Mandatory):** Always pass `--disable-automatic-resolution` to `swift test` and `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` to `xcodebuild`.
- **No Paid Apple Developer Account:** Unsigned Release arm64 build (`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`) packaged as `DerivedData/FreeKey-unsigned.ipa`.
- **Zero GPL/LGPL:** No new external dependencies; fonts use native `UIFontDescriptor.SystemDesign`.
- **Backward Compatibility:** `KeyboardPreset.schemaVersion` MUST stay `1`. Every new field MUST use `decodeIfPresent` with a default matching v1.2 behavior.
- **Extension RAM ≤ 40 MB:** Never create per-key `UIVisualEffectView`s. Keycap textures downsampled to ≤ 256 px and ≤ 256 KB, cached in a 2 MB / 16-entry `NSCache` purged on `handleMemoryWarning()`.
- **Privacy & Sandbox:** `CanvasConfig.touchHeatmapEnabled` defaults to `false`. `TouchHeatmapStore` NEVER stores typed characters, word sequences, or timestamps; writes atomically only to isolated `AppGroup/heatmap/<presetId>.json`. Never silently read `UIPasteboard.general`.
- **iOS 26 Visual Rule:** Every `UIScrollView` in `FreeKeyExtension` / `KeyboardRenderer` MUST call `disableScrollEdgeEffects(on:)`.
- **Xcode File Discovery:** `FreeKey.xcodeproj` uses `PBXFileSystemSynchronizedRootGroup`; new `.swift` files under `FreeKeyApp/`, `FreeKeyExtension/`, and `FreeKeyTests/` are auto-discovered without editing `.pbxproj`.

### Review Focus

1. **v1.2 Preset Backward Compatibility & Asset Path Safety:** Decoding a v1.2 `preset.json` lacking all v1.3 fields MUST succeed with exact v1.2 defaults (`keyShape == .roundedRect`, `keySurfaceMaterial == .solid`, `fontFamily == .system`, `pressAnimation == .none`, `touchHeatmapEnabled == false`); malicious `textureAssetName` values like `"../secret.png"` MUST be stripped to `nil` by `sanitized()` (pinned in Task 1).
2. **Backspace Swipe vs. 4-Way Swipe & Long-Press Candidate Precedence:** A backspace key with `swipeLeftAction` MUST still prioritize its dedicated word-delete/undo swipe; a key with both `longPressCandidates` and `longPressAction` MUST open the candidate bubble and commit the selected item on finger lift without double-firing `primaryAction` or `longPressAction` (pinned in Task 2).
3. **Trackpad Vertical Jump on Mixed Newlines & Wrapped CJK/Latin:** `TrackpadLineNavigator` MUST align to the same column on `\n`-delimited lines, clamp cleanly when the target line is shorter or at document boundaries (returning `0`), and never crash on multi-scalar Emoji/CJK grapheme clusters (pinned in Task 1).
4. **Ergonomic Micro-Adjustment Overlap & NaN/Inf Safety:** `TouchHeatmapStore` MUST reject NaN/Inf offsets and clamp samples to `[-0.75, 0.75]`; `ErgonomicLayoutOptimizer` MUST ignore keys with `< 5` samples or `< 0.08` bias, cap per-click movement to `±0.025`, and never introduce new overlaps with neighbor keys (pinned in Task 1).
5. **Keycap Texture Persistence & Multi-Select Single-Step Undo:** `EditorViewModel.assetsToPersist()` and `PresetGalleryStore.collectReferencedAssets(for:)` MUST collect global + per-key `textureAssetName` alongside background images so `.kbpack` export/import never drops textures; batch align/distribute and ergonomic adjustment MUST each push exactly one Undo snapshot (pinned in Task 4).

---

### File Map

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

#### Task 1: `KeyboardCore` v1.3 Models & Pure Engines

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

#### Task 2: `KeyboardRendererCore` & `KeyboardRenderer` (Gestures, Visuals, Overlays)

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

#### Task 3: `FreeKeyExtension` Wiring (Trackpad & Opt-In Heatmap)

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

#### Task 4: `FreeKeyApp` Canvas Studio, Advanced Skin UI, & Integration Tests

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

#### Task 5: Whole-Branch Audit, Release arm64 `.ipa` & Sign-Off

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

---

<a id="part-4"></a>
# 第四部分：FreeKey v1.4 设计规格（生态分享、宏与全量离线备份）

## FreeKey v1.4 Design Spec — 生态分享、宏与全量离线备份

**Date:** 2026-12-19  
**Target Version:** FreeKey v1.4 (builds on top of FreeKey v1.3)  
**Platform Constraints:** iOS 26.0+, Swift 6.4.2, Xcode 27.2, zero GPL/LGPL, no paid Apple Developer account (zero CloudKit dependency), unsigned Release arm64 `.ipa`, Keyboard Extension steady-state RAM ≤ 40 MB, `KeyboardPreset.schemaVersion == 1` backward-compatible.

---

### 1. Intent & Goals

FreeKey v1.3 completes the visual and ergonomic canvas studio. **v1.4** turns FreeKey into a portable, shareable power-user ecosystem without requiring a backend server or a paid Apple Developer account:

1. **QR Code & Short Clipboard Code Preset Sharing (`PresetShareCodec`)**: Share any keyboard layout + color/typography/skin configuration in one tap as a compact `FK1:<base64url>` clipboard string or scannable QR code (automatically stripping heavy image assets so payloads fit cleanly in QR codes); import via paste, photo QR decode, or optional live camera scan.
2. **Multi-Step Macro Keys (`KeyAction.macro([MacroStep])`)**: Bind any key (or 4-way swipe / long press) to an ordered sequence of text insertion (with lazy `TemplateExpander` variables), backward deletions, cursor moves, and newlines — e.g., one-tap Markdown link `[]({{clipboard}})` with cursor placed inside `[]`, or fenced code blocks ` ```\n\n``` ` with cursor centered on the middle line.
3. **Full Offline Backup & Restore (`.freekeybackup`)**: Export the entire FreeKey workspace (all presets + image assets, snippets, custom phrases, and optionally compiled external Rime dictionary packs) into one validated ZIP archive shareable via iOS Files / iCloud Drive / AirDrop; restore in either non-destructive **Merge** mode or staged atomic **Replace All** mode.

#### Non-Goals / Anti-Goals
- No CloudKit / iCloud private database (incompatible with free sideloaded builds).
- No server-hosted sharing links or telemetry.
- Never include private transient `clipboard_history.json` or device-specific `heatmap/` in `.freekeybackup`.
- Never allow macros to trigger silent `UIPasteboard.general` reads when `{{clipboard}}` is not present.
- Never allow a corrupt `.freekeybackup` archive to partially overwrite or destroy existing user data.

---

### 2. Approaches Considered

| Decision Area | Chosen Approach | Rejected Alternatives & Why |
| :--- | :--- | :--- |
| **Share Code Compression** | Native Apple `Compression` framework (`COMPRESSION_ZLIB`) + Base64URL (`FK1:` prefix) over JSON with image assets stripped to `.solid(fallbackHex)` and `textureAssetName = nil`. | Adding a third-party compression library adds unnecessary supply-chain surface; raw JSON exceeds QR code capacity (~2.9 KB binary limit). |
| **QR Scanning Without Fragile Permissions** | Dual-path import: (1) Always-available **Paste Share Code** + **Decode QR from Photos** (`CIDetectorTypeQRCode`, zero camera permission); (2) Optional **Live Camera Scan** (`VisionKit.DataScannerViewController` when supported & authorized, with `NSCameraUsageDescription`). | Camera-only import breaks on Simulator, iPads without permission, or screenshots received in WeChat/Telegram. |
| **Macro Execution Architecture** | Pure-Swift `MacroExecutor` returning an ordered `[MacroOperation]` list + `missingClipboardForTemplate: Bool` flag, executed identically by `KeyboardViewController` (`UITextDocumentProxy`) and `LiveTestSession` (`testText`). | Putting macro loops directly inside UIKit controllers would duplicate logic and make cursor-movement edge cases untestable in unit tests. |
| **Atomic Full Backup Restore** | Extract & validate 100% of `.freekeybackup` into a temporary staging directory first (`UInt64` size limits, path traversal + symlink checks, JSON decode validation), then apply Merge or atomic directory swap for Replace All. | Extracting directly into App Group risks half-restored state or data loss if the archive fails mid-stream. |

---

### 3. Detailed Architecture & Data Model

#### 3.1 `PresetShareCodec` (QR & Short Code Sharing)

- **Location:** `Packages/KeyboardCore/Sources/KeyboardCore/Storage/PresetShareCodec.swift`
- **Format:** `FK1:` + Base64URL (RFC 4648 §5, `-` / `_`, no `=` padding) of zlib-compressed UTF-8 JSON for a lightweight `ShareablePresetPayload` (`version: 1`, `preset: KeyboardPreset`).
- **Asset Stripping (`strippingHeavyAssets(from:)`)**:
  - Converts `.image(_, _, _, _)` background on both `light` and `dark` palettes to `.solid(palette.candidateBarStyle.backgroundColor)`.
  - Sets `keyStyle.textureAssetName = nil`, `specialKeyStyle.textureAssetName = nil`, and every key's `styleOverride?.textureAssetName = nil`.
  - Strips `preset.updatedAt` to epoch or preserves minimal metadata; generates a **fresh `UUID()`** upon decoding so importing never collides with or overwrites an existing preset!
- **Size & Safety Limits**:
  - Max encoded share code length accepted on decode: `32_768` characters.
  - Max decompressed JSON payload: `256 * 1024` bytes (`256 KB`) — strictly checked during streaming zlib decompression to defeat zip-bombs.
  - QR code recommendation threshold: `PresetShareCodec.maxRecommendedQRBytes = 2_200` (UI warns "方案按键较多，二维码密度偏高，建议改用「复制分享码」或导出 `.kbpack`" if exceeded, while still allowing clipboard code copy).
- **QR Rendering & Decoding (Main App)**:
  - `QRCodeUtility.swift` in `FreeKeyApp/Utilities/`:
    - `generateQRImage(from string: String, scale: CGFloat = 10) -> UIImage?` via `CIFilter.qrCodeGenerator()` (`correctionLevel = "M"` or `"L"` when > 1,200 bytes) with nearest-neighbor scaling.
    - `decodeQRCode(from imageData: Data) -> String?` via `CIDetector(ofType: CIDetectorTypeQRCode)`.
  - `SharePresetSheet.swift` & `ImportPresetSheet.swift` in `FreeKeyApp/Views/`:
    - Share sheet: displays crisp QR card, byte/compatibility badge, "复制短码", "保存/分享二维码图片", and "导出完整 .kbpack（含图片）".
    - Import sheet: 3 tabs/actions — 粘贴 `FK1:` 分享码、从相册识别二维码、相机扫码（`VisionKit` `DataScannerViewController` when `DataScannerViewController.isSupported && isAvailable`, gracefully hidden/disabled on Simulator).

#### 3.2 Multi-Step Macro Keys (`KeyAction.macro` & `MacroExecutor`)

- **Models (`CanvasKeySpec.swift`)**:
  - ```swift
    public enum MacroStep: Codable, Hashable, Sendable {
        case insertText(String)
        case moveCursor(Int)
        case deleteBackward(Int)
        case enter
    }
    ```
  - Add `case macro([MacroStep])` to `KeyAction`.
  - Sanitization rules (in `CanvasKeySpec.sanitized()` / `MacroStep.sanitizedSteps(_:)`):
    - Cap step count at `16`.
    - Clamp `.moveCursor(n)` to `-200...200` (drop `0`).
    - Clamp `.deleteBackward(n)` to `1...50`.
    - Cap individual `.insertText` to `1_000` chars and cumulative macro text to `4_000` chars.
- **Execution (`MacroExecutor.swift` in `KeyboardCore/InputUtilities/`)**:
  - ```swift
    public enum MacroOperation: Equatable, Sendable {
        case insertText(String)
        case deleteBackward(Int)
        case moveCursor(Int)
    }

    public struct MacroExecutionPlan: Equatable, Sendable {
        public var operations: [MacroOperation]
        public var missingClipboardForTemplate: Bool
    }
    ```
  - Lazily evaluates `clipboardTextProvider` **at most once** per macro execution, and **ONLY** if at least one `.insertText` step contains `{{clipboard}}`!
  - Expands `TemplateExpander.expand(...)` for each `.insertText` step; maps `.enter` to `.insertText("\n")`.
- **Host & Extension Integration**:
  - If active composition exists before executing `.macro`, `InputCoordinator` commits top candidate / clears preedit first, then returns or lets controller run `MacroExecutor.buildPlan(steps:...)`.
  - `KeyboardViewController` clears `swipeDeleteUndoStack`, runs each `MacroOperation` sequentially against `textDocumentProxy` (`insertText`, `deleteBackward` loop, `adjustTextPosition(byCharacterOffset:)`), and shows transient banner `"需开启完全访问才能使用 {{clipboard}} 模板"` if `missingClipboardForTemplate == true`.
  - `LiveTestSession` in `FreeCanvasEditorView` runs the exact same `MacroOperation` sequence against `testText` & cursor index so users can test macros directly in the editor.
  - `KeyInspectorPanel` adds `"多步宏"` to `KeyActionKind` with step list editor (add/delete/reorder steps) + starter macro presets (`Markdown 链接`, `代码块`, `日期签名`, `括号居中`).

#### 3.3 Full Offline Backup & Restore (`FullBackupCodec` & `.freekeybackup`)

- **Location:** `Packages/KeyboardCore/Sources/KeyboardCore/Storage/FullBackupCodec.swift`
- **UTType (`FreeKeyApp/Info.plist`)**:
  - Exported UTType `com.freekey.backup`, extension `.freekeybackup`, conforms to `public.data` & `public.zip-archive`, registered in `CFBundleDocumentTypes` so tapping a `.freekeybackup` file in iOS Files / iCloud Drive / AirDrop opens FreeKey directly into the Restore confirmation sheet.
- **Archive Layout**:
  ```text
  backup_manifest.json          # BackupManifest (backupVersion: 1, createdAt, appVersion, counts)
  library_index.json            # PresetLibraryIndex
  presets/<uuid>/preset.json    # KeyboardPreset (schemaVersion == 1)
  presets/<uuid>/assets/<name>  # Background & keycap texture images (≤ 1 MB each)
  snippets.json                 # [SnippetItem]
  custom_phrases.json           # [CustomPhrase]
  rime_packs_index.json         # RimePackIndex (optional if includeRimePacks == false)
  rime_packs/<uuid>/<files>     # Compiled external Rime pack files (optional, ≤ 30 MB per pack)
  ```
- **Security & Size Caps (UInt64-safe, ZIP64-safe)**:
  - Reject absolute paths, `..`, `\`, `\0`, and symlinks (`entry.type == .symlink`) BEFORE extracting any bytes.
  - Total uncompressed archive cap: `60 * 1024 * 1024` bytes (`60 MB`, tracked in `UInt64` with overflow check).
  - Per-preset image asset cap: `1 * 1024 * 1024` bytes (`1 MB`).
  - Per-Rime pack directory cap: `30 * 1024 * 1024` bytes (`30 MB`).
  - Explicitly NEVER exports or imports `clipboard_history.json` or `heatmap/`.
- **Restore Modes**:
  - `.merge` (default):
    - Presets: imports presets whose `id` is absent; if an `id` already exists with different content, imports under a new `UUID()` with suffix `"（恢复）"` (never overwrites user's current edits).
    - Snippets: appends items whose `(title, content)` pair doesn't already exist.
    - Custom Phrases: appends items whose `(code, text)` pair doesn't already exist.
    - External Rime Packs: copies missing pack directories and registers them in `RimePackStore`; skips existing pack IDs.
  - `.replaceAll` (explicit destructive confirmation dialog required):
    - Extracts and validates the ENTIRE backup into a temp staging directory first.
    - Only after 100% validation succeeds: atomically replaces presets, snippets, custom phrases, and (if present in backup) external Rime packs, then bumps `library_index.applySequence` so the Keyboard Extension picks up the restored state on next appearance.
- **UI (`BackupRestoreView.swift` in `FreeKeyApp/Views/`)**:
  - Accessible from `GalleryView` toolbar ("备份与恢复").
  - Shows current workspace summary (N presets, M snippets, K custom phrases, R external Rime packs + total disk size), toggle "包含外部 Rime 词库包", "导出 `.freekeybackup`（存至文件 / iCloud 云盘）", and "从 `.freekeybackup` 恢复" with preview of `BackupManifest` counts and Merge vs. Replace All selector.

---

### 4. Verification Plan

- **Unit Tests (`KeyboardCoreTests/V14SharingMacrosBackupTests.swift`)**:
  - `PresetShareCodec`: round-trip encode/decode, asset stripping, fresh UUID assignment, zip-bomb (>256 KB decompressed) rejection, corrupt/wrong-prefix rejection, typical 26-key preset compressed size < 2,200 bytes.
  - `MacroExecutor`: multi-step insert + cursor move + delete + enter sequence, lazy `clipboardTextProvider` call count (`0` when no `{{clipboard}}`, `1` when referenced twice in same macro), step cap (16) and clamping sanitization.
  - `FullBackupCodec`: full export + `.merge` restore (dedup + non-destructive copy on ID conflict) + `.replaceAll` restore (full state match), `includeRimePacks: false` export, symlink / path-traversal / corrupt archive rejection leaving destination untouched, exclusion of `heatmap/` and `clipboard_history.json`.
- **Integration Tests (`FreeKeyTests/V14AppIntegrationTests.swift`)**:
  - `QRCodeUtility`: generate QR from a real `StarterTemplates.standard26Key()` `FK1:` share code and decode it back via `CIDetector` to the exact same share code!
  - `PresetGalleryStore`: share code import creates new preset, full backup export & merge/replace restore reloads all view models cleanly.
  - `ExtensionIntegrationTests`: macro key execution (`[`, `]`, `({{clipboard}})`, `moveCursor`) executes exact sequence against mock proxy and triggers zero pasteboard reads for non-clipboard macros.

---

<a id="part-5"></a>
# 第五部分：FreeKey v1.4 详细 TDD 实施计划

## FreeKey v1.4 — Ecosystem Sharing, Macros & Offline Backup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task in an isolated worktree (`.worktrees/freekey-v1-4`, branch `feat/freekey-v1-4`) **after v1.3 has been merged to `main`**. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver FreeKey v1.4 ("生态分享、宏与全量离线备份"): zlib-compressed `FK1:` QR/clipboard preset sharing (`PresetShareCodec`), multi-step macro keys (`KeyAction.macro([MacroStep])` + `MacroExecutor`), and full offline `.freekeybackup` export/restore (`FullBackupCodec`) compatible with iOS Files / iCloud Drive without CloudKit or a paid Apple Developer account.

**Architecture:** Place all codecs and macro planning in pure Swift inside `KeyboardCore` (`PresetShareCodec`, `MacroExecutor`, `FullBackupCodec`) with zero new third-party dependencies (reusing Apple `Compression` + `ZIPFoundation` `0.9.21`); wire `MacroExecutor` into `InputCoordinator`, `KeyboardViewController`, and `LiveTestSession`; expose QR/code sharing (`CoreImage` + `VisionKit`), Macro Step Editor, and Backup/Restore sheets in `FreeKeyApp`.

**Tech Stack:** Swift 6.4.2, `Compression` (`COMPRESSION_ZLIB`), `ZIPFoundation` `0.9.21`, `CoreImage` (`CIQRCodeGenerator`, `CIDetectorTypeQRCode`), `VisionKit` (`DataScannerViewController`), SwiftUI (`.fileExporter` / `.fileImporter`), Xcode 27.2, iOS 26.0+.

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-4-sharing-macros-backup-design.md`

---

### Global Constraints

- **Prerequisite:** FreeKey v1.3 MUST be merged into `main` before branching `feat/freekey-v1-4` (so `PresetShareCodec` strips v1.3 `textureAssetName` and `FullBackupCodec` preserves v1.3 keycap textures).
- **Deployment Floor:** iOS 26.0+, Swift 6.4.2, Apple Silicon macOS, Xcode 27.2.
- **Offline Build Flags (Mandatory):** `--disable-automatic-resolution` for `swift test`; `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` for `xcodebuild`.
- **No Paid Apple Developer Account / Zero CloudKit:** All backup & sharing flows work 100% offline via clipboard, Photos, QR, AirDrop, and Files / iCloud Drive document pickers.
- **Zero GPL/LGPL:** No new external dependencies.
- **Backward Compatibility:** `KeyboardPreset.schemaVersion` MUST stay `1`.
- **Zero Silent Pasteboard Reads:** `MacroExecutor` MUST NOT call `clipboardTextProvider` unless at least one `.insertText` step contains `{{clipboard}}`, and calls it at most once per macro execution.
- **ZIP64 & Path Safety:** All byte counters in `FullBackupCodec` MUST use `UInt64` with overflow checks; reject symlinks, `..`, leading `/`, `\`, and `\0` BEFORE extracting any entry; validate 100% of a backup in a temporary staging directory before mutating live App Group stores.
- **Privacy Exclusion:** `.freekeybackup` MUST NEVER include `clipboard_history.json` or `heatmap/`.

### Review Focus

1. **Zlib Zip-Bomb Protection in `PresetShareCodec`:** A malicious tiny `FK1:` string decompressing to > 256 KB MUST fail immediately during streaming decompression (`ShareCodeError.payloadTooLarge`) without allocating unbounded RAM (pinned in Task 1).
2. **Macro Lazy Clipboard Read & Step Clamping:** A macro with 3 `.insertText` steps referencing `{{clipboard}}` twice MUST invoke `clipboardTextProvider` exactly once; a macro without `{{clipboard}}` MUST invoke it `0` times; > 16 steps or `moveCursor(9999)` MUST be sanitized safely (pinned in Task 1 & Task 2).
3. **Destructive Restore Failure Isolation:** Calling `FullBackupCodec.restore(..., mode: .replaceAll)` with a corrupt or partially truncated `.freekeybackup` archive MUST throw and leave every existing preset, snippet, custom phrase, and Rime pack intact (pinned in Task 1).
4. **QR Code Round-Trip Density:** Encoding `StarterTemplates.standard26Key()` via `PresetShareCodec` -> `QRCodeUtility.generateQRImage` -> `QRCodeUtility.decodeQRCode` MUST round-trip identically on iOS Simulator (pinned in Task 4).
5. **`.freekeybackup` Document Open Routing (`onOpenURL`):** Tapping a `.freekeybackup` file in Files MUST open the Restore confirmation sheet with manifest summary instead of silently overwriting data or failing in `importKBPack` (pinned in Task 4).

---

### File Map

| Layer | Action | Path | Responsibility |
| :--- | :--- | :--- | :--- |
| `KeyboardCore` | Modify | `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift` | Add `MacroStep`, `KeyAction.macro([MacroStep])`, and macro step sanitization |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/MacroExecutor.swift` | Pure macro planner producing `[MacroOperation]` with lazy single clipboard expansion |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/Storage/PresetShareCodec.swift` | Zlib + Base64URL `FK1:` codec with asset stripping and 256 KB streaming decompression cap |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Sources/KeyboardCore/Storage/FullBackupCodec.swift` | Safe `.freekeybackup` ZIP exporter/inspector/restorer (`.merge` & staged atomic `.replaceAll`) |
| `KeyboardCore` | Create | `Packages/KeyboardCore/Tests/KeyboardCoreTests/V14SharingMacrosBackupTests.swift` | Unit suite for `PresetShareCodec`, `MacroExecutor`, and `FullBackupCodec` |
| `InputEngine` | Modify | `Packages/InputEngine/Sources/InputEngine/InputCoordinator.swift` | Handle `KeyAction.macro` (commit active preedit cleanly before macro runs) |
| `FreeKeyExtension` | Modify | `FreeKeyExtension/KeyboardViewController.swift` | Execute `KeyAction.macro` via `MacroExecutor` against `textDocumentProxy` |
| `FreeKeyApp` | Modify | `FreeKeyApp/Info.plist` | Export UTType `com.freekey.backup` (`.freekeybackup`), add `CFBundleDocumentTypes` entry and `NSCameraUsageDescription` |
| `FreeKeyApp` | Modify | `FreeKeyApp/FreeKeyApp.swift` | Route `.kbpack` vs `.freekeybackup` in `.onOpenURL` |
| `FreeKeyApp` | Create | `FreeKeyApp/Utilities/QRCodeUtility.swift` | `CoreImage` QR generation + `CIDetector` photo QR decoding |
| `FreeKeyApp` | Create | `FreeKeyApp/Views/SharePresetSheet.swift` | QR card, short-code copy, QR image export, `.kbpack` fallback |
| `FreeKeyApp` | Create | `FreeKeyApp/Views/ImportPresetSheet.swift` | Paste `FK1:` code, decode QR from Photos, optional `VisionKit` live camera scan |
| `FreeKeyApp` | Create | `FreeKeyApp/Views/BackupRestoreView.swift` | Workspace inventory, `.freekeybackup` Files/iCloud Drive export & Merge/Replace restore UI |
| `FreeKeyApp` | Modify | `FreeKeyApp/AppState/PresetGalleryStore.swift` | Add `UTType.freeKeyBackup`, share-code import/export helpers, and full backup/restore orchestration |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/GalleryView.swift` | Add Share QR/Code action on preset cards, Import Code/QR menu item, and Backup & Restore toolbar entry |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift` | Add `"多步宏"` action kind with step editor and quick starter macro chips |
| `FreeKeyApp` | Modify | `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift` | Execute `KeyAction.macro` inside `LiveTestSession` |
| `FreeKeyTests` | Create | `FreeKeyTests/V14AppIntegrationTests.swift` | QR round-trip, share-code import, full backup merge/replace, and macro extension proxy tests |

---

#### Task 1: `KeyboardCore` — `MacroStep`, `MacroExecutor`, `PresetShareCodec`, & `FullBackupCodec`

**Files:**
- Modify: `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/InputUtilities/MacroExecutor.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/PresetShareCodec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/FullBackupCodec.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/V14SharingMacrosBackupTests.swift`

**Interfaces:**
- Produces:
  - `MacroStep` (`.insertText(String)`, `.moveCursor(Int)`, `.deleteBackward(Int)`, `.enter`) + `KeyAction.macro([MacroStep])`
  - `MacroExecutor.buildPlan(steps: [MacroStep], now: Date = Date(), clipboardTextProvider: (() -> String?)?) -> MacroExecutionPlan`
  - `PresetShareCodec`:
    - `static let prefix = "FK1:"`
    - `static let maxRecommendedQRBytes = 2_200`
    - `static func encode(_ preset: KeyboardPreset) throws -> String`
    - `static func decode(_ shareCode: String) throws -> KeyboardPreset`
    - `enum ShareCodeError: Error, Equatable, Sendable { case invalidPrefix, invalidBase64, decompressionFailed, payloadTooLarge, unsupportedVersion, corruptPayload }`
  - `FullBackupCodec`:
    - `public enum RestoreMode: String, Sendable { case merge, replaceAll }`
    - `public struct BackupManifest: Codable, Equatable, Sendable` (`backupVersion`, `appVersion`, `createdAt`, `presetCount`, `snippetCount`, `customPhraseCount`, `rimePackCount`, `includesRimePacks`)
    - `public struct RestoreSummary: Equatable, Sendable` (`importedPresets`, `importedSnippets`, `importedCustomPhrases`, `importedRimePacks`)
    - `static func exportBackup(rootDirectory: URL, includeRimePacks: Bool, appVersion: String, to destinationURL: URL) throws -> BackupManifest`
    - `static func inspectBackup(at sourceURL: URL) throws -> BackupManifest`
    - `static func restoreBackup(from sourceURL: URL, to rootDirectory: URL, mode: RestoreMode) throws -> RestoreSummary`

- [ ] **Step 1: Write failing tests in `V14SharingMacrosBackupTests.swift`**
  Cover:
  - `testPresetShareCodecRoundTripStripsHeavyAssetsAndAssignsNewID`: preset with `.image` background + `textureAssetName` encodes to `FK1:...` (< 2,200 chars for `StarterTemplates.standard26Key()`), decodes to fresh `UUID` with `.solid` background and `nil` textures, preserving all key frames/labels/colors.
  - `testPresetShareCodecRejectsZipBombAndInvalidInputs`: synthetic zlib payload decompressing to 300 KB throws `.payloadTooLarge`; bad prefix throws `.invalidPrefix`; corrupted base64 throws `.invalidBase64`.
  - `testMacroExecutorLazyClipboardAndStepSanitization`:
    - `[.insertText("[]("), .insertText("{{clipboard}})"), .insertText("{{clipboard}}"), .moveCursor(-3)]` invokes `clipboardTextProvider` exactly **1** time.
    - `[.insertText("hello {{date}}"), .enter]` invokes `clipboardTextProvider` **0** times.
    - 25-step macro truncates to 16 steps; `moveCursor(999)` clamps to `200`; `deleteBackward(99)` clamps to `50`.
  - `testFullBackupExportMergeReplaceAndFailureIsolation`:
    - Seed temp root with 2 presets (one with image asset), 2 snippets, 2 custom phrases, 1 mock Rime pack directory, plus a decoy `heatmap/` and `clipboard_history.json`.
    - Export `.freekeybackup`; verify `inspectBackup` counts match and archive contains ZERO `heatmap/` or `clipboard_history.json` entries.
    - Restore with `.merge` into target containing 1 colliding preset ID -> existing preset untouched, restored copy created with new ID + `"（恢复）"`, snippets/phrases deduplicated.
    - Restore with `.replaceAll` into target -> exact workspace match.
    - Restore corrupted/path-traversal archive with `.replaceAll` -> throws error AND existing target files remain 100% untouched.

- [ ] **Step 2: Run tests to verify RED**
  Run: `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution --filter V14SharingMacrosBackupTests`
  Expected: FAIL.

- [ ] **Step 3: Implement `MacroStep`, `MacroExecutor`, `PresetShareCodec`, and `FullBackupCodec`**
  - In `PresetShareCodec`: use Apple `Compression` (`compression_stream_init` / `compression_stream_process` with `COMPRESSION_ZLIB`) in a chunked loop enforcing `maxDecompressedBytes = 256 * 1024` BEFORE growing output buffer past the cap.
  - In `FullBackupCodec`:
    - Validate every ZIP entry path & reject `.symlink` before extraction.
    - Track `cumulativeBytes: UInt64` with `addingReportingOverflow` against `maxBackupBytes: UInt64 = 60 * 1024 * 1024`, `maxAssetBytes: UInt64 = 1 * 1024 * 1024`, `maxRimePackBytes: UInt64 = 30 * 1024 * 1024`.
    - Stage and validate all decoded JSON (`BackupManifest`, `PresetLibraryIndex`, every `KeyboardPreset` with `schemaVersion == 1`, `snippets`, `custom_phrases`, optional `rime_packs_index`) in a temporary directory before modifying `rootDirectory`.
    - In `.replaceAll`, bump `applySequence` so Extension detects the restored workspace.

- [ ] **Step 4: Run `KeyboardCoreTests` to verify GREEN**
  Run: `swift test --package-path Packages/KeyboardCore --disable-automatic-resolution`
  Expected: PASS.

- [ ] **Step 5: Commit**
  ```bash
  git add Packages/KeyboardCore
  git commit -m "feat(core): add v1.4 PresetShareCodec, MacroExecutor, and FullBackupCodec"
  ```

---

#### Task 2: `InputEngine` & `FreeKeyExtension` — Macro Key Execution

**Files:**
- Modify: `Packages/InputEngine/Sources/InputEngine/InputCoordinator.swift`
- Modify: `FreeKeyExtension/KeyboardViewController.swift`

**Interfaces:**
- Consumes: `KeyAction.macro([MacroStep])`, `MacroExecutor.buildPlan(...)`.
- Produces: Seamless macro execution in both `InputCoordinator` (composition flush) and `KeyboardViewController` (proxy execution + banner on missing clipboard permission).

- [ ] **Step 1: Handle `.macro` in `InputCoordinator.swift`**
  - When `handle(.macro(_))` is called while composing (`!currentPreedit.isEmpty` or `calculatorBuffer != nil`), commit top candidate (or clear calculator buffer) and return the resulting `CoordinatorOutput` so preedit flushes cleanly before macro operations run. When idle, return `stateOutput()`.

- [ ] **Step 2: Wire `.macro(steps)` in `KeyboardViewController.swift`**
  - In `handleKeyAction(_:)`:
    1. If `coordinator.hasActiveComposition`, pass `.macro(steps)` to `coordinator` and `applyCoordinatorOutput(_:)` first to commit active composition.
    2. Clear `swipeDeleteUndoStack`.
    3. Build plan via `MacroExecutor.buildPlan(steps: steps, clipboardTextProvider: { [weak self] in guard let self, self.hasFullAccess else { return nil }; return UIPasteboard.general.string })`.
    4. Execute each `MacroOperation` sequentially on `textDocumentProxy`:
       - `.insertText(text)`: `textDocumentProxy.insertText(text)`
       - `.deleteBackward(count)`: loop `count` times calling `textDocumentProxy.deleteBackward()`
       - `.moveCursor(offset)`: `textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)`
    5. If `plan.missingClipboardForTemplate`, call `keyboardView.showTransientBanner("需开启完全访问才能使用 {{clipboard}} 模板")`.

- [ ] **Step 3: Run `InputEngineTests` and build Simulator targets**
  Run:
  ```bash
  swift test --package-path Packages/InputEngine --disable-automatic-resolution
  ```
  Expected: PASS.

- [ ] **Step 4: Commit**
  ```bash
  git add Packages/InputEngine FreeKeyExtension/KeyboardViewController.swift
  git commit -m "feat(extension): execute v1.4 multi-step macro keys with lazy clipboard expansion"
  ```

---

#### Task 3: `FreeKeyApp` — QR/Short-Code Sharing, Macro Editor, & Backup/Restore UI

**Files:**
- Modify: `FreeKeyApp/Info.plist`
- Modify: `FreeKeyApp/FreeKeyApp.swift`
- Create: `FreeKeyApp/Utilities/QRCodeUtility.swift`
- Create: `FreeKeyApp/Views/SharePresetSheet.swift`
- Create: `FreeKeyApp/Views/ImportPresetSheet.swift`
- Create: `FreeKeyApp/Views/BackupRestoreView.swift`
- Modify: `FreeKeyApp/AppState/PresetGalleryStore.swift`
- Modify: `FreeKeyApp/Views/GalleryView.swift`
- Modify: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`

**Interfaces:**
- Consumes: `PresetShareCodec`, `FullBackupCodec`, `MacroExecutor`.
- Produces:
  - `UTType.freeKeyBackup` (`com.freekey.backup`)
  - `QRCodeUtility.generateQRImage(from:scale:) -> UIImage?` and `.decodeQRCode(from:) -> String?`
  - `PresetGalleryStore.exportShareCode(id:) throws -> String`, `.importShareCode(_:) throws -> KeyboardPreset`, `.exportFullBackup(includeRimePacks:) throws -> URL`, `.inspectFullBackup(at:) throws -> BackupManifest`, `.restoreFullBackup(from:mode:) throws -> RestoreSummary`, `pendingBackupURL: URL?` (for `.onOpenURL` routing).

- [ ] **Step 1: Register `.freekeybackup` UTType & `NSCameraUsageDescription` in `FreeKeyApp/Info.plist`**
  - Add `com.freekey.backup` (`UTExportedTypeDeclarations` + `CFBundleDocumentTypes`, extension `freekeybackup`, mime `application/vnd.freekey.backup`).
  - Add `NSCameraUsageDescription`: `"用于扫描其他 FreeKey 用户分享的键盘方案二维码。"`

- [ ] **Step 2: Implement `QRCodeUtility.swift` and `PresetGalleryStore` v1.4 methods**
  - Update `FreeKeyApp.swift`'s `.onOpenURL`: inspect path extension; if `.freekeybackup`, set `galleryStore.pendingBackupURL = url` (so `GalleryView` presents `BackupRestoreView` with the pending URL for confirmation); otherwise route to `importKBPack(from:)`.
  - Add `exportShareCode`, `importShareCode`, `exportFullBackup`, `inspectFullBackup`, `restoreFullBackup` to `PresetGalleryStore` (reloading presets after restore, and posting a notification or letting sub-views reload on appear).

- [ ] **Step 3: Implement `SharePresetSheet.swift`, `ImportPresetSheet.swift`, and `BackupRestoreView.swift`, and wire into `GalleryView.swift`**
  - `SharePresetSheet`: QR image rendered via `QRCodeUtility`, density warning if `code.utf8.count > PresetShareCodec.maxRecommendedQRBytes`, "复制分享码" (`UIPasteboard.general.string = code`), `ShareLink` for QR PNG, and "导出完整 .kbpack" button.
  - `ImportPresetSheet`: text editor for `FK1:` share code + "从剪贴板粘贴" button (explicit user tap!), `PhotosPicker` for QR image decoding via `QRCodeUtility.decodeQRCode`, and conditional `VisionKit` `DataScannerViewController` sheet when `DataScannerViewController.isSupported && DataScannerViewController.isAvailable`.
  - `BackupRestoreView`: shows current counts + disk usage, `Toggle("包含外部 Rime 词库包")`, `.fileExporter` (`.freekeybackup`) for export to Files / iCloud Drive, `.fileImporter` for restore, manifest preview card, and Merge vs. Replace All confirmation alert.

- [ ] **Step 4: Add Macro Step Editor to `KeyInspectorPanel.swift` and live execution to `FreeCanvasEditorView.swift`**
  - Add `case macro = "多步宏"` to `KeyActionKind`.
  - Provide step list UI (`.insertText`, `.moveCursor`, `.deleteBackward`, `.enter` with add/delete/move buttons) + 4 one-tap starter macro buttons:
    - `Markdown 链接`: `[.insertText("[]("), .insertText("{{clipboard}})"), .moveCursor(-1)]` (wait: put cursor inside `[]` by computing `-(clipboardLen + 3)`? Better & deterministic regardless of clipboard length: `[.insertText("["), .insertText("]({{clipboard}})")]`? No, cursor moves are fixed offsets — use `[.insertText("[]()"), .moveCursor(-3)]` for empty link or `[.insertText("["), .insertText("]("), .insertText("{{clipboard}})")]` — or `代码块`: `[.insertText("```\n\n```"), .moveCursor(-4)]`, `括号居中`: `[.insertText("（）"), .moveCursor(-1)]`, `日期签`: `[.insertText("—— {{date}} {{time}}")]`, `粘贴链接`: `[.insertText("[链接]({{clipboard}})")]`! Every single one is 100% deterministic regardless of clipboard length!).
  - Wire `LiveTestSession.handleKeyAction` for `.macro(steps)` using `MacroExecutor.buildPlan(...)`.

- [ ] **Step 5: Commit**
  ```bash
  git add FreeKeyApp
  git commit -m "feat(app): add v1.4 QR/code sharing, macro step editor, and offline .freekeybackup backup/restore UI"
  ```

---

#### Task 4: `FreeKeyTests` Integration Tests & Full Verification

**Files:**
- Create: `FreeKeyTests/V14AppIntegrationTests.swift`

- [ ] **Step 1: Write and run `V14AppIntegrationTests.swift`**
  Cover:
  - `testQRCodeGenerateAndDecodeRoundTripForStandardPreset`: encode `StarterTemplates.standard26Key()` -> `QRCodeUtility.generateQRImage` -> PNG `Data` -> `QRCodeUtility.decodeQRCode` -> `PresetShareCodec.decode` matches preset name, key count, and colors.
  - `testGalleryStoreShareCodeImportAndFullBackupMergeReplace`: full end-to-end store test verifying `exportShareCode`/`importShareCode` and `exportFullBackup`/`restoreFullBackup(.merge & .replaceAll)`.
  - `testMacroExecutionSequenceAndZeroClipboardReadsWhenUnused`: verify `MacroExecutor` + `InputCoordinator` commit composition, run multi-step insert/delete/cursor ops, and confirm `clipboardReadCount == 0` when macro has no `{{clipboard}}`.

- [ ] **Step 2: Run all 4 test suites**
  ```bash
  swift test --package-path Packages/KeyboardCore --disable-automatic-resolution
  swift test --package-path Packages/InputEngine --disable-automatic-resolution
  swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution
  xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey \
    -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' \
    -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution
  ```
  Expected: 100% PASS across all 4 suites.

- [ ] **Step 3: Commit tests**
  ```bash
  git add FreeKeyTests/V14AppIntegrationTests.swift
  git commit -m "test(v1.4): add QR round-trip, full backup restore, and macro integration tests"
  ```

---

#### Task 5: Whole-Branch Audit, Release arm64 `.ipa` & Sign-Off

- [ ] **Step 1: Dispatch fresh whole-branch code review**
  Verify:
  - Streaming zlib decompression cap (256 KB) in `PresetShareCodec`;
  - Zero silent `UIPasteboard.general` reads in `MacroExecutor` and `ImportPresetSheet`;
  - `UInt64` overflow-safe ZIP64 checks + pre-extraction symlink/traversal rejection + staged atomic `.replaceAll` in `FullBackupCodec`;
  - `clipboard_history.json` and `heatmap/` strictly excluded from `.freekeybackup`;
  - `FreeKeyApp/Info.plist` exports both `com.freekey.kbpack` and `com.freekey.backup` plus `NSCameraUsageDescription`.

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
  ```
  Expected: `BUILD SUCCEEDED`, `DerivedData/FreeKey-unsigned.ipa` created and verified.
