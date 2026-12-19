# FreeKey v1.3 & v1.4 研发移交文档（Engineering Handoff）

**项目名称：** FreeKey（iOS 26+ 原生自由画布 DIY 定制键盘，“千人千面”）  
**基线版本：** FreeKey v1.2（已合入 `main` 分支 `d5aacf7`，85/85 测试全绿，未签名 `.ipa` 4.9 MB）  
**文档用途：** 面向接手开发 FreeKey **v1.3** 与 **v1.4** 的工程师或 AI 研发团队，提供完整环境说明、架构约束、避坑指南、详细规格、分步 TDD 实施计划与验收标准。

---

## 1. 文档导航（本仓库内）

接手时请按以下顺序阅读：

1. **本文档（总览与交接规范）：** `docs/handoff/FREEKEY-V1.3-V1.4-HANDOFF.md`
2. **FreeKey v1.3 设计规格：** `docs/superpowers/specs/2026-12-19-freekey-v1-3-canvas-studio-skin-design.md`
3. **FreeKey v1.3 TDD 实施计划：** `docs/superpowers/plans/2026-12-19-freekey-v1-3-canvas-studio-skin.md`
4. **FreeKey v1.4 设计规格：** `docs/superpowers/specs/2026-12-19-freekey-v1-4-sharing-macros-backup-design.md`
5. **FreeKey v1.4 TDD 实施计划：** `docs/superpowers/plans/2026-12-19-freekey-v1-4-sharing-macros-backup.md`

> **严格交付顺序：** 必须先完成并合并 **v1.3** 至 `main`，再基于合并后的 `main` 切分支开发 **v1.4**。  
> 原因：v1.4 的 `PresetShareCodec` 需要剥离 v1.3 新增的 `textureAssetName`，且 v1.4 的 `FullBackupCodec` 需要完整备份/恢复 v1.3 新增的按键贴图资源。

---

## 2. 当前代码库基线与架构总览（v1.2）

### 2.1 已交付能力（v1.0 – v1.2）
- **自由画布编辑器 & 方案库：** 任意拖拽/缩放按键、8 向锚点、磁吸对齐、重叠预警、50 步 Undo/Redo、`.kbpack` 方案包导入/导出、5 套内置起始模板（含 26 键、单手、数字、T9 九宫格等）。
- **多模式 Rime 引擎：** 内置 4 套共享词库表的 Rime 方案（全拼 `freekey_pinyin`、小鹤双拼 `freekey_xiaohe`、自然码双拼 `freekey_ziranma`、T9 九宫格 `freekey_t9`），共享 1.8 MB MIT 词库，内置 `RimeData/` 总计 1.84 MB；支持 3 槽位快捷切方案与外部 Rime `.zip` 词库编译导入。
- **高效输入工具链：** 自定义短语（`CustomPhraseStore`）、动态模板变量（`{{date}}`/`{{time}}`/`{{datetime}}`/`{{clipboard}}`）、中英文成对标点自动补全与光标回退、行内计算器（`=1+2*3`）、退格左划按词删除 / 右划撤销、4 分类 Emoji/颜文字/符号面板、常用语面板、剪贴板历史、82% 竖屏单手模式、4 套合成机械轴 WAV 音效（每条 < 4 KB）。

### 2.2 仓库目录与模块边界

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

## 3. 构建、测试与打包命令（直接复用）

### 3.1 环境要求
- macOS（Apple Silicon），Xcode 27.2，Swift 6.4.2，最低部署目标 **iOS 26.0+**。
- **离线参数必填**：仓库已锁定 `Package.resolved`，执行所有 `swift test` 与 `xcodebuild` 命令时**必须**携带离线防解析参数，避免 SwiftPM 尝试联网卡死。

### 3.2 四套测试全量验证命令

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

### 3.3 无付费开发者账号：未签名 Release arm64 `.ipa` 打包命令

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

## 4. 不可妥协的工程红线与避坑指南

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

## 5. FreeKey v1.3 需求与开发摘要（极致「千人千面」画布与高级皮肤）

> 详细接口、逐文件改动与 TDD 测试清单见：`docs/superpowers/plans/2026-12-19-freekey-v1-3-canvas-studio-skin.md`

