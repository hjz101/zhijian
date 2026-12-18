# FreeKey iOS 自由画布自定义键盘实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 构建 FreeKey v1——一款面向普通重度用户的零门槛可视化自由画布 DIY iOS 键盘（支持 26 键离线简体拼音/英文输入、所见即所得拖放缩放与上下划配置、浅色/深色皮肤自定义、键盘内多方案切换与 `.kbpack` 离线分享）。

**Architecture:** 采用独立原生双层架构：共享纯 Swift 数据与算法包 `KeyboardCore`、单一 UIKit/CoreGraphics 渲染包 `KeyboardRenderer`（同时供 Keyboard Extension 与主 App 通过 `UIViewRepresentable` 复用，确保 100% 所见即所得）、以及可插拔输入引擎包 `InputEngine`（封装 `librime` + 宽松 MIT 许可预编译原生简体词典）。主 App（SwiftUI）同步完整方案库至 App Group，Keyboard Extension 始终只读 App Group 并独占自身 `Library/Application Support/rime_user/` 写 `userdb`。

**Tech Stack:** Swift 6.4.2, Xcode 27.2, iOS 26.0+, SwiftUI (`@Observable`, `PhotosPicker`, `ShareLink`), UIKit + CoreGraphics/CoreImage, `ghostflyby/librime-xcframework` (`1.18.0-pack.0.0.0`, BSD-3-Clause), `weichsel/ZIPFoundation` (`0.9.21`, MIT), `mozillazg/pinyin-data` + `mozillazg/phrase-pinyin-data` (MIT), Python 3 (词库转换脚本), Swift Testing / XCTest.

**Spec:** `docs/superpowers/specs/2026-12-18-ios-custom-keyboard-design.md`

---

## Global Constraints

- 最低系统版本：**iOS 26.0+**；工具链：**Xcode 27.2 / Swift 6.4.2**；本地验证模拟器：`iPhone 18 Pro Max`（`iOS 27.2`）。
- 内存与冷启动红线：Keyboard Extension 稳态内存 **≤ 40 MB**，首帧按键绘制 **< 100 ms**；严禁在 Extension 进程内编译 Rime 词典或加载未降采样相册原图。
- 开源许可证合规：全栈零 GPL/LGPL 依赖（`librime` BSD-3-Clause、`ZIPFoundation` MIT、简体词库 MIT）；必须附带 `THIRD_PARTY_LICENSES.md`。
- 沙盒与单写者策略：Keyboard Extension 对 App Group 全程**只读**（免「完全访问」即可打字、换肤、切换方案）；活体 `userdb` 仅由 Extension 独占写入自身 `Library/Application Support/rime_user/`；主 App 试打条仅用独立临时/内存 `userdb`。
- 顶栏与画布边界：`portraitHeight ∈ [180, 340]`（默认 `228`），`landscapeHeight ∈ [140, 220]`（默认 `168`），`topBarHeight ∈ [48, 72]`（默认 `56`，上 `18 pt` preedit + 下 `38 pt` 工具栏/候选栏），`snapGapRadius ∈ [0, 24]`（默认 `12`），单键归一化最小尺寸 `width >= 0.04, height >= 0.08`。
- `.kbpack` 安全边界：ZIP 解压总大小 **≤ 5 MB**，背景图导出宽 **≤ 1290 px**、单图 **≤ 1 MB**，严格拒绝路径穿越（`../`、绝对路径）。
- 审核兜底：`needsInputModeSwitchKey == true` 且画布缺失 `.nextKeyboard` 键时，顶栏自动补位地球键。

## Review Focus

1. **恶意或超限 `.kbpack` 压缩包**（解压超过 5 MB 的 zip bomb，或含 `../evil` / `/etc/passwd` 路径穿越条目）——必须立即拒绝且不在临时目录外写入任何文件（测试锚定：Task 3）。
2. **用户误删地球键或把按键拖至越界/零尺寸**——解码期夹紧归一化坐标与最小宽高；渲染期当 `needsInputModeSwitchKey == true` 且当前层无 `.nextKeyboard` 时自动在顶栏注入地球键（测试锚定：Task 1、Task 5）。
3. **双拇指高速连击（Roll-over）**（按序 `n` 按下 → `i` 按下 → `n` 抬起 → `i` 抬起）——必须按按下顺序输出 `n` 再输出 `i`，绝不吞字或乱序（测试锚定：Task 5）。
4. **拼音组词中途触发 `.insertText` 快捷动作**（如输入 `nihao` 未选词时上划输出短语 `"！"`）——必须先自动提交首位候选词再插入字面文本，不可丢弃已打拼音（测试锚定：Task 4）。
5. **无「完全访问」下的多方案同步竞态**（扩展内切至方案 B 后，主 App 删除了方案 B，或主 App 对方案 C 点了「应用」递增 `applySequence`）——扩展必须按版本号正确仲裁或安全回退，不得白屏或触发只读写入错误（测试锚定：Task 3）。

---

## File Structure Map

