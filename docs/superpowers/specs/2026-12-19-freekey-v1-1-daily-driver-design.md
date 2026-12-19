# FreeKey v1.1（阶段 1：日常主力手感与效率跃升）设计文档

- **日期**：2026-12-19
- **基线提交**：`main` @ `6c257f9`（FreeKey v1.0 + iOS 26 候选栏边缘模糊修复）
- **规模判定**：完整阶段项目（Project，4 阶段路线图中的第 1 阶段）

---

## 1. 目标与背景（Why）

FreeKey v1.0 已在真机（iOS 26 全面屏 iPhone，免费自签 IPA）跑通自由画布 DIY、离线 26 键拼音与 `.kbpack` 分享，但真机实测暴露出 3 个影响“主力日用”的核心短板：
1. **词库偏瘦**：内置基础词库主要来自多音字表，缺少高频日常词（如打 `d h` 优先出「大海/大寒」而非「电话/对话」），且无法导入用户偏好的外部 Rime 词库。
2. **真机交互细节欠打磨**：全面屏底部已有系统地球键，画布底行 🌐 键重复占格；缺少适配任意自由画布的单手快速切边；音效仅支持系统单调按键音。
3. **效率短板**：高频重复文本（常用回复、邮箱地址、Prompt 模板）与剪贴板历史缺少顶栏一键浮层。

v1.1 目标是在**严守 40 MB 扩展内存红线、兼容无付费开发者账号免费自签 IPA、保持 v1.0 方案完全向后兼容**的前提下，一次性补齐上述日常主力体验。

---

## 2. 范围界定（Goals / Non-Goals / Anti-Goals）

### 2.1 本阶段目标（Goals — v1.1）
1. **高频 MIT 简体词库扩容 + 主 App 外部 Rime 词库/方案导入**：
   - 内置词库融合 `fxsjy/jieba`（MIT）高频词频表与 `mozillazg`（MIT）字/词拼音表，精选前 ~65,000 高频简体词，预编译产物体积控在 **≤ 8 MB**，日常词（如 `电话`、`对话`、`今天`、`谢谢`、`手机`、`键盘`）首页直出。
   - 主 App 新增「词库管理」页面，支持导入外部 `.zip` Rime 方案/词库包，在**主 App 进程内编译**为只读二进制写入 App Group，Keyboard Extension 只读挂载并支持异常自动回退内置词库。
2. **全面屏去重 🌐 键 + 通用单手模式 + 自定义机械轴音效**：
   - 全面屏（`needsInputModeSwitchKey == false`）下自动把画布里的冗余 `.nextKeyboard` 键无缝替换为逗号键（中文 `，`/上划 `。`，英文 `,`/上划 `.`），不留空洞，且可在画布设置里关闭。
   - 通用单手模式：通过顶栏/按键切换 `关闭 / 右手 / 左手`，自动将**任意**自定义自由画布在竖屏下等比压至 82% 宽贴边，并在对侧展示 18% 侧边还原/换边栏；状态存扩展自有 `UserDefaults`，免「完全访问」。
   - 自定义机械轴音效：内置 4 套轻量合成 WAV（青轴 `mechanicalClick`、闷轴 `mechanicalThock`、打字机 `typewriter`、轻弹 `softPop`，单文件 < 15 KB）+ 原生系统音 `system`，走 `AudioServicesPlaySystemSound` 低内存播放，皮肤设置支持实时试听。
3. **顶栏常用语 / Prompt 模板浮层**：
   - 主 App 提供「常用语」管理（新增、编辑、删除、分类、内置 4 条示范项），原子写入 App Group `snippets.json`。
   - 键盘扩展只读加载（**无需开启「完全访问」**），点顶栏/按键呼出浮层，点选即通过 `.insertText` 上屏（组词中自动先提交首位候选词）。
4. **剪贴板历史浮层**：
   - 键盘扩展内提供独立剪贴板历史浮层，持久化于扩展自身 `Library/Application Support/clipboard_history.json`（上限 30 条，支持置顶、单条删除、清空未置顶、重复去重提前）。
   - 采用**用户显式点击抓取**策略（打开浮层点「抓取当前剪贴板」或「抓取并粘贴」时读取 `UIPasteboard.general.string`），杜绝每次呼出键盘触发 iOS 26 系统粘贴横幅骚扰。
