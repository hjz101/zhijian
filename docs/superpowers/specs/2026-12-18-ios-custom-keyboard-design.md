# iOS 自由画布可视化 DIY 键盘设计文档

- **日期**：2026-12-18
- **工作区**：`/Users/a138/Desktop/2`
- **项目代号（暂定，架构师决策）**：`FreeKey`
- **规模判定**：完整项目（Project）

---

## 1. 产品意图与背景（Why）

市面上的 iOS 输入法键盘（系统原生、微信、搜狗、百度等）本质上是“固定模板 + 换肤”，用户无法真正按自己的手指习惯、审美品味和输入需求去重构键盘布局、按键大小、手势映射与外观细节。而现有的高自由度开源标杆（如基于 Rime 的「仓输入法 / Hamster」）虽然可定制能力强，但依赖手写 YAML 皮肤和配置文件，普通用户配置门槛极高。

本项目的核心目标，是打造一款**零门槛可视化 DIY、真正“千人千面”的 iOS 原生键盘软件**：
- 普通重度用户在主 App 中即可通过**自由画布**所见即所得地拖拽、缩放、增删按键，配置上下划动行为与完整皮肤外观，零代码完成定制；
- 首版即具备**日常主力可用的 26 键中英拼音输入能力**，同时在底层预留多输入模式接口，支撑后续平滑扩展九宫格、双拼、五笔等输入模式；
- 用户调校好的个人键盘可打包为独立本地文件，直接通过系统分享给他人复刻或二次修改，让每一把键盘在不同人手里呈现出完全不同的形态。

---

## 2. 目标、非目标与反目标

### 2.1 首版目标（Goals — v1）
1. **自由画布可视化编辑器（主 App）**：
   - 支持从内置标准 26 键模板起手（也可复制已有方案），在画布上任意拖拽按键位置、调整宽高、增删按键与顶栏功能键。
   - 内置 4 项自由画布防崩护栏：归一化相对坐标（`0.0 ~ 1.0`）、26 键起手模板、可开关的磁性对齐参考线、空隙最近邻热区吸附。
   - 支持为任意按键配置主行为、上划行为、下划行为与长按行为（如符号、数字、常用短语、光标移动）。
   - 编辑器内内置实时试打区，修改后无需切出 App 即可即时用当前布局与真实中文引擎试打验证。
   - 支持撤销/重做与一键恢复安全默认布局。
2. **外观与皮肤定制（主 App + 扩展同步）**：
   - 背景支持纯色、双色渐变、相册自定义图片 + 可调毛玻璃模糊度与暗化遮罩。
   - 按键支持自定义填充色、按下态颜色、透明度、边框、圆角、字号与上下划副标签样式，支持全局统一设置及单键样式覆写。
   - 独立支持浅色（Light）与深色（Dark）两套配色，随系统外观自动切换。
3. **日常主力级 26 键中英拼音输入与键盘内多方案切换（Keyboard Extension）**：
   - 基于成熟开源引擎 `librime` + 宽松许可（MIT / BSD / CC0）自编译轻量简体拼音词典提供离线 26 键简体中文拼音与英文直输切换，支持候选词栏翻页与顶栏常用操作。
   - 支持在键盘顶栏直接弹出轻量方案切换浮层，快速切换用户在主 App 中保存的多套自定义方案（如“日常 26 键”“单手大键”“常用语键盘”）。
   - 符号与数字采用与主键盘统一的自由画布 `KeyLayer`（`.symbols` / `.numbers`），保持架构一致；Emoji 通过地球键调用系统 Emoji 键盘。
   - 输入引擎采用可插拔协议抽象，为二期接入九宫格、双拼、五笔等输入模式及用户导入外部词库包预留清晰扩展点。
4. **纯离线分享与低隐私阻力**：
   - 单套键盘配置与背景素材打包为 `.kbpack` 离线文件（ZIP 容器），通过系统分享 / AirDrop 导出导入，首版零后端、零账号系统。
   - 不强制开启「允许完全访问」即可完成日常打字、词频学习、键盘内多方案切换、读取主 App 自定义布局与皮肤；震动/音效反馈、剪贴板快捷动作作为可选增强项在用户开启「完全访问」后解锁。