```text
/Users/a138/Desktop/2/
├── .gitignore
├── THIRD_PARTY_LICENSES.md
├── Scripts/
│   └── build_mit_pinyin_dict.py              # 下载并转换 MIT 简体字/词表为 Rime .dict.yaml + .schema.yaml
├── Packages/
│   ├── KeyboardCore/
│   │   ├── Package.swift
│   │   ├── Sources/KeyboardCore/
│   │   │   ├── Models/
│   │   │   │   ├── KeyboardPreset.swift      # KeyboardPreset, CanvasConfig, ToolbarItemSpec, LayerId, KeyLayer
│   │   │   │   ├── CanvasKeySpec.swift       # NormalizedRect, CanvasKeySpec, KeyAction, KeyStyleOverride
│   │   │   │   └── SkinSpec.swift            # SkinSpec, ThemePalette, BackgroundStyle, KeyStyle, CandidateBarStyle, FeedbackConfig
│   │   │   ├── Templates/
│   │   │   │   └── StarterTemplates.swift    # 内置 4 套起手模板（标准 26 键/大键防误触/单手偏右/透明相册风）含 symbols/numbers 层
│   │   │   ├── Geometry/
│   │   │   │   ├── HitTestEngine.swift       # 直接命中 + zIndex + 空隙最近邻吸附
│   │   │   │   └── CanvasAlignmentEngine.swift # 磁性对齐参考线(4pt) + 重叠检测
│   │   │   └── Storage/
│   │   │       ├── PresetPackageCodec.swift  # .kbpack ZIP 导入导出 + 5MB/路径穿越安全校验
│   │   │       └── PresetLibraryStore.swift  # App Group 多方案库同步 + applySequence 仲裁
│   │   └── Tests/KeyboardCoreTests/
│   ├── InputEngine/
│   │   ├── Package.swift
│   │   ├── Sources/InputEngine/
│   │   │   ├── InputMethodEngine.swift       # InputMethodEngine 协议、EngineKeyInput、EngineOutput、CandidateItem
│   │   │   ├── InputCoordinator.swift        # 统一分发 .character/.insertText/标点/中英态与键盘类型适配
│   │   │   └── RimeInputEngine.swift         # 串行隔离的 librime 封装 + Application Support 单写者/临时试打模式
│   │   ├── Sources/RimeDictCompiler/
│   │   │   └── main.swift                    # macOS CLI：使用同版本 librime 预编译 .table.bin / .prism.bin
│   │   └── Tests/InputEngineTests/
│   └── KeyboardRenderer/
│       ├── Package.swift
│       ├── Sources/KeyboardRendererCore/
│       │   ├── MultiTouchKeyTracker.swift    # 纯 Swift 多指连击 Roll-over + 上下划(22pt) + 长按连删/光标拖动状态机
│       │   └── KeyboardTopBarLayout.swift    # 地球键兜底注入判断与顶栏布局计算
│       ├── Sources/KeyboardRenderer/
│       │   ├── BackgroundImageCache.swift    # ImageIO 降采样 + CoreImage 模糊缓存 + 内存警告清理
│       │   ├── KeyboardTopBarView.swift      # 固定 56pt 顶栏（18pt preedit + 38pt 工具栏/候选栏 + 方案切换浮层）
│       │   └── FreeCanvasKeyboardView.swift  # 单一 UIKit/CoreGraphics 自由画布渲染核（Extension 与主 App 编辑器共用）
│       └── Tests/KeyboardRendererCoreTests/
├── FreeKey.xcodeproj/
│   └── project.pbxproj                       # Xcode objectVersion 77 同步目录工程（App + Extension + 3 本地包）
├── FreeKeyApp/
│   ├── Info.plist
│   ├── FreeKeyApp.entitlements
│   ├── FreeKeyApp.swift
│   ├── AppState/
│   │   └── PresetGalleryStore.swift          # @Observable 主 App 方案库状态与 App Group 同步触发
│   ├── Views/
│   │   ├── GalleryView.swift                 # 首页方案库、起手模板、导入导出、应用入口
│   │   ├── OnboardingSheet.swift             # 系统设置开启键盘与可选「完全访问」引导
│   │   └── Editor/
│   │       ├── KeyboardRendererRepresentable.swift # UIViewRepresentable 复用 FreeCanvasKeyboardView
│   │       ├── FreeCanvasEditorView.swift    # 拖拽/缩放手柄、磁性参考线、撤销重做、实时试打条
│   │       ├── KeyInspectorPanel.swift       # 按键文字、主/上划/下划/长按动作、单键样式、增删键
│   │       ├── SkinInspectorPanel.swift      # 背景(纯色/渐变/PhotosPicker+模糊/暗化)、按键配色、浅/深色切换
│   │       └── CanvasInspectorPanel.swift    # 高度、热区半径、顶栏开关、横竖屏预览切换
└── FreeKeyExtension/
    ├── Info.plist
    ├── FreeKeyExtension.entitlements
    ├── Resources/RimeData/                   # 构建期预编译的 MIT 简体 .schema.yaml / .table.bin / .prism.bin
    └── KeyboardViewController.swift          # 极薄 UIInputViewController 胶水层（<100ms 首帧 + 异步 Rime 热身）
```

---

## Tasks

### Task 1: 仓库基础配置与 `KeyboardCore` 数据模型、校验夹紧及起手模板

**Files:**
- Create: `.gitignore`
- Create: `Packages/KeyboardCore/Package.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Models/CanvasKeySpec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Models/SkinSpec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Models/KeyboardPreset.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Templates/StarterTemplates.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/KeyboardPresetTests.swift`

**Interfaces:**
- Produces:
  - `NormalizedRect(x: Double, y: Double, width: Double, height: Double)` + `.clamped()` (`width >= 0.04, height >= 0.08`, `x/y` 夹紧使矩形留在 `[0, 1]` 内)
  - `KeyAction` (`character(String)`, `insertText(String)`, `backspace`, `space`, `enter`, `shift`, `switchLayer(LayerId)`, `toggleLanguage`, `switchPreset`, `nextKeyboard`, `dismissKeyboard`, `moveCursor(Int)`, `pasteClipboard`)
  - `CanvasKeySpec`, `KeyStyleOverride`, `LayerId` (`.main`, `.symbols`, `.numbers`), `KeyLayer`
  - `SkinSpec`, `ThemePalette`, `BackgroundStyle`, `KeyStyle`, `CandidateBarStyle` (含 `preeditTextColor`, `preeditFontSize`), `FeedbackConfig`
  - `CanvasConfig` (`portraitHeight`, `landscapeHeight`, `topBarHeight`, `snapGapRadius`, `toolbarItems`) + `.sanitized()`
  - `KeyboardPreset` (`schemaVersion: Int = 1`, `id`, `name`, `updatedAt`, `inputModeId`, `canvas`, `layers`, `skin`) + `.sanitized()`
  - `StarterTemplates.all: [KeyboardPreset]`、`StarterTemplates.standard26Key() -> KeyboardPreset`

- [ ] **Step 1: 创建 `.gitignore` 与 `Packages/KeyboardCore/Package.swift`**

`.gitignore` 忽略 `.DS_Store`、`.build/`、`DerivedData/`、`*.xcuserstate`、`*.userdb/`。
`Packages/KeyboardCore/Package.swift` 声明 `swift-tools-version: 6.0`，`platforms: [.iOS(.v26), .macOS(.v15)]`（允许 `swift test` 在 macOS 直接跑纯 Swift 单测），依赖 `https://github.com/weichsel/ZIPFoundation.git` (`from: "0.9.21"`)，暴露 library product `KeyboardCore`。

- [ ] **Step 2: 编写失败的单元测试 `KeyboardPresetTests.swift`**

