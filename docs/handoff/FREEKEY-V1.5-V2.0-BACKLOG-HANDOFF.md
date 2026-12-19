# FreeKey v1.5 – v2.0 未实现功能清单与外包/研发移交文档

**项目名称：** FreeKey（GitHub：`https://github.com/hjz101/zhijian`）  
**当前基线：** FreeKey **v1.4.1**（`main` 分支 `da8ed2e`，108/108 测试全绿，Release arm64 未签名 `.ipa` 5.7 MB，模拟器键盘扩展实机拉起无崩溃）  
**文档用途：** 系统梳理市面上主流输入法有、但 FreeKey v1.4.1 **尚未实现**的全部 19 项功能，按优先级、纯本地可行性与 iOS 沙盒边界划分版本路线（v1.5 → v2.0），供接手团队直接排期与研发落地。

---

## 1. 当前基线与不可妥协的工程红线

接手团队开工前，必须遵守以下已验证的硬约束（违背任意一条都会引发真机闪退、审核/协议风险或内存被系统强杀）：

| 维度 | 硬约束 | 说明 / 历史踩坑 |
| :--- | :--- | :--- |
| **部署与工具链** | **iOS 26.0+**，Xcode 27.2，Swift 6.4.2 | 所有 `swift test` 必须加 `--disable-automatic-resolution`；所有 `xcodebuild` 必须加 `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution`。 |
| **无付费开发者账号** | **零 CloudKit / 零推送 / 未签名自签 `.ipa`** | 构建命令：`CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""`。跨设备同步严禁依赖 CloudKit。 |
| **开源协议** | **零 GPL / LGPL 依赖** | 仅允许 MIT / BSD / Apache-2.0 / BSL-1.0 / CC0 或 Apple 系统原生框架。新增词库、OpenCC、识别模型均需核查协议。 |
| **内存上限** | **键盘扩展常驻 RAM ≤ 40 MB** | 严禁每键独立 `UIVisualEffectView`；贴图/识别模型/缓存必须设硬上限并在 `didReceiveMemoryWarning()` 释放。 |
| **真机防闪退红线** | **严禁直接读 `textDocumentProxy.documentIdentifier`** | UIKit 头文件误标 `nonnull`，实际在宿主 XPC 连接前返回 `nil` 会导致 Swift `SIGTRAP` 崩溃（v1.4.1 已用 KVC `safeDocumentIdentifier()` 修复）。 |
| **剪贴板隐私红线** | **严禁静默读取 `UIPasteboard.general`** | 仅当用户主动点击按钮或模板明确含 `{{clipboard}}` 时惰性读取一次，避免触发 iOS 剪贴板访问横幅。 |
| **数据兼容红线** | **`KeyboardPreset.schemaVersion == 1`** | 所有新增模型字段必须用 `decodeIfPresent` 提供默认值，确保 v1.0–v1.4 导出的 `.kbpack` / `.freekeybackup` / `FK1:` 无损兼容。 |
| **iOS 26 视觉红线** | **扩展内所有 `UIScrollView` 必须调用 `disableScrollEdgeEffects(on:)`** | 否则 iOS 26 边缘滚动渐变会糊掉候选词与工具栏；且 `candidateScrollView` 必须保持先于 `toolbarScrollView` 添加。 |

### 标准验证与打包命令

```bash
# 4 套全量测试
swift test --package-path Packages/KeyboardCore --disable-automatic-resolution
swift test --package-path Packages/InputEngine --disable-automatic-resolution
swift test --package-path Packages/KeyboardRenderer --disable-automatic-resolution
xcodebuild test -project FreeKey.xcodeproj -scheme FreeKey \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution

# Release arm64 无签名 IPA 打包
xcodebuild -project FreeKey.xcodeproj -scheme FreeKey -configuration Release \
  -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
  -derivedDataPath DerivedData build
rm -rf DerivedData/Payload DerivedData/FreeKey-unsigned.ipa && mkdir -p DerivedData/Payload
cp -R DerivedData/Build/Products/Release-iphoneos/FreeKeyApp.app DerivedData/Payload/
(cd DerivedData && zip -qry FreeKey-unsigned.ipa Payload) && rm -rf DerivedData/Payload
```

---

## 2. 未做功能总清单（19 项全景表）