### 2.2 非目标（Non-Goals — v1 明确不做）
- 九宫格、双拼、五笔、笔画、手写、滑行输入（仅预留引擎与布局协议接口，二期实现）。
- 内置独立分类滚动的 Emoji 选择器或非画布分类符号面板（Emoji 走系统切换，符号走自由画布层）。
- 主 App 内的用户自造词/词频管理界面（v1 用户词频完全由键盘扩展本地自动学习）。
- 用户账号系统、云端同步、在线皮肤商店/社区广场。
- 联网 AI 改写、云端联想词或语音转文字。
- iPad 专属分屏/悬浮键盘精调（v1 按归一化坐标做基础等比适配，优先保证 iPhone 竖屏与横屏体验）。
- 面向极客的 Rime 原始 YAML 代码编辑器或 Lua 脚本运行环境。

### 2.3 反目标（Anti-Goals — 即使功能跑通也算失败的情况）
- **真机频繁 OOM 闪退**：Keyboard Extension 内存超限被系统杀掉，导致用户切回系统键盘。
- **冷启动卡顿**：唤起键盘首帧明显延迟（目标 < 100 ms），或快速多指连击吞字/丢键。
- **隐私强迫墙**：未开「完全访问」时键盘白屏、无法打字或无法加载自定义皮肤。
- **调坏不可恢复**：用户把删除键、切换键或所有按键拖重叠/移出画布后，无法正常退出或切回系统键盘，触发 App Store 审核拒审。
- **开源协议传染风险**：引入强传染性 GPL-3.0 代码导致未来无法闭源商业化或上架 App Store。

---

## 3. 技术与平台硬约束

1. **Keyboard Extension 内存红线**：
   - iOS 对键盘扩展施加约 48–70 MB 内存硬上限（随设备与系统版本波动）。
   - **设计预算**：扩展稳态内存控制在 **≤ 40 MB**。禁止在扩展进程内执行 Rime 方案编译/部署（会瞬间飙破 100 MB）；禁止加载未降采样的相册原图作为背景。
2. **冷启动与输入延迟**：
   - 目标首帧按键可绘制时间 **< 100 ms**。优先渲染画布按键 UI，Rime 引擎若尚未热身则在后台串行队列异步初始化（冷启首击中文事件排队等待初始化完成后立即消费，不丢按键）。
3. **App Group 与「允许完全访问（`RequestsOpenAccess`）」沙盒规则**：
   - 主 App 与 Keyboard Extension 共享同一 App Group（如 `group.<team-prefix>.freekey`）。
   - **单向只读同步设计**：无论用户是否开启「允许完全访问」，Keyboard Extension 对 App Group 均坚持**只读访问**（读取主 App 写入的方案库、降采样背景图与预编译 Rime 只读词典），不在 App Group 内执行并发写入，天然免受权限切换影响。
   - **单写者用户词频库（`userdb`）防 LevelDB 锁冲突（架构师决策）**：`librime` 底层使用 LevelDB 持有进程独占锁。为杜绝主 App 与 Keyboard Extension 同时运行时抢锁崩溃或数据损坏，v1 由 Keyboard Extension 作为活体 `userdb` 的**唯一写者**，永久存储于扩展自身沙盒 `Library/Application Support/rime_user/`（不放 `Library/Caches/` 以防系统自动清理），开启或关闭「完全访问」行为完全一致，无 OFF→ON 迁移问题；主 App 编辑器内的实时试打条使用独立临时/内存 `userdb`，与真实词频彻底隔离。
   - **用户手动开启「允许完全访问」后**：解锁按键触感反馈（`UIImpactFeedbackGenerator` / 按键音效）与剪贴板粘贴键。
4. **开源依赖与许可证合规（闭源商业化优先）**：
   - 输入法内核：`librime`（**BSD-3-Clause**，闭源商用友好），通过社区预编译 SwiftPM 包 `ghostflyby/librime-xcframework`（支持 iOS 15.0+）引入，避免手动编译 Boost/LevelDB/Marisa/OpenCC/YAML-cpp 依赖链。
   - 预置中文拼音词库与方案：**彻底规避 GPL-3.0 与 LGPL-3.0**。首版采用宽松开源许可（MIT / BSD / Apache-2.0 / CC0）的原生简体中文词料（如清华 THUNLP MIT 词库及宽松许可简体字表）离线预编译生成轻量 Rime 简体拼音方案与二进制词典（`.table.bin` / `.prism.bin`），原生简体免挂 OpenCC 简繁转换表，显著降低扩展内存占用并消除闭源上架 App Store 的协议合规隐患；同时保留后续让用户手动导入外部词库/方案包的路径。
   - Rime 二进制词典在构建期预编译打包进只读资源，绝不在 Keyboard Extension 进程内执行编译部署。