```swift
import Foundation
import Testing
@testable import KeyboardCore

@Test func presetRoundTripPreservesFields() throws {
    let preset = StarterTemplates.standard26Key()
    let data = try JSONEncoder().encode(preset)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: data)
    #expect(decoded == preset)
    #expect(decoded.schemaVersion == 1)
    #expect(decoded.inputModeId == "zh_pinyin_26")
    #expect(decoded.canvas.topBarHeight == 56)
}

@Test func sanitizedClampsOutOfRangeGeometryAndDimensions() {
    var preset = StarterTemplates.standard26Key()
    preset.canvas.portraitHeight = 999
    preset.canvas.landscapeHeight = 50
    preset.canvas.topBarHeight = 12
    preset.canvas.snapGapRadius = -5
    preset.layers[.main]?.keys[0].frame = NormalizedRect(x: 1.5, y: -0.2, width: 0.001, height: 0.01)

    let clean = preset.sanitized()
    #expect(clean.canvas.portraitHeight == 340)
    #expect(clean.canvas.landscapeHeight == 140)
    #expect(clean.canvas.topBarHeight == 48)
    #expect(clean.canvas.snapGapRadius == 0)
    let keyFrame = clean.layers[.main]!.keys[0].frame
    #expect(keyFrame.width >= 0.04)
    #expect(keyFrame.height >= 0.08)
    #expect(keyFrame.x >= 0 && keyFrame.x + keyFrame.width <= 1.0001)
    #expect(keyFrame.y >= 0 && keyFrame.y + keyFrame.height <= 1.0001)
}

@Test func starterTemplatesContainMainSymbolsNumbersLayersAndRequiredKeys() {
    #expect(StarterTemplates.all.count == 4)
    for template in StarterTemplates.all {
        #expect(template.layers[.main] != nil)
        #expect(template.layers[.symbols] != nil)
        #expect(template.layers[.numbers] != nil)
        let actions = template.layers[.main]!.keys.map(\.primaryAction)
        #expect(actions.contains(.backspace))
        #expect(actions.contains(.space))
        #expect(actions.contains(.enter))
        #expect(actions.contains(.nextKeyboard))
    }
}
```

- [ ] **Step 3: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardCore --filter KeyboardPresetTests`
Expected: FAIL（`KeyboardCore` 类型未定义）。

- [ ] **Step 4: 实现 `CanvasKeySpec.swift`、`SkinSpec.swift`、`KeyboardPreset.swift` 与 `StarterTemplates.swift`**

所有模型遵循 `Codable, Hashable, Sendable`。`sanitized()` 强制按 Global Constraints 夹紧全部数值并在解码器 `init(from:)` 后自动可调用。`StarterTemplates.all` 提供 4 套开箱模板（标准极简 26 键、大键防误触、单手偏右、透明相册风），每套均带完整的 `.main`（QWERTY + Shift/Backspace/符号/地球/中英/空格/回车，且字母顶行自带数字上划快捷配置）、`.symbols` 和 `.numbers` 自由画布层。

- [ ] **Step 5: 运行测试验证通过**

Run: `swift test --package-path Packages/KeyboardCore --filter KeyboardPresetTests`
Expected: PASS（3 tests passed）。

- [ ] **Step 6: Commit**

```bash
git add .gitignore Packages/KeyboardCore
git commit -m "feat(core): add KeyboardCore preset models, clamping, and starter templates"
```

---

### Task 2: `HitTestEngine` 与自由画布对齐/护栏几何算法（`KeyboardCore`）

**Files:**
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/HitTestEngine.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Geometry/CanvasAlignmentEngine.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/GeometryEngineTests.swift`

**Interfaces:**
- Consumes: `CanvasKeySpec`, `NormalizedRect`（Task 1）
- Produces:
  - `HitTestEngine.hitKey(at point: CGPoint, in canvasSize: CGSize, keys: [CanvasKeySpec], snapGapRadius: Double) -> CanvasKeySpec?`
  - `AlignmentGuide(axis: AlignmentAxis, position: Double)` (`axis`: `.vertical` | `.horizontal`, `position` 为归一化 `0...1`)
  - `CanvasAlignmentResult(snappedFrame: NormalizedRect, guides: [AlignmentGuide], overlappingKeyIDs: [UUID])`
  - `CanvasAlignmentEngine.evaluate(movingKeyID: UUID, proposedFrame: NormalizedRect, otherKeys: [CanvasKeySpec], canvasSize: CGSize, magneticSnapEnabled: Bool, snapThresholdPt: Double = 4.0) -> CanvasAlignmentResult`

- [ ] **Step 1: 编写失败的单元测试 `GeometryEngineTests.swift`**

```swift
import CoreGraphics
import Foundation
import Testing
@testable import KeyboardCore

@Test func hitTestPrefersHigherZIndexWhenOverlapping() {
    let low = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3), zIndex: 1, label: "a")
    let high = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.2, y: 0.1, width: 0.3, height: 0.3), zIndex: 5, label: "b")
    let hit = HitTestEngine.hitKey(at: CGPoint(x: 100, y: 50), in: CGSize(width: 400, height: 200), keys: [low, high], snapGapRadius: 12)
    #expect(hit?.id == high.id)
}

@Test func hitTestSnapsAcrossGapWithinRadiusAndMissesOutside() {
    let left = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.0, y: 0.0, width: 0.2, height: 0.5), label: "q") // x: 0...80
    let right = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.3, y: 0.0, width: 0.2, height: 0.5), label: "w") // x: 120...200
    let size = CGSize(width: 400, height: 200)
    // x=88 距 left 边界 8pt <= 12pt -> 吸附 left
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 88, y: 50), in: size, keys: [left, right], snapGapRadius: 12)?.id == left.id)
    // x=100 距两侧均 20pt > 12pt -> 返回 nil
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 100, y: 50), in: size, keys: [left, right], snapGapRadius: 12) == nil)
    // snapGapRadius = 0 时 x=82 也不吸附
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 82, y: 50), in: size, keys: [left, right], snapGapRadius: 0) == nil)
}

@Test func alignmentEngineSnapsEdgesWithin4PtAndReportsOverlap() {
    let anchor = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), label: "a")
    let size = CGSize(width: 400, height: 200)
    // 左边缘偏 3pt (0.1 + 3/400 = 0.1075) 应吸附到 0.1
    let proposed = NormalizedRect(x: 0.1075, y: 0.15, width: 0.2, height: 0.2)
    let result = CanvasAlignmentEngine.evaluate(
        movingKeyID: UUID(),
        proposedFrame: proposed,
        otherKeys: [anchor],
        canvasSize: size,
        magneticSnapEnabled: true
    )
    #expect(abs(result.snappedFrame.x - 0.1) < 0.0001)
    #expect(result.guides.contains { $0.axis == .vertical && abs($0.position - 0.1) < 0.0001 })
    #expect(result.overlappingKeyIDs == [anchor.id])
}
```

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardCore --filter GeometryEngineTests`
Expected: FAIL（`HitTestEngine` / `CanvasAlignmentEngine` 未定义）。

- [ ] **Step 3: 实现 `HitTestEngine.swift` 与 `CanvasAlignmentEngine.swift`**

`HitTestEngine` 先检查包含点的按键，按 `(zIndex desc, 中心点欧氏距离 asc)` 排序；未直接命中且 `snapGapRadius > 0` 时，按点到矩形最近边距离 `hypot(max(0, minX - px, px - maxX), max(0, minY - py, py - maxY))` 选最短且 `<= snapGapRadius` 者。
`CanvasAlignmentEngine` 检测与 `otherKeys` 的左/中/右（X 轴）及顶/中/底（Y 轴）在 `snapThresholdPt` 内的最近对齐线，启用 `magneticSnapEnabled` 时吸附并夹紧 `NormalizedRect`，并计算与哪些键相交填入 `overlappingKeyIDs`。

- [ ] **Step 4: 运行测试验证通过**

Run: `swift test --package-path Packages/KeyboardCore --filter GeometryEngineTests`
Expected: PASS（3 tests passed）。

- [ ] **Step 5: Commit**

```bash
git add Packages/KeyboardCore
git commit -m "feat(core): implement HitTestEngine gap-snap and CanvasAlignmentEngine"
```

---

### Task 3: `.kbpack` 离线安全编解码与 App Group 多方案库同步仲裁（`KeyboardCore`）

**Files:**
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/PresetPackageCodec.swift`
- Create: `Packages/KeyboardCore/Sources/KeyboardCore/Storage/PresetLibraryStore.swift`
- Test: `Packages/KeyboardCore/Tests/KeyboardCoreTests/PresetStorageTests.swift`