5. **合规补齐**：为双目标 `PrivacyInfo.xcprivacy` 补充 `ProcessInfo.systemUptime` 对应的 `NSPrivacyAccessedAPICategorySystemBootTime`（`35F9.1`）。

### 2.2 非目标（Non-Goals — 留给 v1.2–v1.4）
- 九宫格、双拼、五笔多输入模式（v1.2）。
- 编辑器框选多键批量对齐与组件库、离线二维码/口令分享（v1.2）。
- iOS 26 Liquid Glass 按键材质、单键贴图、按下波纹动效（v1.3）。
- 主 App 用户词频管理页、BYOK AI 改写/翻译键、全量 `.freekeybackup` 备份包（v1.4）。
- 后台轮询或 `viewWillAppear` 静默监听系统剪贴板。

### 2.3 反目标（Anti-Goals）
- 扩展进程内触发 Rime 编译/部署导致瞬时 OOM 闪退。
- 每次弹出键盘触发 iOS 26 蓝色系统「从 XX 粘贴」弹窗。
- 使用 `AVAudioEngine` 抢占后台音乐/微信语音焦点或额外吃掉 8–15 MB 内存。
- 破坏已有 v1.0 `preset.json` / `.kbpack` 的向后兼容解码。
- 任何新增 `UIScrollView` 忘记关闭 iOS 26 `UIScrollEdgeEffect` 导致文字模糊。

---

## 3. 硬约束（沿用并扩展 v1.0）

1. **平台与构建**：iOS 26.0+，Xcode 27.2 / Swift 6.4.2，无付费 Apple 开发者账号（必须支持无签名 Release `.ipa` 自签安装）。
2. **内存与性能**：Keyboard Extension 稳态内存 **≤ 40 MB**，首帧绘制 **< 100 ms**。内置编译后 `RimeData/` **≤ 8 MB**；外部导入词库编译后单包挂载上限 **≤ 20 MB**（超限拒绝挂载并提示用户）。
3. **开源许可合规**：全栈内置代码与词库严禁 GPL/LGPL；新增 `fxsjy/jieba`（MIT）需把完整 MIT 许可写入 `THIRD_PARTY_LICENSES.md`；4 套机械轴音效为本地 Python/Swift 合成原始 PCM WAV，零第三方版权。用户自行在设备上导入的外部 Rime 包属于用户自带数据，不随 App 分发。
4. **沙盒与单写者**：
   - App Group（`group.com.freekey.app`）继续保持**主 App 写、扩展只读**（`presets/`、`snippets.json`、`rime_custom/`）。
   - 扩展私有状态全部写扩展自身沙盒：`Library/Application Support/rime_user/`（Rime 活体 `userdb`）、`Library/Application Support/clipboard_history.json`（剪贴板历史）、`UserDefaults.standard`（单手模式与扩展选中方案）。