5. **系统合规与 App Store 审核**：
   - 当 `UIInputViewController.needsInputModeSwitchKey == true` 时，键盘必须提供可用的切换输入法入口（地球键）；若用户在自由画布中误删地球键，渲染层必须自动在顶栏兜底注入切换按钮，防止无法切出键盘导致拒审。
   - 密码框（`isSecureTextEntry == true`）由 iOS 系统自动切回原生键盘；邮箱/URL/ASCII 等 `keyboardType` 自动默认切至英文直输态。
6. **开发环境与平台基线（架构师决策）**：
   - 本机工具链：Xcode 27.2 / Swift 6.4.2（Apple Silicon macOS）。
   - 最低支持版本：**iOS 16.0+**（兼顾 `librime-xcframework` 的 iOS 15+ 要求与现代 SwiftUI `PhotosPicker`、`ShareLink`、`Transferable` 能力，同时简化编辑器实现）。
   - 目标设备：首版以 iPhone 竖屏为主，支持横屏自适应缩放。

---

## 4. 架构方案对比与最终选型

*注：跨端方案（Flutter / React Native / WebView）因内存基线与冷启动延迟均无法通过 iOS Keyboard Extension 红线，前期直接排除。*

| 方案 | 核心思路 | 优势 | 劣势 / 风险 | 结论 |
| :--- | :--- | :--- | :--- | :--- |
| **方案一：独立原生双层架构** | 共享纯 Swift `KeyboardCore` + 单一 UIKit/CoreGraphics 渲染画布（通过 `UIViewRepresentable` 复用进 SwiftUI 主 App 编辑器）+ `librime-xcframework` | 扩展端内存最轻、多指连击与上下划手势最精准；编辑器预览与真实键盘 100% 像素一致；零 GPL 传染风险 | 需独立建设基础键盘生命周期与 Rime Swift 桥接层 | **已选定** |
| **方案二：全 SwiftUI 一体化架构** | 主 App 编辑器与 Keyboard Extension 均用 SwiftUI 渲染按键 + `librime-xcframework` | 代码量最少，无需 UIKit 桥接 | 扩展内 `UIHostingController` 承载 30+ 交互按键与高频候选刷新，多指快速连击易丢事件、手势冲突难控、内存更逼近 OOM 红线 | 放弃 |
| **方案三：Fork 仓输入法（Hamster）二次改造** | 基于 `imfuxiao/Hamster` 复用 Rime 与键盘基建，魔改支持自由画布与可视化编辑器 | 省去早期 Rime 集成与键盘边缘坑踩坑期 | 原架构深度耦合 YAML 皮肤与行列网格，塞入自由画布改动阻力大；历史代码含 **GPL-3.0** 贡献，阻塞未来闭源商用 | 放弃 |

---

## 5. 系统架构设计（方案一详述）

### 5.1 工程与模块划分

采用 **Xcode Workspace / App + Keyboard Extension + 本地 Swift Packages** 结构，严格隔离 UI 渲染、核心数据模型与输入引擎：

```text
FreeKey/
├── Packages/
│   ├── KeyboardCore/        # 纯 Swift：Preset 数据模型、坐标校验、热区算法、.kbpack 编解码、App Group 读写
│   ├── KeyboardRenderer/    # UIKit + CoreGraphics：自由画布渲染引擎、多指触控/上下划识别、候选栏与顶栏
│   └── InputEngine/         # InputMethodEngine 协议 + RimeInputEngine（封装 librime-xcframework）
├── FreeKeyApp/              # 主 App（SwiftUI）：方案库、自由画布可视化编辑器、皮肤设置、试打区、导入导出、引导页
└── FreeKeyExtension/        # 键盘扩展（UIKit UIInputViewController）：极薄胶水层，拼装 Core + Renderer + InputEngine
```