| 编号 | 功能名称 | 所属分类 | 建议版本 | 优先级 | 离线/联网 | 预估工作量 | 核心风险/边界 |
| :-: | :--- | :--- | :-: | :-: | :--- | :-: | :--- |
| **F01** | 模糊音开关（平翘舌/前后鼻音/n-l/f-h 等） | 输入引擎 | v1.5 | P0 | 纯本地 | 1–2 天 | 需改 Rime `speller/algebra` 或动态补丁，注意词库体积 |
| **F02** | 中英混输自动加空格（盘古之白） | 效率增强 | v1.5 | P0 | 纯本地 | 0.5–1 天 | 注意不要在 URL、邮箱、密码框内误插空格 |
| **F03** | 金额大写 / 农历 / 数字格式快捷转换 | 效率增强 | v1.5 | P0 | 纯本地 | 1 天 | `rmb123.45` → `壹佰贰拾叁元肆角伍分`，`nl` → 农历 |
| **F04** | 简繁实时切换（简体 ↔ 繁体） | 词库候选 | v1.5 | P0 | 纯本地 | 1–2 天 | OpenCC (Apache-2.0) 或精简映射表，控制体积 ≤ 1 MB |
| **F05** | 以词定字 & 长按候选删词/调频 | 词库候选 | v1.5 | P0 | 纯本地 | 2 天 | Rime `delete_candidate` / 取候选首尾字，注意不破坏滚动 |
| **F06** | 花样 Unicode 字体实时开关 | 个性表达 | v1.5 | P0 | 纯本地 | 0.5–1 天 | 仅作用于 ASCII 字母数字，关闭后即恢复正常 |
| **F07** | 14 键 / 18 键 / 五笔 / 笔画 / 仓颉 / 音形辅码模板 | 方案生态 | v1.6 | P1 | 纯本地 | 3–5 天 | 必须选用 MIT/BSD/Apache/CC0 码表，严禁引入 GPL 码表 |
| **F08** | 自由画布几何邻键容错纠错 | 输入引擎 | v1.6 | P1 | 纯本地 | 3–4 天 | 结合按键实时坐标自动生成邻键权重，需防误纠双拼/短码 |
| **F09** | 快捷文字编辑面板（行首/行尾/清行/删句等） | 编辑效率 | v1.6 | P1 | 纯本地 | 1–2 天 | iOS `UITextDocumentProxy` **无法拖选文本**，需明示边界 |
| **F10** | 悬浮可拖拽键盘模式（自由定位） | 布局自由 | v1.6 | P1 | 纯本地 | 2–3 天 | iOS 扩展窗口宽度受系统约束，适合大屏/iPad 内部浮动区 |
| **F11** | 通讯录联系人姓名导入个人词库 | 词库候选 | v1.6 | P1 | 纯本地 | 1–2 天 | 仅在主 App 经 `CNContactStore` 显式授权后单向导出 |
| **F12** | 边打边译（实时翻译上屏） | AI & 联网 | v1.7 | P2 | 端侧优先 / 可选联网 | 2–3 天 | iOS 26 `Translation` 框架或 BYOK API，联网需完全访问 |
| **F13** | AI 润色 / 改语气 / 续写 / 扩写助手 | AI & 联网 | v1.7 | P2 | 端侧优先 / BYOK | 3–5 天 | 优先 iOS 26 `FoundationModels`，备选 BYOK，禁内置密钥 |
| **F14** | 专业细胞词库离线合并导入中心 | 词库生态 | v1.7 | P2 | 纯本地 | 2–3 天 | 主 App 合并 `.txt`/`.dict.yaml` 后调用 `RimeDictCompiler` |
| **F15** | 自由画布滑行输入（Glide Typing） | 输入方式 | v2.0 | P3 | 纯本地 | 5–8 天 | 需兼容用户自定义任意键位坐标，算法难度高 |
| **F16** | 手写输入面板（全屏/半屏叠写） | 输入方式 | v2.0 | P3 | 纯本地 | 5–8 天 | 扩展内存 ≤ 40 MB 硬限制，识别模型必须极小或用系统能力 |
| **F17** | 语音输入 / 离线听写 | 输入方式 | v2.0 | P3 | 本地/系统 | 3–5 天 | **iOS 键盘扩展无麦克风权限**，必须 URL Scheme 跳主 App 录音 |
| **F18** | 跨设备同步（WebDAV / 局域网 P2P） | 生态同步 | v2.0 | P3 | 自建/局域网 | 3–5 天 | 无付费账号禁 CloudKit；同步方案/短语/常用语，禁同步隐私项 |
| **F19** | 表情包收藏面板 / 可选 GIF 搜索 | 个性表达 | v2.0 | P3 | 本地/可选联网 | 2–4 天 | iOS 键盘发图片需复制到剪贴板提示粘贴，不可直接插入图片 |