**Interfaces:**
- Consumes: `KeyboardPreset`, `StarterTemplates`（Task 1）, `ZIPFoundation`
- Produces:
  - `KBPackError` (`archiveTooLarge`, `pathTraversalDetected`, `missingManifestOrPreset`, `unsupportedSchemaVersion`, `assetTooLarge`, `corruptArchive`)
  - `KBPackManifest(packageVersion: Int, createdAt: Date, authorNote: String?)`
  - `ImportedPresetBundle(manifest: KBPackManifest, preset: KeyboardPreset, assets: [String: Data])`
  - `PresetPackageCodec.export(preset: KeyboardPreset, assets: [String: Data], authorNote: String?, to destinationURL: URL) throws`
  - `PresetPackageCodec.importPackage(from sourceURL: URL) throws -> ImportedPresetBundle`
  - `PresetSummary(id: UUID, name: String, updatedAt: Date)`
  - `PresetLibraryIndex(appliedPresetId: UUID, applySequence: UInt64, entries: [PresetSummary])`
  - `PresetLibraryStore(rootDirectory: URL)`：
    - `savePreset(_ preset: KeyboardPreset, assets: [String: Data]) throws`
    - `deletePreset(id: UUID) throws`（自动清理孤儿目录）
    - `applyPreset(id: UUID) throws -> PresetLibraryIndex`（原子更新 `library_index.json` 并递增 `applySequence`）
    - `loadIndex() -> PresetLibraryIndex?`、`loadPreset(id: UUID) -> KeyboardPreset?`、`assetURL(presetId: UUID, assetName: String) -> URL`
  - `PresetSelectionArbitrator.resolveActivePresetID(index: PresetLibraryIndex, extensionSelectedId: UUID?, lastSeenApplySequence: UInt64) -> (activeId: UUID, updatedSeenSequence: UInt64)`

- [ ] **Step 1: 编写失败的单元测试 `PresetStorageTests.swift`**

覆盖 Review Focus #1 与 #5：
- `testKBPackRoundTripPreservesPresetAndAssets`：导出含 `bg_light.jpg` 的 `.kbpack` 再导入，验证字段和字节完全一致。
- `testKBPackRejectsPathTraversal`：手工构造含 `../escape.txt` 条目的 ZIP，验证抛出 `KBPackError.pathTraversalDetected` 且父目录无文件生成。
- `testKBPackRejectsDecompressedArchiveOver5MB`：构造高压缩比全零文件解压超过 5 MB 的 ZIP，验证抛出 `KBPackError.archiveTooLarge`。
- `testPresetSelectionArbitrationRespectsApplySequenceAndDeletedFallback`：
  1. 扩展选了 B（`lastSeen = 1`），主 App 未新应用（`applySequence = 1`）→ 保持 B；
  2. 主 App 新应用了 C（`applySequence = 2`）→ 切至 C 且返回 `updatedSeenSequence = 2`；
  3. 扩展选了 B（`lastSeen = 2`），主 App 删除 B（`entries` 不含 B，`applySequence = 2`）→ 安全回退至 `appliedPresetId`（若也不存在则返回首个 entry）。