**关键复用设计**：主 App 的自由画布编辑器通过 `UIViewRepresentable` 直接嵌入 `KeyboardRenderer` 的画布视图作为底层渲染面，并在其上方叠加 SwiftUI 编辑操作层（选中框、八方向缩放手柄、磁性对齐参考线、属性检查器）。由此保证“编辑器里看到的外观和热区”与“真键盘实际显示和手感”完全一致，消除双端渲染偏差。

### 5.2 核心数据模型（`KeyboardCore`）

#### 1) 方案根对象 `KeyboardPreset`（版本化 JSON，`schemaVersion: 1`）
- `id: UUID`、`name: String`、`updatedAt: Date`
- `inputModeId: String`（v1 固定 `"zh_pinyin_26"`；二期可扩展 `"zh_pinyin_9"`、`"zh_shuangpin"`、`"zh_wubi"` 等）
- `canvas: CanvasConfig`
  - `portraitHeight: Double`（点高度，范围约束 `180...340 pt`，默认 `228 pt`；不含候选栏）
  - `landscapeHeight: Double`（范围约束 `140...220 pt`，默认 `168 pt`）
  - `snapGapRadius: Double`（空隙热区吸附最大半径，范围 `0...24 pt`，默认 `12 pt`）
  - `topBarHeight: Double`（固定顶栏总高度，默认 `56 pt`，范围 `48...72 pt`——架构师决策：采用固定顶栏防组词时键盘抖动，上 `18 pt` 为拼音预编辑条 `preedit`，下 `38 pt` 空闲时显示自定义工具栏、组词中显示候选词行）
  - `toolbarItems: [ToolbarItemSpec]`（顶栏可定制快捷按钮，如切换方案、收起键盘、语言切换、符号页、剪贴板）
- `layers: [LayerId: KeyLayer]`（至少包含 `.main` 主字母层、`.symbols` 符号层、`.numbers` 数字层；支持按层分别排布，首版编辑器重点开放 `.main` 自由编排，符号/数字层提供标准模板并同样可调）
- `skin: SkinSpec`（包含 `light: ThemePalette` 与 `dark: ThemePalette`）

#### 2) 自由画布按键 `CanvasKeySpec`
- `id: UUID`
- `frame: NormalizedRect`（`x, y, width, height`，均归一化至 `0.0...1.0`，对应画布内容区百分比；校验约束最小宽高 `width >= 0.04, height >= 0.08`，确保手指可点且不丢失）
- `zIndex: Int`（重叠时的渲染与点击优先级）
- `label: String`（主显示文本，支持留空以配合纯图标键）
- `swipeUpLabel: String?`、`swipeDownLabel: String?`（角标提示，可全局开关隐藏保持极简视觉）
- `primaryAction: KeyAction`
- `swipeUpAction: KeyAction?`
- `swipeDownAction: KeyAction?`
- `longPressAction: KeyAction?`
- `styleOverride: KeyStyleOverride?`（单键可选覆写配色、透明度、圆角、字号，实现“某个键特别大/异色”的个性化效果）

#### 3) 按键动作 `KeyAction`
- `.character(String)`：向输入引擎发送字符（英文态直接上屏并输出英文标点，中文态送入 `InputEngine` 由引擎处理拼音组词及中英标点适配如 `，` vs `,`）
- `.insertText(String)`：直接插入固定文本/符号/常用短语（架构师决策：若当前存在未上屏拼音，先自动提交首位候选词再插入字面文本，防止用户上划常用短语或符号时丢掉已打拼音）
- `.backspace`（支持长按连续删除）、`.space`（支持长按左右滑动移动光标）、`.enter`
- `.shift`（大小写 / 锁定）
- `.switchLayer(LayerId)`（主层 / 符号 / 数字）
- `.toggleLanguage`（中 / 英切换）
- `.switchPreset`（在键盘扩展内打开方案切换浮层）
- `.nextKeyboard`（切换系统输入法）
- `.dismissKeyboard`（收起键盘）
- `.moveCursor(Int)`（光标左移/右移）
- `.pasteClipboard`（仅在开启「完全访问」时生效；未开启时轻提示引导）