### 5.1 六大功能清单

| # | 功能模块 | 核心实现要点 |
| :-: | :--- | :--- |
| 1 | **四向划动键 + 长按多候选气泡** | `CanvasKeySpec` 新增 `swipeLeft*`、`swipeRight*`、`longPressCandidates`（最多 10 项）；四角副标渲染；`MultiTouchKeyTracker` 支持四向判定（退格键保留词删/撤销优先）与长按横向滑动选词松手上屏；新增 `LongPressCandidatePopupView`。 |
| 2 | **不规则形态 + SF Symbol + 状态色** | `KeyShape`（`roundedRect` / `capsule` / `circle`，正圆居中渲染且保留完整矩形点击热区）；`CanvasKeySpec.symbolName`（带 64 条上限 `CGImage` 缓存）；`ThemePalette` 新增 `englishAccentColor` 与 `layerAccentColors`。 |
| 3 | **高级皮肤引擎** | 1) 背景单层 `UIVisualEffectView` 开关 + 按键表层 `KeySurfaceMaterial`（`solid` / `frostedGlass` / `liquidGlass` 轻量 `CALayer` 高光边）；<br>2) 4 套原生字体族 `KeyFontFamily`（系统/圆润/衬线/等宽）；<br>3) 全局与单键按键贴图 `textureAssetName`（≤ 256 px、≤ 256 KB，随 `.kbpack` 导出）；<br>4) 按键动效 `KeyPressAnimation`（`none` / `scaleBounce` / `glowPulse`）。 |
| 4 | **全画布光标触控板** | `KeyAction.toggleTrackpad` + 工具栏 `.trackpad`；`TrackpadOverlayView` 覆盖画布（与其他浮层互斥）；左右按 `9 pt/字符` 精确步进，上下按 `22 pt/行` 经 `TrackpadLineNavigator`（真 `\n` 列对齐 + 中英文宽度估算回退）跳转；底部附 4 向微调键与「完成」。 |
| 5 | **画布多选批量对齐与均分** | `CanvasBatchLayoutEngine` 实现 6 向对齐 + 水平/垂直均分 + 同宽/同高；编辑器增加「多选」模式与快捷对齐工具条，批量操作单步 Undo。 |
| 6 | **本地点击偏移热力图 + 一键人体工学微调** | `TouchHeatmapStore`（默认关闭，防抖原子写 `AppGroup/heatmap/<uuid>.json`，主 App 试打也采样）；编辑器可视化落点偏移矢量；`ErgonomicLayoutOptimizer`（样本 ≥ 5、偏移 ≥ 0.08 生效，单次偏移上限 ±0.025 且自动防重叠），支持单步 Undo 与一键清空。 |

### 5.2 v1.3 任务切分（建议 5 个独立 Commit）
1. `Task 1`：`KeyboardCore` 模型扩展 + 4 个纯算法引擎 + `V13CoreModelsAndEnginesTests`
2. `Task 2`：`KeyboardRendererCore` / `KeyboardRenderer` 四向手势、长按气泡、形态/皮肤/贴图渲染与触控板浮层 + `V13RendererTouchAndTrackpadTests`
3. `Task 3`：`FreeKeyExtension` 接入触控板上下跳转与防抖热力图采样
4. `Task 4`：`FreeKeyApp` 多选对齐工具、高级皮肤/按键检查器、贴图资源打包、热力图可视化与一键微调 + `V13EditorAndExtensionTests`
5. `Task 5`：全分支审查 + 四套测试全绿 + Release arm64 `.ipa` 验包

---

## 6. FreeKey v1.4 需求与开发摘要（生态分享、宏与全量离线备份）

> 详细接口、逐文件改动与 TDD 测试清单见：`docs/superpowers/plans/2026-12-19-freekey-v1-4-sharing-macros-backup.md`

### 6.1 三大功能清单