---

## 3. 分版本详细开发规格（供接手团队逐项实施）

### 阶段一：FreeKey v1.5 — 纯本地高频刚需（P0，建议最先交付）

#### F01. 模糊音配置（Fuzzy Pinyin）
- **目标模块：** `KeyboardCore`（`CanvasConfig` 或独立 `InputPreferencesStore`）、`InputEngine`（`RimeInputEngine`）、`FreeKeyApp`（词库/输入设置页）。
- **核心需求：**
  - 支持常见模糊音独立开关：`z↔zh`、`c↔ch`、`s↔sh`、`n↔l`、`f↔h`、`r↔l`、`an↔ang`、`en↔eng`、`in↔ing`、`ian↔iang`、`uan↔uang`。
  - 实现方式：在 Extension 私有 `userDataDir` 下动态生成 `freekey_pinyin.custom.yaml`（通过 `patch/speller/algebra/+` 追加对应 `derive` 规则）并触发轻量重载，或在编译期提供模糊音规则开关，不污染只读 Bundle。
- **验收标准：** 开启 `n↔l` 后输入 `lihao` 候选出现「你好」；关闭后不再出现；双拼/T9 方案不受误污染。

#### F02. 中英混输自动加空格（盘古之白）
- **目标模块：** `KeyboardCore/InputUtilities/AutoSpacingFormatter.swift`（新建）、`InputEngine/InputCoordinator.swift`、`FreeKeyExtension/KeyboardViewController.swift`。
- **核心需求：**
  - `CanvasConfig.autoSpaceBetweenCJKAndASCII: Bool = false`（`decodeIfPresent ?? false`）。
  - 上屏前读取 `documentContextBeforeInput` 最后 1 个字符与即将插入文本的首字符：若一侧为汉字、另一侧为 ASCII 字母或数字，则在中间自动补 1 个半角空格。
  - **严格豁免：** `isAsciiContext == true`（URL/邮箱/密码/数字框）、符号标点紧邻处、用户刚按过退格删除空格后的下一字（防止删不掉空格）。
- **验收标准：** 在中文「使用」后输入英文 `FreeKey` 自动变成 `使用 FreeKey`；在 URL 输入框不触发；单元测试覆盖 10+ 边界场景。

#### F03. 金额大写 / 农历 / 数字格式快捷转换
- **目标模块：** `KeyboardCore/InputUtilities/FormatConverter.swift`（新建）、`InputEngine/InputCoordinator.swift`、`TemplateExpander.swift`。
- **核心需求：**
  - 虚拟候选触发：输入 `rmb` + 数字（如 `rmb1234.56`）在候选栏注入大写金额 `壹仟贰佰叁拾肆元伍角陆分`（负index虚拟候选，参考 `InlineCalculator` 模式）。
  - `TemplateExpander` 新增模板变量：`{{lunar}}`（基于 Foundation `Calendar(identifier: .chinese)` 输出农历日期，如 `丙午年十一月初十`，零依赖）、`{{timestamp}}`（Unix 时间戳）。
- **验收标准：** `rmb0`、`rmb10005.08`、`rmb999999999999.99` 零位处理符合中文财务规范，超大/非法数字安全忽略不崩溃。

#### F04. 简繁实时切换
- **目标模块：** `KeyboardCore`（`CanvasConfig.traditionalChineseEnabled: Bool = false`、`KeyAction.toggleTraditionalChinese`、`ToolbarItemKind.traditionalChinese`）、`InputEngine`（纯本地简繁转换器或 Apache-2.0 OpenCC 表）。
- **核心需求：**
  - 支持在工具栏或任意按键一键切换简体/繁体输出（优先转换候选显示与上屏文本，不改动底层拼音检索）。
  - 词表体积 ≤ 1 MB，内存增量 ≤ 3 MB，严禁引入 GPL 词表。
- **验收标准：** 开启繁体后输入 `zhongguo` 候选显示并上屏「中國」；切换回简体即时恢复「中国」。