#### 4) 皮肤模型 `SkinSpec` & `ThemePalette`
- `background`: `.solid(HexColor)` | `.linearGradient(startHex, endHex, angle)` | `.image(assetName, contentMode, blurRadius, dimOpacity)`
- `keyStyle`: `fillColor`、`pressedFillColor`、`textColor`、`subLabelColor`、`borderColor`、`borderWidth`、`cornerRadius`、`fontSize`、`subFontSize`、`shadowEnabled`
- `specialKeyStyle`: 功能键（Shift / Backspace / Enter / Space 等）独立默认样式，可再被单键 `styleOverride` 覆盖
- `candidateBarStyle`: 背景色/透明、候选字色、高亮首选项颜色、候选字号、`preeditTextColor`、`preeditFontSize`（固定顶栏上层拼音预编辑条样式）
- `feedback`: `hapticEnabled`（轻/中/重）、`soundEnabled`（仅在「完全访问」开启时生效）

### 5.3 自由画布触控与热区算法（`HitTestEngine`）

自由画布允许按键之间留白或非对齐排列，普通矩形命中检测会导致打字频发漏按。`HitTestEngine` 采用两阶段确定性命中（纯 Swift，支持完整单元测试）：
1. **直接命中阶段**：将触摸点转为画布坐标，查找所有包含该点的按键矩形；若多个按键重叠，取 `zIndex` 最高者（同 `zIndex` 取中心点更近者）。
2. **空隙热区吸附阶段**：若落点在按键间空隙，计算该点到每个按键矩形边界的最短欧氏距离；若最小距离 ≤ `canvas.snapGapRadius`（默认 12 pt），自动吸附命中最近按键；超过阈值则视为误触空白不触发。

**多指高速连击（Roll-over）与上下划手势状态机（`KeyboardRenderer`）**：
- 使用 `[ObjectIdentifier(UITouch): ActiveTouchState]` 追踪每根手指独立生命周期，禁止使用会阻塞多指的 `UIGestureRecognizer` 挂到每个键上。
- `touchesBegan`：立即高亮按键视觉态；若上一根手指仍按在另一个普通字符键上且尚未滑动，**立即结算上一键的点击输出**（解决双拇指快打时吞字/顺序错乱）。
- `touchesMoved`：计算纵向位移 `dy`；当 `|dy| >= swipeThreshold`（默认 22 pt，且纵向分量大于横向分量）时，视觉态切换为对应上划/下划预览标签。
- `touchesEnded`：按最终手势方向（点击 / 上划 / 下划）分发 `KeyAction`。
- 特殊长按：删除键长按触发加速连删；空格键长按后横向拖动通过 `UITextDocumentProxy.adjustTextPosition(byCharacterOffset:)` 精准移动光标。

### 5.4 可插拔输入引擎设计（`InputEngine`）

```swift
public protocol InputMethodEngine: AnyObject {
    var modeId: String { get }
    var isChineseActive: Bool { get set }
    func prepareIfNeeded() async throws
    func processKey(_ key: EngineKeyInput) -> EngineOutput
    func selectCandidate(at index: Int) -> EngineOutput
    func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem]
    func clearComposition()
    func releaseTransientMemory()
}
```

- **v1 实现（`RimeInputEngine`）**：
  - 封装 `librime` C API（`RimeSetup` / `RimeInitialize` / `RimeCreateSession` / `RimeProcessKey` / `RimeGetContext` / `RimeGetCommit`），所有调用封装在单一串行执行上下文，杜绝多线程竞争崩溃。
  - **资源路径与单写者策略**：
    - 共享只读数据（构建期预编译的宽松许可简体 `.table.bin` / `.prism.bin` / schema）：只读加载自扩展内置 Bundle（后续用户导入外部方案包时可优先读 App Group 只读目录）。
    - 用户可写数据（`userdb`）：Keyboard Extension 固定指向扩展自身沙盒 `Library/Application Support/rime_user/`，作为唯一写者持久化学习词频；主 App 试打条仅使用临时目录/内存隔离实例，绝不跨进程抢占 LevelDB 锁。
  - **内存防线**：监听 `didReceiveMemoryWarning()`，主动调用 `releaseTransientMemory()` 清理候选缓存与非活跃图片缓存。