| # | 功能模块 | 核心实现要点 |
| :-: | :--- | :--- |
| 1 | **二维码 / 短码轻量分享** | `PresetShareCodec`：自动剥离图片资产（背景降级纯色、清空贴图），用系统 `Compression` (`COMPRESSION_ZLIB`) + Base64URL 编码为 `FK1:<data>`（标准 26 键约 0.6–1.4 KB，直接适配二维码）；流式解压硬上限 256 KB；导入自动分配新 UUID。主 App 提供 `QRCodeUtility`（`CIQRCodeGenerator` + `CIDetector` 相册识码）+ 可选 `VisionKit` 实时扫码 + 粘贴短码导入。 |
| 2 | **多步宏按键** | `MacroStep`（`.insertText` / `.moveCursor` / `.deleteBackward` / `.enter`，上限 16 步）+ `KeyAction.macro([MacroStep])`；`MacroExecutor` 惰性读取剪贴板（最多 1 次，未含 `{{clipboard}}` 零读取）；`KeyboardViewController` 与 `LiveTestSession` 共用执行序列；`KeyInspectorPanel` 提供步骤编辑器与 4 个常用宏模板（代码块、括号居中、日期签、粘贴链接）。 |
| 3 | **全量离线备份恢复（`.freekeybackup`）** | 注册导出类型 `com.freekey.backup`（`.freekeybackup`）并接入 `onOpenURL`；`FullBackupCodec` 打包全量方案+图片、常用语、自定义短语及可选外部 Rime 词库包（总上限 60 MB，严格排除 `clipboard_history.json` 与 `heatmap/`）；支持 **合并恢复（默认，不覆盖）** 与 **先完整暂存校验再原子替换（全量覆盖）**，通过系统 Files / iCloud Drive / AirDrop 跨设备迁移。 |

### 6.2 v1.4 任务切分（建议 5 个独立 Commit）
1. `Task 1`：`KeyboardCore` 新增 `MacroStep`/`MacroExecutor`/`PresetShareCodec`/`FullBackupCodec` + `V14SharingMacrosBackupTests`
2. `Task 2`：`InputEngine` & `FreeKeyExtension` 接入多步宏执行与前置组词提交
3. `Task 3`：`FreeKeyApp` 注册 `.freekeybackup` UTType、实现二维码分享/导入页、宏步骤编辑器与备份恢复页
4. `Task 4`：`FreeKeyTests/V14AppIntegrationTests.swift`（含真实二维码生成+识别闭环测试）与四套测试全量验证
5. `Task 5`：全分支审查 + Release arm64 `.ipa` 验包

---

## 7. 交付验收清单（QA Sign-Off）

每完成一个版本（v1.3 / v1.4）合入 `main` 前，必须逐项勾选：

- [ ] **测试全绿：** `KeyboardCoreTests`、`InputEngineTests`、`KeyboardRendererCoreTests`、`FreeKeyTests` 100% 通过（0 skip / 0 fail）。
- [ ] **旧数据兼容：** 使用 v1.2 导出的 `.kbpack` 在新版本成功导入，按键位置、配色与工具栏无错位。
- [ ] **无静默剪贴板读取：** 实测输入普通短语、非剪贴板宏、打开导入页时，不触发 iOS 系统剪贴板访问横幅。
- [ ] **扩展内存与流畅度：** 真机（或 Instruments Allocations）打开带毛玻璃 + 按键贴图的皮肤连续打字 1 分钟，键盘扩展常驻内存 ≤ 40 MB、无掉帧/崩溃。
- [ ] **视觉规范（iOS 26）：** 候选词栏、工具栏、表情/常用语/剪贴板/触控板浮层均无顶部/底部异常模糊渐变遮挡。
- [ ] **真机专项校验（v1.3）：** 4 向划动、长按多候选滑选、触控板跨行跳转、开启「完全访问」后扩展热力图回流到主 App 编辑器。
- [ ] **真机专项校验（v1.4）：** 相机扫码与相册识码导入 `FK1:` 方案、多步宏在备忘录/微信中光标精准定位、导出 `.freekeybackup` 至 iCloud Drive 并在另一设备（或清空重装后）完整恢复。
- [ ] **打包产物校验：** `DerivedData/FreeKey-unsigned.ipa` 可正常解压，主 App 与扩展均包含 `PrivacyInfo.xcprivacy`（`35F9.1`），`RimeData/` ≤ 8 MB，仅一份 `RimeDynamic.framework`。