#### F05. 以词定字 & 长按候选删词/调频
- **目标模块：** `InputEngine/RimeInputEngine.swift`、`KeyboardRenderer/KeyboardTopBarView.swift`、`FreeKeyExtension/KeyboardViewController.swift`。
- **核心需求：**
  - **长按候选词**（`UILongPressGestureRecognizer` 挂在候选按钮上，不影响横向滑动）：弹出紧凑操作气泡：
    1. 若为多字词（长度 ≥ 2）：提供「取首字」「取尾字」按钮（直接上屏单字并清空当前组词）；
    2. 提供「删除该词」按钮（调用 `librime` `delete_candidate` / `delete_candidate_on_current_page` 从用户词典 `userdb` 删除，保护系统基础词条不崩溃）。
- **验收标准：** 长按「你好」可单独上屏「你」或「好」；自造误词长按删除后不再排在首位；横向滑动候选栏无手势冲突。

#### F06. 花样 Unicode 字体开关
- **目标模块：** `KeyboardCore/InputUtilities/UnicodeStyleTransformer.swift`（新建）、`CanvasConfig.unicodeFontStyle`、`ToolbarItemKind`。
- **核心需求：**
  - 提供 6 种纯 Unicode 码位映射：正常 / 数学粗体 (`𝐅𝐫𝐞𝐞𝐊𝐞𝐲`) / 空心体 (`𝔽𝕣𝕖𝕖𝕂𝕖𝕪`) / 等宽 (`𝙵𝚛𝚎𝚎𝙺𝚎𝚢`) / 手写体 (`ℱ𝓇ℯℯ𝒦ℯ𝓎`) / 圆圈数字字母 (`ⒻⓡⓔⓔⓀⓔⓨ`)。
  - 仅在英文/直出文本阶段转换 ASCII 字符；处于密码框/URL/邮箱框（`isAsciiContext`）自动强制回退正常字符！
- **验收标准：** 密码框/URL 框绝不输出花样 Unicode；支持单键或工具栏快速切换并带视觉状态提示。

---

### 阶段二：FreeKey v1.6 — 方案生态与自由画布进阶（P1）

#### F07. 14 键 / 18 键 / 五笔 / 笔画 / 仓颉 / 音形辅码内置模板
- **目标模块：** `KeyboardCore/Templates/StarterTemplates.swift`、`FreeKeyExtension/Resources/RimeData/`、`Scripts/`。
- **核心需求：**
  - 新增起始布局模板：14 键大键位、18 键双拼/全拼、五笔/笔画参考布局。
  - **协议红线：** 内置 `.dict.yaml` 与 `.schema.yaml` 必须确认属于 MIT / BSD / Apache-2.0 / CC0（如 Rime 开源无 GPL 方案），并将 `RimeData/` 总编译体积控制在 **≤ 8 MB**（若超限则改由主 App 按需下载或拆为独立 `.zip` 词库包）。
- **验收标准：** 每个新模板通过几何边界、重叠检查与 Rime 实测出词单测。

#### F08. 自由画布几何邻键容错纠错
- **目标模块：** `KeyboardCore/Geometry/KeyNeighborMap.swift`（新建）、`KeyboardRendererCore/MultiTouchKeyTracker.swift`、`InputEngine`。
- **核心需求：**
  - 相比固定 26 键，FreeKey 用户会自由拖拽键位。根据当前图层所有字母键的真实 `NormalizedRect` 中心点，自动预计算每键最近的 2–4 个邻键。
  - 当用户落点靠近两键交界（距中心 > 0.35 键宽）且主字母组合在 Rime 无候选时，尝试用邻键替换重试（仅在全拼模式下默认可选开启，双拼/快捷码关闭以免误纠）。
- **验收标准：** 故意偏按相邻字母时纠错候选率提升，且正常准确输入零额外延迟（< 2 ms）。

#### F09. 快捷文字编辑面板
- **目标模块：** `KeyboardRenderer/TextEditOverlayView.swift`（新建）、`KeyAction.openTextEditPanel`、`FreeKeyExtension/KeyboardViewController.swift`。
- **核心需求：**
  - 覆层提供：移至句首 / 移至句尾（基于 `documentContextBeforeInput` / `AfterInput` 查找换行或句号）、左移/右移/上移/下移、退格删词、清空当前行、粘贴、一键撤销上次删词。
  - **iOS 平台边界：** `UITextDocumentProxy` 不提供 `selectedTextRange` 写接口，**不可宣称支持系统级“全选/复制/剪切”**；若需提示，明确写明“左右/句首/句尾移动与删词”。