- **二期扩展预留**：新增九宫格（T9 键码映射）、双拼（Rime 方案切换）或五笔时，只需新增对应 `InputMethodEngine` 配置/实现与默认 `KeyboardPreset` 模板，无需改动自由画布编辑器和渲染层。

### 5.5 自由画布可视化编辑器与护栏（`FreeKeyApp`）

1. **上手流程（拒绝白板恐惧）**：
   - 首页展示内置精选模板（如「标准极简 26 键」「大键防误触」「单手偏右」「透明相册风」）+ 用户的个人方案列表。
   - 点击“新建/编辑”默认从所选模板复制进入编辑器，用户立刻有完整可用键盘可微调，也可清空或逐键重排。
2. **画布交互体验**：
   - 选中按键弹出高亮边框与四角/四边缩放手柄；单指拖动位置，拖手柄缩放尺寸。
   - **磁性对齐（默认开启，顶部工具栏一键开关）**：拖动/缩放时自动检测与其他按键的左/中/右/顶/底边对齐及等距间距，绘制细参考线并轻吸附（阈值 4 pt）。
   - **自由叠加支持**：允许用户按意图错位或叠放，提供图层上下移（`zIndex`）与防重叠警示提示（不强制锁死自由度）。
   - **底部属性面板（分段抽屉）**：
     - 「按键」：改显示字、主动作、上划/下划/长按动作、单键样式、复制/删除按键、新增自定义按键。
     - 「皮肤」：背景（色盘/渐变/相册选图 + 模糊滑杆 + 暗化滑杆）、按键全局配色/圆角/透明度/字号、浅色/深色预览切换。
     - 「画布」：键盘高度滑杆、空隙热区吸附半径滑杆、顶栏快捷按钮开关、横屏自适应预览切换。
   - **实时试打条**：编辑器顶部或切屏开关提供原生 `UITextField`，直接用当前正在编辑的画布 + `RimeInputEngine` 试打中文，改完立刻感知手感和误触率。
3. **多方案库同步与键盘内切换机制（支持无「完全访问」运行）**：
   - 主 App 将整个方案库同步至 App Group 共享目录 `presets/`：包含 `library_index.json`（记录全部已保存方案的 `id` / `name` / `updatedAt`、主 App 最近一次点击应用的 `appliedPresetId` 及单调递增序号 `applySequence`），以及每个方案独立子目录 `presets/<uuid>/preset.json` 与降采样后的背景图（单图按设备最大屏宽裁剪，控制体积）。删除方案时同步清理孤儿目录。
   - Keyboard Extension 在 `viewWillAppear` 读取 `library_index.json`（只读，无需「完全访问」）：
     - 扩展自有 `UserDefaults` 记录 `extensionSelectedPresetId` 与 `lastSeenApplySequence`。
     - 若 App Group 中的 `applySequence > lastSeenApplySequence`（说明用户在主 App 新点了“应用”），则采纳 `appliedPresetId` 并更新 `lastSeenApplySequence`；否则优先沿用 `extensionSelectedPresetId`（若该方案已被删除则回退到 `appliedPresetId` 或内置默认模板）。
   - 点击键盘顶栏「切换方案」按钮时，`KeyboardRenderer` 在画布上方弹出轻量覆盖浮层列出所有已同步方案，点选即切换并写入扩展自有 `UserDefaults`，即刻生效且与只读 App Group 无任何冲突。

### 5.6 离线方案包 `.kbpack` 导入导出

- **文件格式**：标准 ZIP 压缩包，自定义后缀 `.kbpack`（注册为自定义 Document Type / UTType），内含：
  - `manifest.json`（包版本、创建时间、作者备注、校验信息）
  - `preset.json`（完整 `KeyboardPreset`）
  - `assets/bg_light.jpg`、`assets/bg_dark.jpg`（可选，导出时自动限制分辨率 ≤ 1290 px 宽、单图 ≤ 1 MB）
- **导入安全校验（信任边界）**：
  - 严格限制解压总大小上限（如 ≤ 5 MB）与路径遍历防护（拒绝 `../` 绝对或逃逸路径）。
  - JSON Schema 版本检查与字段边界裁剪（非法坐标/负宽高/超限高度自动夹紧到合法区间，无法解析则拒绝导入并明确报错）。
  - 导入后作为新草稿进入方案库预览，不直接覆盖用户当前正在使用的键盘。