5. **向后兼容**：`KeyboardPreset.schemaVersion` 保持 `1`；`CanvasConfig`、`FeedbackConfig`、`KeyAction`、`ToolbarItemKind` 新增字段全部采用 `decodeIfPresent` 默认值，v1.0 已存方案与 `.kbpack` 无缝解码。
6. **iOS 26 视觉规范**：所有键盘扩展内新增 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)` 关闭四边软模糊。

---

## 4. 架构方案对比与选型

| 方案 | 核心策略 | 优势 | 权衡 | 结论 |
| :--- | :--- | :--- | :--- | :--- |
| **方案 A：低内存零骚扰增量架构** | `jieba` MIT 精选 6.5 万词 + 主 App 预编译外部 Rime + `AudioServicesPlaySystemSound` 合成短 WAV + 显式抓取剪贴板 + 复用轻浮层 | 扩展内存增量 < 5 MB，零新增第三方库，无粘贴弹窗骚扰，不打断音乐，兼容免费自签 IPA | 剪贴板需在浮层点按钮抓取而非静默后台录 | **已选定** |
| **方案 B：全量词库 + 后台静默剪贴板 + `AVAudioEngine`** | 塞 35 万全量词 + `viewWillAppear` 自动读剪贴板 + `AVAudioEngine` 多轨混音 | 自动感稍强 | 每次呼出键盘弹 iOS 粘贴横幅；`AVAudioEngine` 吃 8–15 MB 且抢音频焦点；35 万词易撞 40 MB OOM | 放弃 |

---

## 5. 模块详细设计

### 5.1 高频 MIT 简体词库升级与外部 Rime 导入

#### 1) 内置 MIT 词库升级（`Scripts/build_mit_pinyin_dict.py`）
- 数据源（全部 MIT 许可）：
  - `fxsjy/jieba` `jieba/dict.txt`（真实中文语料词频）
  - `mozillazg/phrase-pinyin-data` `pinyin.txt`（多音字词组精确注音）
  - `mozillazg/pinyin-data` `pinyin.txt`（单字注音）
- 构建管线：
  1. 保留全量常用简体单字（GB2312 一级 + 高频二级）并用 `jieba/dict.txt` 单字词频赋予真实权重（彻底解决 `lv` 找不到 `绿` 等同权重排序问题）。
  2. 从 `jieba/dict.txt` 筛选长度 2–4 字、全简体汉字的词条，按词频降序取前 **65,000** 条；优先用 `mozillazg/phrase-pinyin-data` 匹配多音字读音，未命中则按单字首选读音拼接，剔除无法注音词条。
  3. 经 `RimeDictCompiler` 离线预编译输出至 `FreeKeyExtension/Resources/RimeData/`，产物硬限制 **≤ 8 MB**（替换原 1.73 MB 瘦词库），同时补充高频测试断言（`dh` → `电话`/`对话`，`jintian` → `今天`，`xiexie` → `谢谢`，`lv` → `绿` 在首页）。

#### 2) 外部 Rime 词库/方案导入（主 App 编译、扩展只读）
- **数据层（`KeyboardCore` — `RimePackStore`）**：
  - 目录结构：`AppGroup/rime_custom/` 下保存 `rime_index.json`（`activePackId: UUID?`、`version: UInt64`、`packs: [RimePackSummary]`，`activePackId == nil` 表示使用内置 MIT 词库）及各已编译方案目录 `rime_custom/<uuid>/`（内含只读 `.schema.yaml`、`default.yaml`、`.table.bin`、`.prism.bin` 等编译产物）。
  - `RimePackSummary(id: UUID, name: String, schemaId: String, compiledSizeBytes: Int64, importedAt: Date)`。
- **导入与编译管线（`InputEngine` — `RimePackImporter`）**：
  - 支持两种常见导入形态（通过 `.fileImporter` 选择 `.zip` 或单个 `.dict.yaml`）：
    1. **完整 Rime 方案 `.zip`**：含至少一个 `*.schema.yaml` 及词典/可选 `opencc/`、`lua/` 文件。安全边界：复用 `ZIPFoundation` 流式解压，解压上限 **≤ 30 MB**，严格拒绝路径穿越 `../`、绝对路径、反斜杠、symlink。支持一层嵌套根目录自动剥离；若缺少 `default.yaml` 自动合成最小 `default.yaml` 指向检测到的主 `schema_id`；并自动写入 `default.custom.yaml` 屏蔽 `,`/`.` 翻页键位，防止劫持全面屏逗号替代键。
    2. **纯词典 `.dict.yaml`（或仅含 `.dict.yaml` 的 `.zip`）**：自动包裹生成一份复用内置简体配置的 `freekey_custom.schema.yaml`（`translator/dictionary` 指向该词典名）+ 最小 `default.yaml`，再送入编译，让用户导入单个自定义词表也能开箱即用。
  - **进程内单实例协调与产物校验**：编译通过 `RimeRuntime` 的独占串行维护入口 `compilePack(sourceDir:outputDir:)` 执行——在主 App 串行队列中先安全释放当前可能活跃的试打 session，再执行 `RimeInitialize` + `start_maintenance(true)` + `join_maintenance_thread()` + `finalize()`。解析实际编译产出目录中所有 `.bin`（不硬编码假设 `<schemaId>.table.bin`，兼容 `translator/dictionary` 与 `schema_id` 不同的方案）及运行时必需的 `.yaml` / `opencc/` / `lua/`，校验总大小 **≤ 20 MB**，并用临时 session 跑一次 `a` 键探针确认产生有效候选后，再原子写入 `AppGroup/rime_custom/<uuid>/` 与 `rime_index.json`；任何环节失败立即回滚并提示明确错误，绝不写入坏包。
- **扩展与主 App 试打只读挂载（`FreeKeyExtension` & `FreeKeyApp`）**：
  - `KeyboardViewController` 启动与 `viewWillAppear` 时读取 `rime_index.json` 的 `version`：若与上次不同则切至目标 `sharedDataDir`（`activePackId == nil` 用内置 `Bundle/RimeData`，非空用 `AppGroup/rime_custom/<id>/`）并重建 `RimeInputEngine`。
  - 主 App 编辑器内 `LiveTestSession` 同样优先挂载当前激活的外部词库（仍使用独立临时 `userDataDir`），方便用户在导入后直接在 App 内试打验证。
  - 挂载外部包失败或超 20 MB 时自动降级回内置 MIT 词库，并在顶栏弹出一次性轻提示「外部词库加载失败，已回退内置词库」。

### 5.2 全面屏去重 🌐 键、通用单手模式与机械轴音效

#### 1) 全面屏自动去重 🌐 键
- `CanvasConfig` 新增 `autoHideRedundantGlobe: Bool = true`（`decodeIfPresent` 默认 `true`）。
- 在 `FreeCanvasKeyboardView` 渲染与命中前计算有效按键列表 `effectiveLayerKeys`：
  - 当 `renderMode == .interactive`、`preset.canvas.autoHideRedundantGlobe == true` 且 `needsInputModeSwitchKey == false` 时，按当前层将 `primaryAction == .nextKeyboard` 的按键原地替换为高频实用键（保留原 `id` 与 `frame` 不留空洞）：
    - `.main` 主层：逗号键（显示 `isChineseActive ? "，" : ","`、主动作 `.character(",")`、上划副标 `isChineseActive ? "。" : "."`、上划动作 `.character(".")`）；
    - `.symbols` 符号层：顿号/斜杠键（中文 `、` / 英文 `/`）；
    - `.numbers` 数字层：`00` 键（`.insertText("00")`，避免与 `.numbers` 已有 `,`/`.` 重复）。
  - 在编辑器预览模式（`.editorPreview`）下保持显示原始 🌐 键，用户可自由编辑；画布检查器 `CanvasInspectorPanel` 新增「全面屏自动隐藏地球键（替换为逗号）」开关。

#### 2) 通用单手模式（适配所有自由画布）
- `KeyboardCore` 新增：
  - `OneHandedMode: String, Codable, Hashable, Sendable`（`.off`, `.left`, `.right`）
  - `KeyAction.toggleOneHanded`
  - `ToolbarItemKind.oneHandedMode`（标题 `"单手"`，图标 `"hand.point.up.left"`，加入 `ToolbarItemSpec.defaultItems` 或用户可在画布面板开关；默认启用）
- `FreeCanvasKeyboardView` 布局计算：
  - 新增 `oneHandedMode: OneHandedMode` 与 `onChangeOneHandedMode: ((OneHandedMode) -> Void)?`。
  - 仅在竖屏（`bounds.width <= 500`）且 `oneHandedMode != .off` 时生效（横屏自动按 `.off` 全宽渲染，避免键盘过窄）：
    - 顶栏（`KeyboardTopBarView`）保持全宽，确保候选词可读性不受损；
    - 按键画布区宽度缩至 `floor(bounds.width * 0.82)`，`.right` 贴右、`.left` 贴左；`HitTestEngine` 与渲染均以该缩窄后的 `keyAreaFrame` 计算，100% 精准命中；
    - 剩余 `18%` 对侧区域展示轻量侧边栏 `OneHandedSideRailView`（两个大触控按钮：顶部「全宽还原」`arrow.left.and.right`、中部「切换左/右手」`arrow.left`/`arrow.right`）。
- 扩展持久化：点击 `.toggleOneHanded` 按 `.off → .right → .left → .off` 循环（或点侧边栏直达），写入扩展自有 `UserDefaults.standard`（`extensionOneHandedMode`），免「完全访问」。

#### 3) 自定义机械轴按键音效
- `FeedbackConfig` 新增 `soundProfile: SoundProfile = .system`（`decodeIfPresent` 默认 `.system`），枚举值：
  - `.system`（系统原生 `UIDevice.current.playInputClick()`）
  - `.mechanicalClick`（青轴清脆咔哒）
  - `.mechanicalThock`（麻将音低沉闷轴）
  - `.typewriter`（老式打字机清脆金属感）
  - `.softPop`（轻柔气泡）
- 资源与播放器（`KeyboardRenderer` — `KeySoundPlayer`）：
  - 使用构建期确定性脚本生成 4 个 44.1 kHz / 16-bit 单声道短 WAV 文件（每个 25–45 ms、< 15 KB，放在 `Packages/KeyboardRenderer/Sources/KeyboardRenderer/Resources/Sounds/`），零外部版权争议。
  - `KeySoundPlayer` 懒加载注册 `AudioServicesCreateSystemSoundID`（首次播放对应音色时才注册，不触发冷启动开销；收到 `didReceiveMemoryWarning()` 或 `deinit` 时调用 `AudioServicesDisposeSystemSoundID` 释放）。
  - 仅在 `hasFullAccess && preset.skin.feedback.soundEnabled` 时播放；主 App `SkinInspectorPanel` 增加音色选择器与「试听」按钮（主 App 内不受 `hasFullAccess` 限制，随时可试听）。

### 5.3 常用语 / Prompt 模板浮层

- **数据模型与存储（`KeyboardCore`）**：
  - `SnippetItem(id: UUID, title: String, content: String, category: String, updatedAt: Date)`
  - `SnippetStore(rootDirectory: URL)`：原子读写 `snippets.json`（主 App 写 App Group，扩展只读，**免「完全访问」**）。
  - 内置 4 条可删改示例（如「邮箱模板」「收货地址」「礼貌回复」「AI 润色 Prompt」），仅首次为空时初始化。
- **动作与顶栏**：
  - `KeyAction.openSnippets`、`ToolbarItemKind.snippets`（标题 `"常用语"`，图标 `"text.quote"`，默认启用）。
- **主 App UI（`FreeKeyApp` — `SnippetsView`）**：
  - 从 `GalleryView` 顶栏/入口进入，支持按分类筛选、新增/编辑/删除常用语，修改即刻原子同步至 App Group。
- **键盘浮层（`KeyboardRenderer` — `SnippetOverlayView`）**：
  - 复用 `PresetSwitcherOverlayView` 视觉规范（暗/浅色自适应 + 关闭 `UIScrollEdgeEffect` 防模糊），展示标题与两行内容预览；点击任意条即通过 `onKeyAction?(.insertText(item.content))` 上屏（组词中自动先提交首位候选词）并关闭浮层。

### 5.4 剪贴板历史浮层

- **数据模型与存储（`KeyboardCore`）**：
  - `ClipboardEntry(id: UUID, text: String, isPinned: Bool, capturedAt: Date)`
  - `ClipboardHistoryStore(fileURL: URL, maxEntries: Int = 30)`：持久化在扩展自有沙盒 `Library/Application Support/clipboard_history.json`（永不写 App Group）。
  - 规则：
    - `record(_ text: String)`：忽略全空白字符串、单条文本截断保护（上限 4,000 字符防单条撑爆 JSON）；若已存在相同文本则更新时间并置顶（保留其 `isPinned` 状态）；超 30 条时优先淘汰最旧的**未置顶**条目（若全置顶则淘汰最旧一条）。
    - 排序：置顶项按时间倒序在前，未置顶项按时间倒序在后。
    - 支持 `togglePin(id:)`, `delete(id:)`, `clearUnpinned()`。
- **动作与顶栏（含 v1.0 已存方案平滑升级）**：
  - `KeyAction.openClipboardHistory`、`ToolbarItemKind.clipboardHistory`（标题 `"剪贴板"`，图标 `"list.clipboard"`）。
  - `ToolbarItemSpec.defaultItems` 完整包含全部 10 种 `ToolbarItemKind`（6 项默认启用：`switchPreset / snippets / clipboardHistory / oneHandedMode / toggleLanguage / dismissKeyboard`；4 项默认关闭：`symbolsLayer / numbersLayer / pasteClipboard / nextKeyboard`）。
  - **v1.0 平滑迁移规则**：解码 `CanvasConfig` 时，若 `toolbarItems` 中同时缺失 v1.1 的 3 个新类型（`.snippets` / `.clipboardHistory` / `.oneHandedMode`），自动一次性补齐这 3 项（默认启用）且保留用户原有各项顺序与开关状态；同时 `CanvasInspectorPanel` 始终补齐展示全部 10 种开关，确保用户可随时关闭或恢复任意按钮，关闭后持久化 `isEnabled = false` 不再重复自动添加。
  - 注：现有 4 套 `StarterTemplates`（含 `oneHandedRight()` 固定单手模板）全部保留不破坏既有测试，通用单手模式默认 `.off`，用户按需在任意模板上启用。
- **键盘浮层（`KeyboardRenderer` — `ClipboardOverlayView`）**：
  - 顶部操作行：「抓取当前剪贴板」按钮 + 「清空」按钮（仅清未置顶）+ 关闭按钮。
  - 点击「抓取当前剪贴板」：若 `hasFullAccess == false`，在顶栏显示原权限轻提示 `"请在系统设置中开启完全访问以使用剪贴板"`；若 `hasFullAccess == true`，读取 `UIPasteboard.general.string`，写入 `ClipboardHistoryStore` 并立即刷新列表（若剪贴板为空则轻提示「当前剪贴板无文本」）。
  - 点击列表任意项：立即通过 `.insertText(entry.text)` 上屏并关闭浮层；每行右侧提供「置顶/取消置顶」与「删除」小按钮。

---

## 6. 决策归属与留给实现者的空间

### 6.1 用户已明确决策
- 4 阶段顺序：**阶段 1 (v1.1) → 阶段 2 (v1.2) → 阶段 3 (v1.3) → 阶段 4 (v1.4)**，本设计覆盖阶段 1。
- 无付费 Apple 开发者账号（必须支持无签名自签 `.ipa` 流畅运行）。
- 阶段 1 选型：**方案 A**（低内存零骚扰增量架构：MIT 6.5 万高频词库 + 主 App 编译外部 Rime + 全面屏去重 🌐 替逗号 + 通用 82% 单手模式 + 4 套合成短 WAV 机械轴音效 + 常用语与显式抓取剪贴板浮层）。

### 6.2 架构师拍板的默认项（请审阅，不满意可改）
1. **内置与外部词库策略**：内置取 `jieba/dict.txt` 前 65,000 高频 2–4 字简体词 + 全量常用单字（预编译 **≤ 8 MB**）；外部导入同时支持完整 Rime 方案 `.zip`（自动补齐缺失 `default.yaml` 并屏蔽移动端 `,`/`.` 翻页冲突）与单个 `.dict.yaml` 词表（自动套用内置 schema 编译），解压上限 **≤ 30 MB**、编译挂载上限 **≤ 20 MB**，且主 App 试打区同步支持挂载当前激活的外部词库。
2. **全面屏 🌐 替代键（全 3 层覆盖）**：`.main` 替逗号（`，`/上划 `。`）、`.symbols` 替 `、`（英文 `/`）、`.numbers` 替 `00`，可在画布设置关闭还原。
3. **顶栏平滑升级与全 10 项可控**：`ToolbarItemSpec.defaultItems` 收录全部 10 种顶栏项（6 启 4 闭），解码 v1.0 老方案时自动一次性追加 v1.1 的 3 个新按钮（`常用语 / 剪贴板 / 单手`）避免升级后找不到新功能，之后若用户手动关闭则保持关闭；4 套内置起手模板全部保留。
4. **剪贴板历史上限与单条保护**：最多保留 **30 条**，单条上限 **4,000 字符**，存扩展自身 `Library/Application Support/clipboard_history.json`，且仅在打开浮层点击抓取时读取系统剪贴板。
5. **机械轴音效**：4 套本地确定性合成 WAV（< 15 KB/个），走 `AudioServicesPlaySystemSound`，仅在开启「完全访问」+ 音效开关时播放；主 App 皮肤设置支持试听。
6. **合规补齐**：顺手给双目标 `PrivacyInfo.xcprivacy` 补齐 `NSPrivacyAccessedAPICategorySystemBootTime`（`35F9.1`）。

### 6.3 留给实现者（Builder）自行决定的细节
- 合成 4 套 WAV 音效的具体滤波/包络参数（只要听感区分明显、无爆音、单文件 < 15 KB）。
- `GalleryView` 中「常用语」与「词库管理」入口采用顶栏按钮还是分组卡片入口（以清晰简洁、不拥挤为准）。
- `SnippetOverlayView` 与 `ClipboardOverlayView` 复用公共浮层卡片底座的具体类组织方式（必须共享暗/浅色样式与 `disableScrollEdgeEffects`）。
- 外部 Rime `.zip` 解压嵌套目录剥离与多 schema 展示细节（但必须通过路径穿越、30 MB 解压上限、20 MB 编译上限与损坏回退测试）。