- `testLibraryStoreDeletesOrphanDirectories`：保存后删除方案，验证 `presets/<uuid>/` 目录被移除且 `library_index.json` 原子更新。

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardCore --filter PresetStorageTests`
Expected: FAIL（`PresetPackageCodec` / `PresetLibraryStore` 未定义）。

- [ ] **Step 3: 实现 `PresetPackageCodec.swift` 与 `PresetLibraryStore.swift`**

`PresetPackageCodec` 使用 `ZIPFoundation` 遍历条目时：
1. 先校验每个 `entry.path` 不含 `..` 组件、不以 `/` 开头、不含反斜杠 `\`；
2. 逐块流式解压累加字节计数，超过 `5 * 1024 * 1024` 立即中止并抛 `.archiveTooLarge`（不信任 ZIP header 声明的 `uncompressedSize`）；
3. 导出时校验单个图片资产 `<= 1 * 1024 * 1024` 字节；导入时对 `KeyboardPreset` 执行 `.sanitized()`。
`PresetLibraryStore` 所有写盘使用 `.atomic` 替换，保证只读侧扩展不会读到半写 JSON。

- [ ] **Step 4: 运行测试验证通过**

Run: `swift test --package-path Packages/KeyboardCore --filter PresetStorageTests`
Expected: PASS（all tests in `PresetStorageTests` passed）。

- [ ] **Step 5: Commit**

```bash
git add Packages/KeyboardCore
git commit -m "feat(core): add secure .kbpack ZIP codec and multi-preset library store"
```

---

### Task 4: `InputEngine` 协议、MIT 简体拼音词典构建器与 `RimeInputEngine`

**Files:**
- Create: `THIRD_PARTY_LICENSES.md`
- Create: `Scripts/build_mit_pinyin_dict.py`
- Create: `Packages/InputEngine/Package.swift`
- Create: `Packages/InputEngine/Sources/InputEngine/InputMethodEngine.swift`
- Create: `Packages/InputEngine/Sources/InputEngine/InputCoordinator.swift`
- Create: `Packages/InputEngine/Sources/InputEngine/RimeInputEngine.swift`
- Create: `Packages/InputEngine/Sources/RimeDictCompiler/main.swift`
- Create: `FreeKeyExtension/Resources/RimeData/`（由脚本+编译器产出 `default.yaml`, `freekey_pinyin.schema.yaml`, `freekey_pinyin.table.bin`, `freekey_pinyin.prism.bin`）
- Test: `Packages/InputEngine/Tests/InputEngineTests/InputEngineTests.swift`

**Interfaces:**
- Consumes: `KeyAction`（Task 1）, `ghostflyby/librime-xcframework` (`1.18.0-pack.0.0.0`, products `Rime`, `RimeStatic` for SwiftPM tests/CLI)
- Produces:
  - `EngineKeyInput` (`ascii(Character)`, `backspace`, `space`, `enter`, `escape`)
  - `CandidateItem(index: Int, text: String, comment: String?)`
  - `EngineOutput(committedText: String?, preedit: String, candidates: [CandidateItem], hasMoreCandidates: Bool)`
  - `InputMethodEngine` protocol (`modeId`, `isChineseActive`, `prepareIfNeeded()`, `processKey(_:)`, `selectCandidate(at:)`, `fetchCandidates(page:pageSize:)`, `clearComposition()`, `releaseTransientMemory()`)
  - `RimeEngineConfiguration(sharedDataDir: URL, userDataDir: URL, schemaId: String, isEphemeral: Bool)`
  - `RimeInputEngine: InputMethodEngine`（串行队列隔离所有 `librime` C 调用；支持扩展 `Application Support/rime_user/` 持久化与主 App 临时目录隔离）
  - `InputCoordinator`（管理当前 `InputMethodEngine`、中英切换、标点映射及 `.insertText` 组词自动先提交首位候选词逻辑）

- [ ] **Step 1: 编写 `THIRD_PARTY_LICENSES.md` 与 `Scripts/build_mit_pinyin_dict.py`**

`Scripts/build_mit_pinyin_dict.py` 从 GitHub 下载 `mozillazg/pinyin-data`（`pinyin.txt`，MIT）与 `mozillazg/phrase-pinyin-data`（`pinyin.txt`，MIT），去音调并过滤常用简体中文单字（含基础频次权重）与词组，生成标准 Rime `default.yaml`、`freekey_pinyin.schema.yaml`（纯 `script_translator` + `punctuator` 中英标点，无 OpenCC/Lua 依赖，确保低内存）和 `freekey_pinyin.dict.yaml` 到临时构建目录 `/tmp/freekey_rime_src/`，同时把对应 MIT 许可证文本归档进 `THIRD_PARTY_LICENSES.md`。

- [ ] **Step 2: 创建 `Packages/InputEngine/Package.swift` 与 `RimeDictCompiler/main.swift`，编译 MIT 简体二进制词典**

`Package.swift` 引用 `../KeyboardCore` 与 `https://github.com/ghostflyby/librime-xcframework.git` (`exact: "1.18.0-pack.0.0.0"`)：
- 库目标 `InputEngine` **仅依赖头文件产品 `Rime`**（不静态绑入二进制，避免与 Xcode App/Extension 的 `RimeDynamic`/`RimeDynamicStub` 产生重复符号冲突）；
- 可执行目标 `RimeDictCompiler` 与测试目标 `InputEngineTests` 额外链接 `RimeStatic`，使 `swift run` 与 `swift test` 在 macOS 上可直接独立运行。
`RimeDictCompiler` 接收 `--src <dir> --out <dir>`，调用 `RimeSetup` + `RimeInitialize` + `RimeDeployWorkspace` 编译 `.table.bin` / `.prism.bin`，拷贝运行时必需的只读产物到 `FreeKeyExtension/Resources/RimeData/`，并校验产物总磁盘体积 **< 12 MB**。

Run: `python3 Scripts/build_mit_pinyin_dict.py --out /tmp/freekey_rime_src && swift run --package-path Packages/InputEngine RimeDictCompiler --src /tmp/freekey_rime_src --out FreeKeyExtension/Resources/RimeData`
Expected: `FreeKeyExtension/Resources/RimeData/freekey_pinyin.table.bin` 与 `.prism.bin` 成功生成且总大小 < 12 MB。

- [ ] **Step 3: 编写失败的单元测试 `InputEngineTests.swift`**

覆盖基础中文输入与 Review Focus #4：
- `testRimePinyinTypingNihaoProducesChineseCandidateAndCommits`：逐键送入 `n,i,h,a,o`，验证 `preedit` 非空、候选含 `"你好"`（或对应词/字），选中 index 0 后返回 `committedText` 且清空 `preedit`。
- `testInsertTextMidCompositionCommitsTopCandidateFirst`：输入 `nihao` 未选词时经 `InputCoordinator` 触发 `.insertText("！")`，验证先输出首位候选词再拼接 `"！"`，且清空当前拼音组词态。
- `testEnglishModeAndAsciiKeyboardTypeBypassRime`：切换英文态或设置 ASCII/Email 上下文时，输入 `a` 直接上屏 `"a"` 且 `preedit == ""`。
- `testEphemeralModeDoesNotWriteToSharedDataDir`：验证试打模式只写临时目录，结束后清理且不改动 `sharedDataDir`。

- [ ] **Step 4: 运行测试确认失败**

Run: `swift test --package-path Packages/InputEngine --filter InputEngineTests`
Expected: FAIL（`RimeInputEngine` / `InputCoordinator` 未定义）。

- [ ] **Step 5: 实现 `InputMethodEngine.swift`、`RimeInputEngine.swift` 与 `InputCoordinator.swift`**

关键实现点：
- `RimeInputEngine` 用单个串行 `DispatchQueue` 保护 `RimeSessionId` 及全局 Rime 生命周期（注意 `librime` 进程级初始化全局唯一，单进程内通过引用计数或单例维护 `RimeInitialize` 仅执行一次，多实例创建不同 `RimeSessionId`）；
- `RimeInputEngine` 只读挂载 `sharedDataDir`，若 `userDataDir` 不可写自动回退至 `FileManager.default.temporaryDirectory` 绝不崩溃；
- `InputCoordinator` 处理 `.character`（中文态进 `RimeInputEngine`，中英标点由 Rime `punctuator` 转换；英文态直出）、`.insertText`（有 `preedit` 时先 `selectCandidate(at: 0)` 提交，再拼字面量）、`.backspace`（有 `preedit` 删拼音，无 `preedit` 返回 `deleteBackward` 指令给宿主代理）。

- [ ] **Step 6: 运行测试验证通过**

Run: `swift test --package-path Packages/InputEngine --filter InputEngineTests`
Expected: PASS（4 tests passed）。