---

## 6. 决策归属与留给实现者的空间

### 6.1 用户已明确的决策
- 产品定位：面向普通重度用户的**零门槛可视化 DIY iOS 键盘**（方向 A），核心卖点为“千人千面”。
- 输入模式首版边界：先做 **26 键中英拼音**（接 `librime`），预留多模式接口给二期九宫格/双拼/五笔。
- 闭源商业化与词库合规：**闭源商用优先**——采用宽松许可（MIT / BSD / CC0）原生简体语料自编译轻量 Rime 词典，彻底规避 GPL/LGPL 风险且免 OpenCC 降内存，预留用户自行导入外部词库扩展点。
- 键盘内多方案切换：**首版支持**在键盘顶栏直接弹出轻量浮层切换多套个人方案。
- 符号与 Emoji 策略：符号/数字走统一自由画布 `KeyLayer`，不内置独立 Emoji 面板（通过地球键切系统 Emoji 键盘）。
- 键位编辑模型：**自由画布拼装**（任意拖放位置、缩放宽高、增删按键），而非死板行列网格。
- 首版定制清单与分享策略：结构/手势 + 外观皮肤 + 本地方案包分享，不做账号和在线社区。
- 技术架构选型：**方案一**（独立原生双层架构：共享 `KeyboardCore` + 单一 UIKit 渲染核复用进 SwiftUI 编辑器 + `librime-xcframework`）。

### 6.2 架构师替你拍板的默认项（请审阅，不满意可改）
1. **4 条自由画布护栏默认开启**：归一化相对坐标、26 键模板起手、磁性对齐参考线（可一键关闭）、空隙最近邻热区吸附。
2. **单写者 `userdb` 防 LevelDB 锁冲突**：v1 不做主 App 词典管理页；Keyboard Extension 独占 `Library/Application Support/rime_user/` 持久化学习词频（无论是否开「完全访问」均可用且防系统清理）；主 App 试打条用独立临时/内存实例。
3. **固定 56 pt 顶栏承载拼音预编辑 + 候选栏**：上 18 pt 固定显示拼音预编辑串（`preedit`），下 38 pt 切换工具栏/候选词，避免输入时键盘高度跳动引起宿主 App 抖动。
4. **组词中 `.insertText` 自动先上屏首位候选词**：点击或上划自定义短语/固定符号时，先提交当前未完成拼音再插入字面文本，避免丢字；普通 `.character` 标点交由 `InputEngine` 适配中英文标点。
5. **无「完全访问」下的多方案切换冲突规则**：扩展内切换存入扩展自有 `UserDefaults`，通过主 App 维护的 `applySequence` 单调版本号解决“主 App 新点应用”与“键盘内手动切换”的优先级，App Group 始终保持对扩展只读。
6. **最低系统版本 iOS 16.0+**：兼顾 `librime-xcframework`（iOS 15+）与现代 SwiftUI 编辑器能力，减少老版本兼容代码。
7. **地球键自动兜底机制**：用户若在画布删除切换输入法键，扩展在 `needsInputModeSwitchKey == true` 时自动于顶栏补位，避免 App Store 拒审。
8. **`.kbpack` 离线包采用 ZIP 封装并做 5 MB 上限与路径穿越校验**，确保背景图随配置一并分享且无安全风险。

### 6.3 留给实现者（Builder）自行决定的细节
- 具体工程管理工具选择（直接维护 `.xcodeproj` 或用 XcodeGen 生成）。
- `KeyboardRenderer` 内部具体采用 `CALayer` 子树还是自绘 `CoreGraphics` + 局部脏区重绘（只要满足扩展冷启 < 100 ms 与稳态内存 ≤ 40 MB）。
- 内置 3–4 套默认主题配色与起手模板的视觉细节（色值、字体、图标选用 SF Symbols）。
- 候选栏翻页交互具体采用横向连续滚动 `UICollectionView` 还是展开全屏候选网格。
- 单元测试的具体断言组织方式（但必须覆盖：`KeyboardPreset` 编解码与边界夹紧、`HitTestEngine` 直接命中/重叠优先级/空隙吸附、`.kbpack` 安全性校验、`RimeInputEngine` 基本拼音上屏）。