- **验收标准：** 覆层位于 `topBarView` 下方、与其他覆层互斥、全单测覆盖。

#### F10. 悬浮可拖拽键盘模式
- **目标模块：** `KeyboardRendererCore/FloatingLayoutCalculator.swift`（新建）、`KeyboardRenderer/FreeCanvasKeyboardView.swift`。
- **核心需求：**
  - 在大屏（iPhone Pro Max 横屏 / iPad）允许将键盘画布缩至 65%–85% 宽度并在系统分配的键盘高度内左右/上下微调停靠位置，顶部增加拖拽手柄与「恢复全宽」按钮，位置保存在扩展本地 `UserDefaults.standard`。
- **验收标准：** 旋转屏幕自动钳制回合法边界，不遮挡系统底部地球键区。

#### F11. 通讯录联系人姓名导入个人词库
- **目标模块：** `FreeKeyApp/Views/CustomPhrasesView.swift`（或 `DictionaryManagerView.swift`）、`FreeKeyApp/Info.plist`（添加 `NSContactsUsageDescription`）。
- **核心需求：**
  - 仅在主 App 内由用户主动点击「导入联系人姓名」触发 `CNContactStore` 授权，本地提取姓名并转拼音首字母/全拼写入 `CustomPhraseStore`（或生成自定义词库），绝不联网、不读取电话号码/地址。
- **验收标准：** 拒绝授权时优雅提示不崩溃；重复导入自动去重；可一键清除导入的联系人词条。

---

### 阶段三：FreeKey v1.7 — AI 与词库生态增强（P2）

#### F12. 边打边译（实时翻译上屏）
- **目标模块：** `FreeKeyApp`（翻译设置：源/目标语言、引擎选择）、`FreeKeyExtension`（翻译面板 `TranslationOverlayView`）。
- **核心需求：**
  - **优先方案（离线零费用）：** 利用 iOS 26 原生 `Translation` 框架（主 App 引导下载离线语言包；需实机验证 `TranslationSession` 在 Keyboard Extension 中的可用性，若受扩展限制则降级到 BYOK API）。
  - **备选方案（BYOK 联网）：** 用户自填 OpenAI-compatible / Gemini API Endpoint 与 Key（存 Keychain，需开启「完全访问」），在键盘内输入中文一键译成英/日/韩并替换/插入。
- **验收标准：** 未开启「完全访问」或未配置 Key 时给出清晰引导；网络超时（≤ 8s）可取消且不阻塞普通打字。

#### F13. AI 润色 / 改语气 / 续写 / 扩写助手（端侧 + BYOK）
- **目标模块：** `FreeKeyApp`（AI 助手配置页：端侧 `FoundationModels` 开关 + 自定义 Provider/Model/API Key 管理）、`KeyboardRenderer/AIAssistOverlayView.swift`、`FreeKeyExtension`。
- **核心需求：**
  - 预设快捷指令：更专业 / 更委婉 / 精简总结 / 英文润色 / 续写下一句（支持用户自定义 Prompt 模板）。
  - **隐私与安全红线：**
    1. 仅读取当前光标前有限上下文（如 `documentContextBeforeInput` 最后 300 字）或用户刚输入的一段草稿，**仅在用户主动点击 AI 按钮时发起推理**；
    2. API Key 仅存共享 Keychain（或仅当 App Group 可用时加密存取），**严禁写明文到 `preset.json`、`.kbpack`、`.freekeybackup` 或日志**；
    3. 严禁内置开发者硬编码 API Key。
- **验收标准：** 端侧模型不可用的设备自动回退 BYOK 或提示；结果预览后再由用户点击「替换/追加」上屏，绝不未经确认覆盖原文本。

#### F14. 专业细胞词库离线合并导入中心
- **目标模块：** `Packages/InputEngine/Sources/InputEngine/RimePackImporter.swift`、`FreeKeyApp/Views/DictionaryManagerView.swift`。
- **核心需求：**
  - 在现有外部 `.zip` Rime 包导入基础上，支持直接导入常见纯文本词表（`.txt` / `.dict.yaml`，每行 `词条\t拼音\t词频`），在主 App 自动转换为标准 Rime 词典并与内置 MIT 基础词库合并编译为外部 Rime 包，供键盘零感切换。