- [ ] **Step 7: Commit**

```bash
git add THIRD_PARTY_LICENSES.md Scripts/build_mit_pinyin_dict.py Packages/InputEngine FreeKeyExtension/Resources/RimeData
git commit -m "feat(engine): add InputEngine, MIT Simplified Pinyin dict compiler, and RimeInputEngine"
```

---

### Task 5: `KeyboardRenderer` — UIKit 自由画布渲染核、多指连击状态机与固定 56 pt 顶栏

**Files:**
- Create: `Packages/KeyboardRenderer/Package.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/MultiTouchKeyTracker.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRendererCore/KeyboardTopBarLayout.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/BackgroundImageCache.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/KeyboardTopBarView.swift`
- Create: `Packages/KeyboardRenderer/Sources/KeyboardRenderer/FreeCanvasKeyboardView.swift`
- Test: `Packages/KeyboardRenderer/Tests/KeyboardRendererCoreTests/MultiTouchKeyTrackerTests.swift`

**Interfaces:**
- Consumes: `KeyboardPreset`, `CanvasKeySpec`, `KeyAction`, `SkinSpec`, `PresetSummary`, `HitTestEngine`（Tasks 1–3）, `CandidateItem`（Task 4）
- Produces:
  - `TouchKeyEvent` (`action(KeyAction)`, `cursorMove(delta: Int)`, `previewChanged(keyID: UUID?, label: String?)`)
  - `MultiTouchKeyTracker`（纯 Swift 目标 `KeyboardRendererCore`，支持 macOS + iOS：`touchBegan`, `touchMoved`, `touchEnded`, `touchCancelled`, `handleLongPressTick`, `swipeThresholdPt = 22.0`）
  - `KeyboardTopBarLayout.shouldInjectFallbackGlobe(needsInputModeSwitchKey: Bool, layerKeys: [CanvasKeySpec]) -> Bool`
  - `BackgroundImageCache`（`loadBackground(assetURL: URL, targetSize: CGSize, scale: CGFloat, blurRadius: Double) -> UIImage?` + `purge()`，ImageIO 降采样严控峰值内存）
  - `KeyboardTopBarView: UIView`（固定 `topBarHeight` 默认 56 pt：上 18 pt preedit + 下 38 pt 工具栏/候选横向滚动栏 + 地球键兜底注入 + 方案切换浮层触发）
  - `FreeCanvasKeyboardView: UIView`（配置 `preset: KeyboardPreset`, `activeLayer: LayerId`, `isDarkAppearance: Bool`, `needsInputModeSwitchKey: Bool`, `assetResolver: (String) -> URL?`, `availablePresets: [PresetSummary]`, `onKeyAction: (KeyAction) -> Void`, `onSelectCandidate: (Int) -> Void`, `onSelectPreset: (UUID) -> Void`, `renderMode: RenderMode`（`.interactive` 供键盘/试打 | `.editorPreview` 供编辑器禁触控透传手势））

- [ ] **Step 1: 创建 `Packages/KeyboardRenderer/Package.swift` 并编写失败测试 `MultiTouchKeyTrackerTests.swift`**

`Package.swift` 声明 `platforms: [.iOS(.v26), .macOS(.v15)]`，包含两个目标：纯 Swift `KeyboardRendererCore`（可在 macOS 直接 `swift test`）与 UIKit 渲染库 `KeyboardRenderer`（依赖 `KeyboardRendererCore`，内部 `#if canImport(UIKit)` 保护，供 iOS App 与 Extension 链接）。

覆盖 Review Focus #2 与 #3：
- `testTwoThumbRolloverEmitsInPressOrderWithoutDropping`：手指 1 按下 `n` → 手指 2 按下 `i`（立即触发 `n`）→ 手指 1 抬起（不重复触发）→ 手指 2 抬起（触发 `i`），断言产出 `[.character("n"), .character("i")]`。
- `testVerticalSwipeTriggersSwipeUpAndSwipeDownAt22Pt`：纵向位移 `-25 pt` 触发 `swipeUpAction`，`+25 pt` 触发 `swipeDownAction`，`10 pt` 仍触发 `primaryAction`。
- `testSpacebarLongPressDragEmitsCursorDeltasWithoutSpaceOutput`：长按空格进入光标模式后水平拖动，产出 `.cursorMove`，抬起时不插入空格。
- `testFallbackGlobeInjectionRequiredWhenCanvasMissingNextKeyboard`：`KeyboardTopBarLayout.shouldInjectFallbackGlobe(needsInputModeSwitchKey: true, layerKeys: keysWithoutGlobe)` 返回 `true`，包含 `.nextKeyboard` 或 `needsInputModeSwitchKey == false` 时返回 `false`。

- [ ] **Step 2: 运行测试确认失败**

Run: `swift test --package-path Packages/KeyboardRenderer`
Expected: FAIL（`MultiTouchKeyTracker` / `KeyboardTopBarLayout` 未定义）。

- [ ] **Step 3: 实现 `MultiTouchKeyTracker.swift`、`BackgroundImageCache.swift`、`KeyboardTopBarView.swift` 与 `FreeCanvasKeyboardView.swift`**

关键实现点：
- `FreeCanvasKeyboardView` 使用轻量 `CALayer` / 自绘按键视图池（避免每次重绘重建大量 `UIView`），触摸事件直走 `touchesBegan/Moved/Ended/Cancelled` 委托给 `MultiTouchKeyTracker`，不挂按单键的 `UIGestureRecognizer`；
- `BackgroundImageCache` 通过 `CGImageSourceCreateThumbnailAtIndex` 限制 `kCGImageSourceThumbnailMaxPixelSize = max(targetSize.width, targetSize.height) * scale`，并在 `didReceiveMemoryWarning` 调用 `purge()`；
- `KeyboardTopBarView` 内置轻量半透明覆盖浮层 `PresetSwitcherOverlayView`，在键盘内点「切换方案」直接展示全部已同步方案列表，点选回调 `onSelectPreset(id)` 并关闭浮层。

- [ ] **Step 4: 运行测试验证通过**

Run: `swift test --package-path Packages/KeyboardRenderer`
Expected: PASS（4 tests passed）。

- [ ] **Step 5: Commit**

```bash
git add Packages/KeyboardRenderer
git commit -m "feat(renderer): add UIKit FreeCanvasKeyboardView, roll-over touch tracker, and 56pt top bar"
```

---

### Task 6: Xcode 工程装配、`FreeKeyExtension` 与模拟器端到端构建验证

