# FreeKey v1.4 Design Spec — 生态分享、宏与全量离线备份

**Date:** 2026-12-19  
**Target Version:** FreeKey v1.4 (builds on top of FreeKey v1.3)  
**Platform Constraints:** iOS 26.0+, Swift 6.4.2, Xcode 27.2, zero GPL/LGPL, no paid Apple Developer account (zero CloudKit dependency), unsigned Release arm64 `.ipa`, Keyboard Extension steady-state RAM ≤ 40 MB, `KeyboardPreset.schemaVersion == 1` backward-compatible.

---

## 1. Intent & Goals

FreeKey v1.3 completes the visual and ergonomic canvas studio. **v1.4** turns FreeKey into a portable, shareable power-user ecosystem without requiring a backend server or a paid Apple Developer account:

1. **QR Code & Short Clipboard Code Preset Sharing (`PresetShareCodec`)**: Share any keyboard layout + color/typography/skin configuration in one tap as a compact `FK1:<base64url>` clipboard string or scannable QR code (automatically stripping heavy image assets so payloads fit cleanly in QR codes); import via paste, photo QR decode, or optional live camera scan.
2. **Multi-Step Macro Keys (`KeyAction.macro([MacroStep])`)**: Bind any key (or 4-way swipe / long press) to an ordered sequence of text insertion (with lazy `TemplateExpander` variables), backward deletions, cursor moves, and newlines — e.g., one-tap Markdown link `[]({{clipboard}})` with cursor placed inside `[]`, or fenced code blocks ` ```\n\n``` ` with cursor centered on the middle line.
3. **Full Offline Backup & Restore (`.freekeybackup`)**: Export the entire FreeKey workspace (all presets + image assets, snippets, custom phrases, and optionally compiled external Rime dictionary packs) into one validated ZIP archive shareable via iOS Files / iCloud Drive / AirDrop; restore in either non-destructive **Merge** mode or staged atomic **Replace All** mode.

### Non-Goals / Anti-Goals
- No CloudKit / iCloud private database (incompatible with free sideloaded builds).
- No server-hosted sharing links or telemetry.
- Never include private transient `clipboard_history.json` or device-specific `heatmap/` in `.freekeybackup`.
- Never allow macros to trigger silent `UIPasteboard.general` reads when `{{clipboard}}` is not present.
- Never allow a corrupt `.freekeybackup` archive to partially overwrite or destroy existing user data.

---

## 2. Approaches Considered

| Decision Area | Chosen Approach | Rejected Alternatives & Why |
| :--- | :--- | :--- |
| **Share Code Compression** | Native Apple `Compression` framework (`COMPRESSION_ZLIB`) + Base64URL (`FK1:` prefix) over JSON with image assets stripped to `.solid(fallbackHex)` and `textureAssetName = nil`. | Adding a third-party compression library adds unnecessary supply-chain surface; raw JSON exceeds QR code capacity (~2.9 KB binary limit). |
| **QR Scanning Without Fragile Permissions** | Dual-path import: (1) Always-available **Paste Share Code** + **Decode QR from Photos** (`CIDetectorTypeQRCode`, zero camera permission); (2) Optional **Live Camera Scan** (`VisionKit.DataScannerViewController` when supported & authorized, with `NSCameraUsageDescription`). | Camera-only import breaks on Simulator, iPads without permission, or screenshots received in WeChat/Telegram. |
| **Macro Execution Architecture** | Pure-Swift `MacroExecutor` returning an ordered `[MacroOperation]` list + `missingClipboardForTemplate: Bool` flag, executed identically by `KeyboardViewController` (`UITextDocumentProxy`) and `LiveTestSession` (`testText`). | Putting macro loops directly inside UIKit controllers would duplicate logic and make cursor-movement edge cases untestable in unit tests. |
| **Atomic Full Backup Restore** | Extract & validate 100% of `.freekeybackup` into a temporary staging directory first (`UInt64` size limits, path traversal + symlink checks, JSON decode validation), then apply Merge or atomic directory swap for Replace All. | Extracting directly into App Group risks half-restored state or data loss if the archive fails mid-stream. |

---

## 3. Detailed Architecture & Data Model

### 3.1 `PresetShareCodec` (QR & Short Code Sharing)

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

### 3.2 Multi-Step Macro Keys (`KeyAction.macro` & `MacroExecutor`)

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

### 3.3 Full Offline Backup & Restore (`FullBackupCodec` & `.freekeybackup`)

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

## 4. Verification Plan

- **Unit Tests (`KeyboardCoreTests/V14SharingMacrosBackupTests.swift`)**:
  - `PresetShareCodec`: round-trip encode/decode, asset stripping, fresh UUID assignment, zip-bomb (>256 KB decompressed) rejection, corrupt/wrong-prefix rejection, typical 26-key preset compressed size < 2,200 bytes.
  - `MacroExecutor`: multi-step insert + cursor move + delete + enter sequence, lazy `clipboardTextProvider` call count (`0` when no `{{clipboard}}`, `1` when referenced twice in same macro), step cap (16) and clamping sanitization.
  - `FullBackupCodec`: full export + `.merge` restore (dedup + non-destructive copy on ID conflict) + `.replaceAll` restore (full state match), `includeRimePacks: false` export, symlink / path-traversal / corrupt archive rejection leaving destination untouched, exclusion of `heatmap/` and `clipboard_history.json`.
- **Integration Tests (`FreeKeyTests/V14AppIntegrationTests.swift`)**:
  - `QRCodeUtility`: generate QR from a real `StarterTemplates.standard26Key()` `FK1:` share code and decode it back via `CIDetector` to the exact same share code!
  - `PresetGalleryStore`: share code import creates new preset, full backup export & merge/replace restore reloads all view models cleanly.
  - `ExtensionIntegrationTests`: macro key execution (`[`, `]`, `({{clipboard}})`, `moveCursor`) executes exact sequence against mock proxy and triggers zero pasteboard reads for non-clipboard macros.