- **验收标准：** 导入 10,000 条词表编译时间 < 5 秒，产物严格遵守 ≤ 20 MB 上限并通过 `'a'` 键探测校验。

---

### 阶段四：FreeKey v2.0 — 重引擎与跨端能力（P3，独立立项）

#### F15. 自由画布滑行输入（Glide Typing）
- **设计要点：** 针对 FreeKey 自由画布特点，不能硬编码标准 QWERTY 坐标——需从当前图层实时提取 26 字母键中心点，将手指连续轨迹重采样为固定点数（如 32 点），对高频词典构建动态理想路径做快速剪枝 + DTW/余弦相似度匹配，输出 Top-5 候选。
- **注意：** 需与现有「4 向划动键」手势明确区分（例如：启用滑行输入时，仅在字母键区域连续经过 ≥ 2 个不同字母键时进入滑行轨迹，单键内短划仍触发上下左右划动动作，避免手势打架）。

#### F16. 手写输入面板
- **设计要点：** 覆层集成轻量画板（`CAShapeLayer` 采集归一化笔画点，比直接嵌完整 `PencilKit` 省内存），识别引擎优先调研 iOS 系统能力或极轻量 CoreML/ONNX 汉字笔画识别模型（模型权重 + 运行时内存必须保证整个扩展峰值 ≤ 40 MB）。
- **风险：** 若识别模型导致扩展峰值超过 45 MB，iOS 真机会直接 Jetsam 强杀键盘扩展，务必先做真机 Instruments Allocations 压测再合入。

#### F17. 语音输入（主 App 协同架构）
- **平台硬限制：** iOS 禁止 Keyboard Extension 直接访问麦克风（`AVAudioSession` 会被拒绝）。
- **落地路径：** 仿照微信/讯飞/豆包方案：点击键盘「语音」键通过自定义 URL Scheme（`freekey://voice-input`）短暂拉起 `FreeKeyApp` 开启系统 `SFSpeechRecognizer`（支持离线识别）或 Whisper 本地模型录音，将识别文本写入 App Group 共享文件，再引导用户返回原 App 自动读取上屏。

#### F18. 跨设备同步（WebDAV / 局域网 P2P）
- **平台背景：** 因无付费 Apple Developer 账号无法使用 CloudKit，基于 v1.4 已完成的 `.freekeybackup` 架构增量扩展：
  - **方案 A（推荐）：WebDAV 同步**（坚果云 / 自建 NAS / Nextcloud），支持手动「上传备份 / 拉取合并」，凭证存 Keychain，不导出进备份包；
  - **方案 B：局域网同步**（`Network.framework` `NWListener` + Bonjour 发现），两台设备同 Wi-Fi 下扫码直传 `.freekeybackup`。

#### F19. 表情包收藏面板 / 可选 GIF 搜索
- **平台硬限制：** iOS `UITextDocumentProxy` 只能插入纯文本，**无法直接把图片插入输入框**。
- **落地路径：** 主 App 管理用户从相册收藏的本地表情包（自动压缩为轻量 WebP/PNG 缩略图），键盘内点击表情包时写入 `UIPasteboard.general.image`（需完全访问）并弹出顶部横幅「已复制到剪贴板，点击输入框粘贴即可发送」。

---

## 4. 交付与验收规范（给接手团队）

1. **分支管理：** 每个版本单独建分支（`feat/freekey-v1-5`、`feat/freekey-v1-6` 等），按功能拆分为小粒度、可独立验证的 Commit；合入 `main` 前必须过一轮全分支 Code Review。
2. **测试门槛：** 4 套测试 100% 通过（`KeyboardCore`、`InputEngine`、`KeyboardRendererCore`、`FreeKeyTests`），每个新增模块必须附带对应的单元测试与边界回归测试。
3. **真机必验项：** 每次发布前**必须**在模拟器或真机实际拉起 `FreeKeyExtension` 验证：
   - 切换键盘无 `SIGTRAP` / `EXC_BAD_ACCESS` 闪退；
   - 连续输入 1 分钟扩展物理内存 ≤ 40 MB；
   - 普通打字零系统剪贴板访问弹窗；
   - Release arm64 无签名 `.ipa` 可正常构建并包含双目标 `PrivacyInfo.xcprivacy`（`35F9.1`）。