**Files:**
- Create: `FreeKey.xcodeproj/project.pbxproj`
- Create: `FreeKeyApp/Info.plist`
- Create: `FreeKeyApp/FreeKeyApp.entitlements`
- Create: `FreeKeyApp/FreeKeyApp.swift`（最小启动壳，Task 7–8 完善完整 UI）
- Create: `FreeKeyExtension/Info.plist`
- Create: `FreeKeyExtension/FreeKeyExtension.entitlements`
- Create: `FreeKeyExtension/KeyboardViewController.swift`
- Test: `FreeKeyTests/ExtensionIntegrationTests.swift`

**Interfaces:**
- Consumes: `KeyboardCore`（Tasks 1–3）, `InputEngine`（Task 4）, `KeyboardRenderer`（Task 5）, `RimeDynamic` / `RimeDynamicStub`
- Produces:
  - 可在 Xcode 27.2 / iOS 27.2 Simulator 构建运行的 `FreeKey` Scheme（含 `FreeKeyApp` + 嵌套 `FreeKeyExtension.appex` + App Group `group.com.freekey.app` + `.kbpack` UTType `com.freekey.kbpack`）
  - `KeyboardViewController: UIInputViewController`（冷启动先渲染画布再异步热身 `RimeInputEngine`、缓冲首击事件防丢字、只读加载 App Group 方案库、`hasFullAccess` 门控触感/音效/剪贴板、响应 `didReceiveMemoryWarning`）

- [ ] **Step 1: 创建 `FreeKey.xcodeproj` 与 App/Extension 配置文件**

关键配置：
- `IPHONEOS_DEPLOYMENT_TARGET = 26.0`、`SWIFT_VERSION = 6.0`；
- `FreeKeyApp` 嵌入 `RimeDynamic.framework` 与 `FreeKeyExtension.appex`；`FreeKeyExtension` 链接 `RimeDynamicStub` 且 `LD_RUNPATH_SEARCH_PATHS` 包含 `@executable_path/../../Frameworks`（复用宿主 App 的 `RimeDynamic.framework`，不重复打包）；
- `FreeKeyExtension/Info.plist` 设置 `RequestsOpenAccess = YES`（允许用户在系统设置可选打开，但代码层严格遵循未打开时只读降级）；
- `FreeKeyApp/Info.plist` 注册 `.kbpack` `UTExportedTypeDeclarations` 与 `CFBundleDocumentTypes`。

- [ ] **Step 2: 编写 `FreeKeyExtension/KeyboardViewController.swift` 与最小 `FreeKeyApp.swift`**

`KeyboardViewController` 职责边界：
- `viewDidLoad`：立即读取 `PresetLibraryStore`（App Group 只读，缺失时回退 `StarterTemplates.standard26Key()`）并创建 `FreeCanvasKeyboardView` 挂载固定高度约束（`topBarHeight + portrait/landscapeHeight`），确保首帧 **< 100 ms**；同时在后台任务调用 `RimeInputEngine.prepareIfNeeded()`（`userDataDir` 固定 `Library/Application Support/rime_user/`）；
- 热身完成前到达的中文按键放入待消费队列，初始化就绪后按序立即处理；
- `viewWillAppear` / `textDidChange`：复核 `library_index.json` 的 `applySequence`（通过 `PresetSelectionArbitrator` 热切换方案）、更新 `needsInputModeSwitchKey`、根据 `textDocumentProxy.keyboardType` 自动切英文直输；
- `hasFullAccess == true` 时启用可选触感反馈与 `.pasteClipboard`，为 `false` 时静默跳过触感并在点粘贴键时于顶栏显示一次性轻提示“请在系统设置中开启完全访问以使用剪贴板”；
- `didReceiveMemoryWarning()` 同步触发 `BackgroundImageCache.shared.purge()` 与 `inputEngine.releaseTransientMemory()`。

- [ ] **Step 3: 编写 iOS 模拟器集成测试 `FreeKeyTests/ExtensionIntegrationTests.swift`**

验证在 iOS Simulator 环境下：
- `FreeCanvasKeyboardView` 实例化并布局 26 键模板耗时 < 100 ms，且 `needsInputModeSwitchKey == true` 时缺失地球键自动出现兜底按钮；
- 打包进 Extension Bundle 的预编译 `RimeData` 可被 `RimeInputEngine` 正常加载并拼出 `"你好"`。

- [ ] **Step 4: 执行 Xcode 构建与模拟器测试**

Run:
```bash
xcodebuild test \
  -project FreeKey.xcodeproj \
  -scheme FreeKey \
  -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' \
  CODE_SIGNING_ALLOWED=NO
```
Expected: BUILD SUCCEEDED 且全部测试 PASS。

- [ ] **Step 5: Commit**

```bash
git add FreeKey.xcodeproj FreeKeyApp FreeKeyExtension FreeKeyTests
git commit -m "feat(extension): scaffold Xcode project and wire FreeKeyExtension runtime"
```

---

### Task 7: `FreeKeyApp` — 方案库首页、App Group 同步、`.kbpack` 分享导入与系统引导

**Files:**
- Create: `FreeKeyApp/AppState/PresetGalleryStore.swift`
- Create: `FreeKeyApp/Views/GalleryView.swift`
- Create: `FreeKeyApp/Views/OnboardingSheet.swift`
- Modify: `FreeKeyApp/FreeKeyApp.swift`
- Test: `FreeKeyTests/PresetGalleryStoreTests.swift`

**Interfaces:**
- Consumes: `KeyboardPreset`, `StarterTemplates`, `PresetLibraryStore`, `PresetPackageCodec`（Tasks 1, 3）
- Produces:
  - `@MainActor @Observable final class PresetGalleryStore`（`presets: [KeyboardPreset]`, `appliedPresetId: UUID?`, `createFromTemplate(_:)`, `duplicate(id:)`, `delete(id:)`, `saveAndSync(_:assets:)`, `apply(id:)`, `exportKBPack(id:) -> URL`, `importKBPack(from:) -> KeyboardPreset`）
  - `GalleryView`（展示内置起手模板 + 个人方案卡片、一键「应用到键盘」、复制/删除/分享 `.kbpack`、`.fileImporter` 及 `onOpenURL` 接收外部 `.kbpack` 文件、进入编辑器路由）
  - `OnboardingSheet`（两步引导：系统设置启用 FreeKey 键盘 + 可选开启「完全访问」隐私说明）

- [ ] **Step 1: 编写失败的单元测试 `PresetGalleryStoreTests.swift`**

测试使用临时目录注入 `PresetLibraryStore`：
- 首次初始化自动灌入 4 套 `StarterTemplates` 并应用标准 26 键模板；
- `duplicate`、`apply` 正确递增 `applySequence`；
- `importKBPack` 将外部方案以新草稿写入方案库且**不覆盖**当前 `appliedPresetId`；
- 导入非法/超限 `.kbpack` 设置可读错误提示 `lastErrorMessage` 且不破坏现有库。

