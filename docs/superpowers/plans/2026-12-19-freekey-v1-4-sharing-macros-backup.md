# FreeKey v1.4 — Ecosystem Sharing, Macros & Offline Backup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` (recommended) or `superpowers:executing-plans` to implement this plan task-by-task in an isolated worktree (`.worktrees/freekey-v1-4`, branch `feat/freekey-v1-4`) **after v1.3 has been merged to `main`**. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver FreeKey v1.4 ("生态分享、宏与全量离线备份"): zlib-compressed `FK1:` QR/clipboard preset sharing (`PresetShareCodec`), multi-step macro keys (`KeyAction.macro([MacroStep])` + `MacroExecutor`), and full offline `.freekeybackup` export/restore (`FullBackupCodec`) compatible with iOS Files / iCloud Drive without CloudKit or a paid Apple Developer account.

**Architecture:** Place all codecs and macro planning in pure Swift inside `KeyboardCore` (`PresetShareCodec`, `MacroExecutor`, `FullBackupCodec`) with zero new third-party dependencies (reusing Apple `Compression` + `ZIPFoundation` `0.9.21`); wire `MacroExecutor` into `InputCoordinator`, `KeyboardViewController`, and `LiveTestSession`; expose QR/code sharing (`CoreImage` + `VisionKit`), Macro Step Editor, and Backup/Restore sheets in `FreeKeyApp`.

**Tech Stack:** Swift 6.4.2, `Compression` (`COMPRESSION_ZLIB`), `ZIPFoundation` `0.9.21`, `CoreImage` (`CIQRCodeGenerator`, `CIDetectorTypeQRCode`), `VisionKit` (`DataScannerViewController`), SwiftUI (`.fileExporter` / `.fileImporter`), Xcode 27.2, iOS 26.0+.

**Spec:** `docs/superpowers/specs/2026-12-19-freekey-v1-4-sharing-macros-backup-design.md`

---

## Global Constraints

- **Prerequisite:** FreeKey v1.3 MUST be merged into `main` before branching `feat/freekey-v1-4` (so `PresetShareCodec` strips v1.3 `textureAssetName` and `FullBackupCodec` preserves v1.3 keycap textures).
- **Deployment Floor:** iOS 26.0+, Swift 6.4.2, Apple Silicon macOS, Xcode 27.2.
- **Offline Build Flags (Mandatory):** `--disable-automatic-resolution` for `swift test`; `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` for `xcodebuild`.
- **No Paid Apple Developer Account / Zero CloudKit:** All backup & sharing flows work 100% offline via clipboard, Photos, QR, AirDrop, and Files / iCloud Drive document pickers.
- **Zero GPL/LGPL:** No new external dependencies.
- **Backward Compatibility:** `KeyboardPreset.schemaVersion` MUST stay `1`.
- **Zero Silent Pasteboard Reads:** `MacroExecutor` MUST NOT call `clipboardTextProvider` unless at least one `.insertText` step contains `{{clipboard}}`, and calls it at most once per macro execution.
- **ZIP64 & Path Safety:** All byte counters in `FullBackupCodec` MUST use `UInt64` with overflow checks; reject symlinks, `..`, leading `/`, `\`, and `\0` BEFORE extracting any entry; validate 100% of a backup in a temporary staging directory before mutating live App Group stores.
- **Privacy Exclusion:** `.freekeybackup` MUST NEVER include `clipboard_history.json` or `heatmap/`.

## Review Focus

1. **Zlib Zip-Bomb Protection in `PresetShareCodec`:** A malicious tiny `FK1:` string decompressing to > 256 KB MUST fail immediately during streaming decompression (`ShareCodeError.payloadTooLarge`) without allocating unbounded RAM (pinned in Task 1).
2. **Macro Lazy Clipboard Read & Step Clamping:** A macro with 3 `.insertText` steps referencing `{{clipboard}}` twice MUST invoke `clipboardTextProvider` exactly once; a macro without `{{clipboard}}` MUST invoke it `0` times; > 16 steps or `moveCursor(9999)` MUST be sanitized safely (pinned in Task 1 & Task 2).
3. **Destructive Restore Failure Isolation:** Calling `FullBackupCodec.restore(..., mode: .replaceAll)` with a corrupt or partially truncated `.freekeybackup` archive MUST throw and leave every existing preset, snippet, custom phrase, and Rime pack intact (pinned in Task 1).
4. **QR Code Round-Trip Density:** Encoding `StarterTemplates.standard26Key()` via `PresetShareCodec` -> `QRCodeUtility.generateQRImage` -> `QRCodeUtility.decodeQRCode` MUST round-trip identically on iOS Simulator (pinned in Task 4).
5. **`.freekeybackup` Document Open Routing (`onOpenURL`):** Tapping a `.freekeybackup` file in Files MUST open the Restore confirmation sheet with manifest summary instead of silently overwriting data or failing in `importKBPack` (pinned in Task 4).

---

## File Map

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

### Task 1: `KeyboardCore` — `MacroStep`, `MacroExecutor`, `PresetShareCodec`, & `FullBackupCodec`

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

### Task 2: `InputEngine` & `FreeKeyExtension` — Macro Key Execution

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

### Task 3: `FreeKeyApp` — QR/Short-Code Sharing, Macro Editor, & Backup/Restore UI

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

### Task 4: `FreeKeyTests` Integration Tests & Full Verification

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

### Task 5: Whole-Branch Audit, Release arm64 `.ipa` & Sign-Off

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