- [ ] **Step 2: 运行测试确认失败**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -only-testing:FreeKeyTests/PresetGalleryStoreTests -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO`
Expected: FAIL。

- [ ] **Step 3: 实现 `PresetGalleryStore.swift`、`GalleryView.swift`、`OnboardingSheet.swift` 并接入 `FreeKeyApp.swift`**

导出 `.kbpack` 通过 `ShareLink` 提供系统分享/AirDrop；导入支持导航栏「导入」按钮（`.fileImporter` 限定 `.kbpack` UTType）以及在微信/文件 App 中直接点击 `.kbpack` 经 `.onOpenURL` 拉起导入。

- [ ] **Step 4: 运行测试与全工程构建验证**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO`
Expected: PASS。

- [ ] **Step 5: Commit**

```bash
git add FreeKeyApp FreeKeyTests
git commit -m "feat(app): add preset gallery, .kbpack share/import, and keyboard onboarding"
```

---

### Task 8: `FreeKeyApp` — 自由画布可视化 DIY 编辑器、皮肤工作室与实时试打区

**Files:**
- Create: `FreeKeyApp/Views/Editor/EditorViewModel.swift`
- Create: `FreeKeyApp/Views/Editor/KeyboardRendererRepresentable.swift`
- Create: `FreeKeyApp/Views/Editor/FreeCanvasEditorView.swift`
- Create: `FreeKeyApp/Views/Editor/KeyInspectorPanel.swift`
- Create: `FreeKeyApp/Views/Editor/SkinInspectorPanel.swift`
- Create: `FreeKeyApp/Views/Editor/CanvasInspectorPanel.swift`
- Modify: `FreeKeyApp/Views/GalleryView.swift`（连接编辑跳转）
- Test: `FreeKeyTests/EditorViewModelTests.swift`

**Interfaces:**
- Consumes: `KeyboardPreset`, `CanvasKeySpec`, `CanvasAlignmentEngine`（Tasks 1–2）, `InputCoordinator` + `RimeInputEngine` ephemeral mode（Task 4）, `FreeCanvasKeyboardView`（Task 5）, `PresetGalleryStore`（Task 7）
- Produces:
  - `@MainActor @Observable final class EditorViewModel`（持有编辑中 `draft: KeyboardPreset`、层切换 `.main/.symbols/.numbers`、选中键 `selectedKeyID`、磁性吸附开关 `magneticSnapEnabled`、实时对齐线与重叠警告 ID、撤销/重做栈 `undo()`/`redo()`、`moveSelectedKey`/`resizeSelectedKey`、`addCustomKey`/`deleteSelectedKey`、`resetToSafeDefault()`、`setBackgroundImage(_:forLight:)` 自动降采样 ≤ 1290px & ≤ 1MB）
  - `KeyboardRendererRepresentable: UIViewRepresentable`（嵌入同一份 `FreeCanvasKeyboardView`，编辑模式设为 `.editorPreview`，试打模式切换为 `.interactive`）
  - `FreeCanvasEditorView`（完整 DIY 界面：顶部工具条 [返回 / 撤销 / 重做 / 磁吸开关 / 试打模式切换 / 保存并应用] + 中间所见即所得画布含选中框与八向缩放手柄 + 底部三段属性抽屉 [按键 / 皮肤 / 画布]）

- [ ] **Step 1: 编写失败的单元测试 `EditorViewModelTests.swift`**

验证：
- 拖动与缩放按键更新 `draft` 坐标、受最小宽高夹紧，且推入撤销栈；`undo()` / `redo()` 精准恢复；
- `addCustomKey` 与 `deleteSelectedKey` 正确增删并可撤销；
- `resetToSafeDefault()` 恢复至标准 26 键模板且保留当前方案 `id` 与名称；
- `setBackgroundImage` 将 4000x3000 大图自动缩放到宽 ≤ 1290 px、JPEG 体积 ≤ 1 MB。

- [ ] **Step 2: 运行测试确认失败**

Run: `xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey -only-testing:FreeKeyTests/EditorViewModelTests -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' CODE_SIGNING_ALLOWED=NO`
Expected: FAIL。

- [ ] **Step 3: 实现 `EditorViewModel.swift`、全部编辑器视图并接入 `GalleryView.swift`**

关键交互细节：
- **画布叠加层**：在 `KeyboardRendererRepresentable` 上方叠加透明编辑手势层——点击按 `HitTestEngine` 选中按键，单指拖移调用 `CanvasAlignmentEngine` 实时渲染青色对齐参考线并在重叠时以橙色描边警示（不锁死自由度）；四角/四边拖动手柄自由缩放；
- **按键面板 (`KeyInspectorPanel`)**：编辑主标签、主动作、上划/下划/长按标签与动作（含 `.insertText` 短语输入）、单键颜色/圆角/字号覆写、图层置顶/置底（`zIndex`）、新增按键、复制/删除按键；
- **皮肤面板 (`SkinInspectorPanel`)**：浅色/深色预览切换、背景模式（纯色色盘 / 线性渐变 / `PhotosPicker` 选图 + 模糊滑杆 + 暗化遮罩滑杆）、全局按键填充/按下色/透明度/圆角/字号、触感与音效开关；
- **画布面板 (`CanvasInspectorPanel`)**：层切换（主层 / 符号层 / 数字层）、键盘高度滑杆、空隙热区吸附半径滑杆、顶栏快捷按钮开关、横/竖屏宽度预览切换、恢复默认安全布局按钮；
- **实时试打模式**：点击顶部「试打」切换为内置测试文本框 + `.interactive` 渲染核 + 独立临时 `RimeInputEngine`，直接验证真实中文拼音、上下划手势与热区手感。

- [ ] **Step 4: 运行全量包测试 + 模拟器完整测试与启动检查**

Run:
```bash
swift test --package-path Packages/KeyboardCore && \
swift test --package-path Packages/InputEngine && \
swift test --package-path Packages/KeyboardRenderer && \
xcodebuild test \
  -project FreeKey.xcodeproj \
  -scheme FreeKey \
  -destination 'platform=iOS Simulator,id=0ABF6856-30C5-4D70-89BD-46DF1542E955' \
  CODE_SIGNING_ALLOWED=NO
```
Expected: 全部 Swift Package 单测与 `FreeKeyTests` 均 PASS，0 编译错误。

- [ ] **Step 5: Commit**

```bash
git add FreeKeyApp FreeKeyTests
git commit -m "feat(editor): add free-canvas visual DIY editor, skin studio, and live test pad"
```
