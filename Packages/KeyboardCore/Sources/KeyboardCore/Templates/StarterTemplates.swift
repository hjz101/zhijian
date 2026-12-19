import Foundation

/// Built-in ready-to-use FreeKey templates so users never start from a blank canvas.
public enum StarterTemplates {
    private static let referenceDate = Date(timeIntervalSince1970: 1_766_102_400)

    /// All 9 built-in starter templates shipped with FreeKey.
    public static let all: [KeyboardPreset] = [
        standard26Key(),
        largeKeyAntiMistouch(),
        oneHandedRight(),
        translucentGlass(),
        t9NineKey(),
        compact14Key(),
        compact18Key(),
        wubi86Reference(),
        stroke5Key(),
    ]

    /// 1. 标准极简 26 键
    public static func standard26Key() -> KeyboardPreset {
        let paletteLight = ThemePalette(
            background: .solid("#D1D5DB"),
            keyStyle: KeyStyle(
                fillColor: "#FFFFFF",
                pressedFillColor: "#E5E7EB",
                textColor: "#111827",
                subLabelColor: "#6B7280",
                cornerRadius: 8,
                fontSize: 19,
                subFontSize: 10,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#AEB5C0",
                pressedFillColor: "#8F97A3",
                textColor: "#111827",
                subLabelColor: "#4B5563",
                cornerRadius: 8,
                fontSize: 15,
                subFontSize: 10,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#E5E7EB",
                textColor: "#111827",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#2563EB",
                fontSize: 17,
                preeditTextColor: "#1D4ED8",
                preeditFontSize: 12
            )
        )
        let paletteDark = ThemePalette(
            background: .solid("#1C1C1E"),
            keyStyle: KeyStyle(
                fillColor: "#3A3A3C",
                pressedFillColor: "#545458",
                textColor: "#F9FAFB",
                subLabelColor: "#9CA3AF",
                cornerRadius: 8,
                fontSize: 19,
                subFontSize: 10,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#2C2C2E",
                pressedFillColor: "#48484A",
                textColor: "#F3F4F6",
                subLabelColor: "#9CA3AF",
                cornerRadius: 8,
                fontSize: 15,
                subFontSize: 10,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#1F2024",
                textColor: "#F9FAFB",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#3B82F6",
                fontSize: 17,
                preeditTextColor: "#93C5FD",
                preeditFontSize: 12
            )
        )

        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111101")!,
            name: "标准极简 26 键",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_26",
            canvas: CanvasConfig(
                portraitHeight: 228,
                landscapeHeight: 168,
                topBarHeight: 56,
                snapGapRadius: 12
            ),
            layers: [
                .main: makeMainLayer(templateIndex: 1),
                .symbols: makeSymbolsLayer(templateIndex: 1),
                .numbers: makeNumbersLayer(templateIndex: 1),
            ],
            skin: SkinSpec(light: paletteLight, dark: paletteDark)
        )
    }

    /// 2. 大键防误触
    public static func largeKeyAntiMistouch() -> KeyboardPreset {
        let paletteLight = ThemePalette(
            background: .solid("#E2E8F0"),
            keyStyle: KeyStyle(
                fillColor: "#FFFFFF",
                pressedFillColor: "#DBEAFE",
                textColor: "#0F172A",
                subLabelColor: "#475569",
                borderColor: "#CBD5E1",
                borderWidth: 0.75,
                cornerRadius: 10,
                fontSize: 21,
                subFontSize: 11,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#CBD5E1",
                pressedFillColor: "#94A3B8",
                textColor: "#0F172A",
                subLabelColor: "#334155",
                borderColor: "#94A3B8",
                borderWidth: 0.5,
                cornerRadius: 10,
                fontSize: 16,
                subFontSize: 10,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#F1F5F9",
                textColor: "#0F172A",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#0284C7",
                fontSize: 18,
                preeditTextColor: "#0369A1",
                preeditFontSize: 13
            )
        )
        let paletteDark = ThemePalette(
            background: .solid("#0F172A"),
            keyStyle: KeyStyle(
                fillColor: "#1E293B",
                pressedFillColor: "#334155",
                textColor: "#F8FAFC",
                subLabelColor: "#94A3B8",
                borderColor: "#334155",
                borderWidth: 0.75,
                cornerRadius: 10,
                fontSize: 21,
                subFontSize: 11,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#334155",
                pressedFillColor: "#475569",
                textColor: "#F8FAFC",
                subLabelColor: "#CBD5E1",
                borderColor: "#475569",
                borderWidth: 0.5,
                cornerRadius: 10,
                fontSize: 16,
                subFontSize: 10,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#1E293B",
                textColor: "#F8FAFC",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#0EA5E9",
                fontSize: 18,
                preeditTextColor: "#7DD3FC",
                preeditFontSize: 13
            )
        )

        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111102")!,
            name: "大键防误触",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_26",
            canvas: CanvasConfig(
                portraitHeight: 264,
                landscapeHeight: 184,
                topBarHeight: 56,
                snapGapRadius: 16
            ),
            layers: [
                .main: makeMainLayer(
                    templateIndex: 2,
                    rowGap: 0.014,
                    colGap: 0.006,
                    topBottomMargin: 0.014,
                    sideMargin: 0.008
                ),
                .symbols: makeSymbolsLayer(templateIndex: 2),
                .numbers: makeNumbersLayer(templateIndex: 2),
            ],
            skin: SkinSpec(light: paletteLight, dark: paletteDark)
        )
    }

    /// 3. 单手偏右
    public static func oneHandedRight() -> KeyboardPreset {
        let paletteLight = ThemePalette(
            background: .solid("#EAECEF"),
            keyStyle: KeyStyle(
                fillColor: "#FFFFFF",
                pressedFillColor: "#E0F2FE",
                textColor: "#18181B",
                subLabelColor: "#71717A",
                cornerRadius: 8,
                fontSize: 18,
                subFontSize: 9,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#D4D4D8",
                pressedFillColor: "#A1A1AA",
                textColor: "#18181B",
                subLabelColor: "#52525B",
                cornerRadius: 8,
                fontSize: 14,
                subFontSize: 9,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#F4F4F5",
                textColor: "#18181B",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#2563EB",
                fontSize: 17,
                preeditTextColor: "#1D4ED8",
                preeditFontSize: 12
            )
        )
        let paletteDark = ThemePalette(
            background: .solid("#18181B"),
            keyStyle: KeyStyle(
                fillColor: "#27272A",
                pressedFillColor: "#3F3F46",
                textColor: "#FAFAFA",
                subLabelColor: "#A1A1AA",
                cornerRadius: 8,
                fontSize: 18,
                subFontSize: 9,
                shadowEnabled: true
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#3F3F46",
                pressedFillColor: "#52525B",
                textColor: "#FAFAFA",
                subLabelColor: "#D4D4D8",
                cornerRadius: 8,
                fontSize: 14,
                subFontSize: 9,
                shadowEnabled: true
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#27272A",
                textColor: "#FAFAFA",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#3B82F6",
                fontSize: 17,
                preeditTextColor: "#93C5FD",
                preeditFontSize: 12
            )
        )

        var mainLayer = makeMainLayer(
            templateIndex: 3,
            xOrigin: 0.17,
            regionWidth: 0.83,
            rowGap: 0.022,
            colGap: 0.007,
            topBottomMargin: 0.02,
            sideMargin: 0.008
        )
        let railEntries: [(String, KeyAction)] = [
            ("方案", .switchPreset),
            ("◀", .moveCursor(-1)),
            ("▶", .moveCursor(1)),
            ("符号", .switchLayer(.symbols)),
        ]
        let railStep = (1.0 - 0.04 - 3 * 0.022) / 4.0
        for (row, entry) in railEntries.enumerated() {
            let y = 0.02 + Double(row) * (railStep + 0.022)
            mainLayer.keys.append(
                CanvasKeySpec(
                    id: makeKeyID(templateIndex: 3, layer: .main, index: 100 + row),
                    frame: NormalizedRect(x: 0.012, y: y, width: 0.135, height: railStep),
                    label: entry.0,
                    primaryAction: entry.1
                )
            )
        }

        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111103")!,
            name: "单手偏右",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_26",
            canvas: CanvasConfig(
                portraitHeight: 236,
                landscapeHeight: 168,
                topBarHeight: 56,
                snapGapRadius: 14
            ),
            layers: [
                .main: mainLayer,
                .symbols: makeSymbolsLayer(templateIndex: 3),
                .numbers: makeNumbersLayer(templateIndex: 3),
            ],
            skin: SkinSpec(light: paletteLight, dark: paletteDark)
        )
    }

    /// 4. 透明相册风
    public static func translucentGlass() -> KeyboardPreset {
        let paletteLight = ThemePalette(
            background: .linearGradient(startHex: "#DBEAFE", endHex: "#FCE7F3", angle: 135),
            keyStyle: KeyStyle(
                fillColor: "#FFFFFFB8",
                pressedFillColor: "#FFFFFFEB",
                textColor: "#111827",
                subLabelColor: "#4B5563",
                borderColor: "#FFFFFFCC",
                borderWidth: 0.8,
                cornerRadius: 12,
                fontSize: 19,
                subFontSize: 10,
                shadowEnabled: false,
                opacity: 0.88
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#F3F4F699",
                pressedFillColor: "#FFFFFFD9",
                textColor: "#111827",
                subLabelColor: "#4B5563",
                borderColor: "#FFFFFFAA",
                borderWidth: 0.8,
                cornerRadius: 12,
                fontSize: 15,
                subFontSize: 10,
                shadowEnabled: false,
                opacity: 0.85
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#FFFFFF8C",
                textColor: "#111827",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#EC4899CC",
                fontSize: 17,
                preeditTextColor: "#BE185D",
                preeditFontSize: 12
            )
        )
        let paletteDark = ThemePalette(
            background: .linearGradient(startHex: "#1E1B4B", endHex: "#3B0764", angle: 135),
            keyStyle: KeyStyle(
                fillColor: "#1F293799",
                pressedFillColor: "#374151CC",
                textColor: "#F9FAFB",
                subLabelColor: "#D1D5DB",
                borderColor: "#FFFFFF33",
                borderWidth: 0.8,
                cornerRadius: 12,
                fontSize: 19,
                subFontSize: 10,
                shadowEnabled: false,
                opacity: 0.88
            ),
            specialKeyStyle: KeyStyle(
                fillColor: "#11182799",
                pressedFillColor: "#374151B8",
                textColor: "#F3F4F6",
                subLabelColor: "#9CA3AF",
                borderColor: "#FFFFFF26",
                borderWidth: 0.8,
                cornerRadius: 12,
                fontSize: 15,
                subFontSize: 10,
                shadowEnabled: false,
                opacity: 0.85
            ),
            candidateBarStyle: CandidateBarStyle(
                backgroundColor: "#11182780",
                textColor: "#F9FAFB",
                highlightedTextColor: "#FFFFFF",
                highlightedBackgroundColor: "#A855F7CC",
                fontSize: 17,
                preeditTextColor: "#E9D5FF",
                preeditFontSize: 12
            )
        )

        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111104")!,
            name: "透明相册风",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_26",
            canvas: CanvasConfig(
                portraitHeight: 228,
                landscapeHeight: 168,
                topBarHeight: 56,
                snapGapRadius: 12
            ),
            layers: [
                .main: makeMainLayer(templateIndex: 4),
                .symbols: makeSymbolsLayer(templateIndex: 4),
                .numbers: makeNumbersLayer(templateIndex: 4),
            ],
            skin: SkinSpec(light: paletteLight, dark: paletteDark)
        )
    }

    // MARK: - Shared Layer Builders

    private static func makeMainLayer(
        templateIndex: Int,
        xOrigin: Double = 0.0,
        regionWidth: Double = 1.0,
        rowGap: Double = 0.025,
        colGap: Double = 0.012,
        topBottomMargin: Double = 0.02,
        sideMargin: Double = 0.012
    ) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 0
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .main, index: seq)
        }

        let rowHeight = (1.0 - 2.0 * topBottomMargin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double {
            topBottomMargin + Double(row) * (rowHeight + rowGap)
        }

        let innerWidth = regionWidth - 2.0 * sideMargin
        let unitWidth = (innerWidth - 9.0 * colGap) / 10.0

        // Row 0: Q..P with swipe-up 1..0
        let topRow: [(String, String)] = [
            ("Q", "1"), ("W", "2"), ("E", "3"), ("R", "4"), ("T", "5"),
            ("Y", "6"), ("U", "7"), ("I", "8"), ("O", "9"), ("P", "0"),
        ]
        for (col, pair) in topRow.enumerated() {
            let x = xOrigin + sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(
                CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: x, y: rowY(0), width: unitWidth, height: rowHeight),
                    label: pair.0,
                    swipeUpLabel: pair.1,
                    primaryAction: .character(pair.0.lowercased()),
                    swipeUpAction: .insertText(pair.1)
                )
            )
        }

        // Row 1: A..L centered
        let midRow = ["A", "S", "D", "F", "G", "H", "J", "K", "L"]
        let midRowWidth = Double(midRow.count) * unitWidth + Double(midRow.count - 1) * colGap
        let midStartX = xOrigin + (regionWidth - midRowWidth) / 2.0
        for (col, letter) in midRow.enumerated() {
            let x = midStartX + Double(col) * (unitWidth + colGap)
            keys.append(
                CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: x, y: rowY(1), width: unitWidth, height: rowHeight),
                    label: letter,
                    primaryAction: .character(letter.lowercased())
                )
            )
        }

        // Row 2: Shift + Z..M + Backspace
        let botRow = ["Z", "X", "C", "V", "B", "N", "M"]
        let botRowWidth = Double(botRow.count) * unitWidth + Double(botRow.count - 1) * colGap
        let botStartX = xOrigin + (regionWidth - botRowWidth) / 2.0
        let leftEdge = xOrigin + sideMargin
        let rightEdge = xOrigin + regionWidth - sideMargin
        let shiftWidth = botStartX - colGap - leftEdge
        let backspaceX = botStartX + botRowWidth + colGap
        let backspaceWidth = rightEdge - backspaceX

        keys.append(
            CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: leftEdge, y: rowY(2), width: shiftWidth, height: rowHeight),
                label: "⇧",
                primaryAction: .shift
            )
        )
        for (col, letter) in botRow.enumerated() {
            let x = botStartX + Double(col) * (unitWidth + colGap)
            keys.append(
                CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: x, y: rowY(2), width: unitWidth, height: rowHeight),
                    label: letter,
                    primaryAction: .character(letter.lowercased())
                )
            )
        }
        keys.append(
            CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: backspaceX, y: rowY(2), width: backspaceWidth, height: rowHeight),
                label: "⌫",
                primaryAction: .backspace
            )
        )

        // Row 3: 123, Globe, 中/英, Space, Symbols, Enter
        let bottomSpec: [(String, KeyAction, Double)] = [
            ("123", .switchLayer(.numbers), 0.12),
            ("🌐", .nextKeyboard, 0.10),
            ("中/英", .toggleLanguage, 0.11),
            ("空格", .space, 0.36),
            ("符", .switchLayer(.symbols), 0.11),
            ("换行", .enter, 0.20),
        ]
        let availableBottom = innerWidth - Double(bottomSpec.count - 1) * colGap
        var cursorX = leftEdge
        for item in bottomSpec {
            let w = availableBottom * item.2
            keys.append(
                CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: cursorX, y: rowY(3), width: w, height: rowHeight),
                    label: item.0,
                    primaryAction: item.1
                )
            )
            cursorX += w + colGap
        }

        return KeyLayer(id: .main, keys: keys)
    }

    private static func makeSymbolsLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 0
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .symbols, index: seq)
        }

        let rowGap = 0.025
        let colGap = 0.012
        let margin = 0.02
        let sideMargin = 0.012
        let rowHeight = (1.0 - 2.0 * margin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { margin + Double(row) * (rowHeight + rowGap) }

        let innerWidth = 1.0 - 2.0 * sideMargin
        let unitWidth = (innerWidth - 9.0 * colGap) / 10.0

        let row0 = ["！", "@", "#", "￥", "%", "…", "&", "*", "（", "）"]
        let row1 = ["—", "+", "=", "【", "】", "、", "：", "；", "“", "”"]
        for (col, sym) in row0.enumerated() {
            let x = sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(0), width: unitWidth, height: rowHeight),
                label: sym,
                primaryAction: .insertText(sym)
            ))
        }
        for (col, sym) in row1.enumerated() {
            let x = sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(1), width: unitWidth, height: rowHeight),
                label: sym,
                primaryAction: .insertText(sym)
            ))
        }

        let row2 = ["《", "》", "？", "～", "/", "|", "·", "’"]
        for (col, sym) in row2.enumerated() {
            let x = sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(2), width: unitWidth, height: rowHeight),
                label: sym,
                primaryAction: .insertText(sym)
            ))
        }
        let bsX = sideMargin + Double(row2.count) * (unitWidth + colGap)
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: bsX, y: rowY(2), width: (1.0 - sideMargin) - bsX, height: rowHeight),
            label: "⌫",
            primaryAction: .backspace
        ))

        let bottomSpec: [(String, KeyAction, Double)] = [
            ("ABC", .switchLayer(.main), 0.14),
            ("🌐", .nextKeyboard, 0.11),
            ("123", .switchLayer(.numbers), 0.13),
            ("空格", .space, 0.42),
            ("换行", .enter, 0.20),
        ]
        let availableBottom = innerWidth - Double(bottomSpec.count - 1) * colGap
        var cursorX = sideMargin
        for item in bottomSpec {
            let w = availableBottom * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: cursorX, y: rowY(3), width: w, height: rowHeight),
                label: item.0,
                primaryAction: item.1
            ))
            cursorX += w + colGap
        }

        return KeyLayer(id: .symbols, keys: keys)
    }

    private static func makeNumbersLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 0
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .numbers, index: seq)
        }

        let rowGap = 0.025
        let colGap = 0.012
        let margin = 0.02
        let sideMargin = 0.012
        let rowHeight = (1.0 - 2.0 * margin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { margin + Double(row) * (rowHeight + rowGap) }

        let innerWidth = 1.0 - 2.0 * sideMargin
        let unitWidth = (innerWidth - 9.0 * colGap) / 10.0

        let digits = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]
        let row1 = ["-", "/", ":", ";", "(", ")", "￥", "&", "@", "\""]
        for (col, digit) in digits.enumerated() {
            let x = sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(0), width: unitWidth, height: rowHeight),
                label: digit,
                primaryAction: .insertText(digit)
            ))
        }
        for (col, sym) in row1.enumerated() {
            let x = sideMargin + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(1), width: unitWidth, height: rowHeight),
                label: sym,
                primaryAction: .insertText(sym)
            ))
        }

        let symSwitchWidth = unitWidth * 1.4
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: sideMargin, y: rowY(2), width: symSwitchWidth, height: rowHeight),
            label: "#+=",
            primaryAction: .switchLayer(.symbols)
        ))
        let row2 = [".", ",", "?", "!", "'", "+", "="]
        let row2StartX = sideMargin + symSwitchWidth + colGap
        for (col, sym) in row2.enumerated() {
            let x = row2StartX + Double(col) * (unitWidth + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(2), width: unitWidth, height: rowHeight),
                label: sym,
                primaryAction: .insertText(sym)
            ))
        }
        let bsX = row2StartX + Double(row2.count) * (unitWidth + colGap)
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: bsX, y: rowY(2), width: (1.0 - sideMargin) - bsX, height: rowHeight),
            label: "⌫",
            primaryAction: .backspace
        ))

        let bottomSpec: [(String, KeyAction, Double)] = [
            ("ABC", .switchLayer(.main), 0.14),
            ("🌐", .nextKeyboard, 0.11),
            ("中/英", .toggleLanguage, 0.13),
            ("空格", .space, 0.42),
            ("换行", .enter, 0.20),
        ]
        let availableBottom = innerWidth - Double(bottomSpec.count - 1) * colGap
        var cursorX = sideMargin
        for item in bottomSpec {
            let w = availableBottom * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: cursorX, y: rowY(3), width: w, height: rowHeight),
                label: item.0,
                primaryAction: item.1
            ))
            cursorX += w + colGap
        }

        return KeyLayer(id: .numbers, keys: keys)
    }

    /// 5. 九宫格 9 键拼音
    public static func t9NineKey() -> KeyboardPreset {
        let base = standard26Key()
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111105")!,
            name: "九宫格 9 键",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_9",
            canvas: CanvasConfig(
                portraitHeight: 244,
                landscapeHeight: 176,
                topBarHeight: 56,
                snapGapRadius: 12,
                defaultSchemaId: BuiltinRimeSchema.t9.rawValue
            ),
            layers: [
                .main: makeT9MainLayer(templateIndex: 5),
                .symbols: makeSymbolsLayer(templateIndex: 5),
                .numbers: makeNumbersLayer(templateIndex: 5),
            ],
            skin: base.skin
        )
    }

    private static func makeT9MainLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 1
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .main, index: seq)
        }

        let sideMargin = 0.015
        let topMargin = 0.02
        let colGap = 0.014
        let rowGap = 0.024
        let innerW = 1.0 - 2.0 * sideMargin
        let rowH = (1.0 - 2.0 * topMargin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { topMargin + Double(row) * (rowH + rowGap) }

        // 5 columns: left punct (0.14) + 3 T9 cols (0.24 each) + right action (0.14)
        let colFractions: [Double] = [0.14, 0.24, 0.24, 0.24, 0.14]
        let availW = innerW - 4.0 * colGap
        let colW = colFractions.map { $0 * availW }
        var colX: [Double] = []
        var cursor = sideMargin
        for w in colW {
            colX.append(cursor)
            cursor += w + colGap
        }

        let leftPuncts: [(String, KeyAction)] = [
            ("，", .insertText("，")),
            ("。", .insertText("。")),
            ("？", .insertText("？")),
        ]
        for (row, item) in leftPuncts.enumerated() {
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: colX[0], y: rowY(row), width: colW[0], height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
        }

        // 3x3 T9 grid (row 0..2, col 1..3)
        let t9Grid: [[(label: String, action: KeyAction, swipeUp: String?)]] = [
            [
                ("分词", .character("'"), "1"),
                ("ABC", .character("2"), "2"),
                ("DEF", .character("3"), "3"),
            ],
            [
                ("GHI", .character("4"), "4"),
                ("JKL", .character("5"), "5"),
                ("MNO", .character("6"), "6"),
            ],
            [
                ("PQRS", .character("7"), "7"),
                ("TUV", .character("8"), "8"),
                ("WXYZ", .character("9"), "9"),
            ],
        ]
        for row in 0..<3 {
            for col in 0..<3 {
                let cell = t9Grid[row][col]
                keys.append(CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: colX[col + 1], y: rowY(row), width: colW[col + 1], height: rowH),
                    label: cell.label,
                    swipeUpLabel: cell.swipeUp,
                    primaryAction: cell.action,
                    swipeUpAction: cell.swipeUp.map { .insertText($0) }
                ))
            }
        }

        // Right column: backspace, symbols, emoji
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(0), width: colW[4], height: rowH),
            label: "⌫",
            primaryAction: .backspace
        ))
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(1), width: colW[4], height: rowH),
            label: "符",
            primaryAction: .switchLayer(.symbols)
        ))
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(2), width: colW[4], height: rowH),
            label: "😊",
            primaryAction: .openEmojiPanel
        ))

        // Row 3 bottom bar: 123, 🌐, 中/英, 空格, 换行
        let bottomSpec: [(String, KeyAction, Double)] = [
            ("123", .switchLayer(.numbers), 0.14),
            ("🌐", .nextKeyboard, 0.12),
            ("中/英", .toggleLanguage, 0.16),
            ("空格", .space, 0.36),
            ("换行", .enter, 0.22),
        ]
        let bottomAvail = innerW - Double(bottomSpec.count - 1) * colGap
        var bx = sideMargin
        for item in bottomSpec {
            let w = bottomAvail * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: bx, y: rowY(3), width: w, height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
            bx += w + colGap
        }

        return KeyLayer(id: .main, keys: keys)
    }

    /// 6. 双字母 14 键（大键抗误触，点按主字母、上滑次字母）
    public static func compact14Key() -> KeyboardPreset {
        let base = largeKeyAntiMistouch()
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111106")!,
            name: "双字母 14 键",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_14",
            canvas: CanvasConfig(
                portraitHeight: 248,
                landscapeHeight: 176,
                topBarHeight: 56,
                snapGapRadius: 14
            ),
            layers: [
                .main: makeCompact14MainLayer(templateIndex: 6),
                .symbols: makeSymbolsLayer(templateIndex: 6),
                .numbers: makeNumbersLayer(templateIndex: 6),
            ],
            skin: base.skin
        )
    }

    /// 7. 紧凑 18 键（高频单字母 + 低频双字母合并）
    public static func compact18Key() -> KeyboardPreset {
        let base = standard26Key()
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111107")!,
            name: "紧凑 18 键",
            updatedAt: referenceDate,
            inputModeId: "zh_pinyin_18",
            canvas: CanvasConfig(
                portraitHeight: 242,
                landscapeHeight: 172,
                topBarHeight: 56,
                snapGapRadius: 14
            ),
            layers: [
                .main: makeCompact18MainLayer(templateIndex: 7),
                .symbols: makeSymbolsLayer(templateIndex: 7),
                .numbers: makeNumbersLayer(templateIndex: 7),
            ],
            skin: base.skin
        )
    }

    /// 8. 五笔 86 / 音形参考（26 键带字根角标，可配外部五笔/仓颉/音形 Rime 词库）
    public static func wubi86Reference() -> KeyboardPreset {
        let base = standard26Key()
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111108")!,
            name: "五笔 86 / 音形参考",
            updatedAt: referenceDate,
            inputModeId: "zh_wubi_86",
            canvas: CanvasConfig(
                portraitHeight: 236,
                landscapeHeight: 172,
                topBarHeight: 56,
                snapGapRadius: 12
            ),
            layers: [
                .main: makeWubi86MainLayer(templateIndex: 8),
                .symbols: makeSymbolsLayer(templateIndex: 8),
                .numbers: makeNumbersLayer(templateIndex: 8),
            ],
            skin: base.skin
        )
    }

    /// 9. 五笔画 5 键（一丨丿丶乙，适配笔画 Rime 方案）
    public static func stroke5Key() -> KeyboardPreset {
        let base = largeKeyAntiMistouch()
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111109")!,
            name: "五笔画 5 键",
            updatedAt: referenceDate,
            inputModeId: "zh_stroke_5",
            canvas: CanvasConfig(
                portraitHeight: 244,
                landscapeHeight: 176,
                topBarHeight: 56,
                snapGapRadius: 12
            ),
            layers: [
                .main: makeStroke5MainLayer(templateIndex: 9),
                .symbols: makeSymbolsLayer(templateIndex: 9),
                .numbers: makeNumbersLayer(templateIndex: 9),
            ],
            skin: base.skin
        )
    }

    private static func makeCompact14MainLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 1
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .main, index: seq)
        }

        let sideMargin = 0.014
        let topMargin = 0.02
        let colGap = 0.014
        let rowGap = 0.024
        let innerW = 1.0 - 2.0 * sideMargin
        let rowH = (1.0 - 2.0 * topMargin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { topMargin + Double(row) * (rowH + rowGap) }

        let row0: [(String, String, String?)] = [
            ("Q W", "q", "w"), ("E R", "e", "r"), ("T Y", "t", "y"),
            ("U I", "u", "i"), ("O P", "o", "p"),
        ]
        let w5 = (innerW - 4.0 * colGap) / 5.0
        for (col, item) in row0.enumerated() {
            let x = sideMargin + Double(col) * (w5 + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(0), width: w5, height: rowH),
                label: item.0,
                swipeUpLabel: item.2?.uppercased(),
                primaryAction: .character(item.1),
                swipeUpAction: item.2.map { .character($0) }
            ))
        }

        let row1: [(String, String, String?)] = [
            ("A S", "a", "s"), ("D F", "d", "f"), ("G H", "g", "h"),
            ("J K", "j", "k"), ("L", "l", nil),
        ]
        for (col, item) in row1.enumerated() {
            let x = sideMargin + Double(col) * (w5 + colGap)
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x, y: rowY(1), width: w5, height: rowH),
                label: item.0,
                swipeUpLabel: item.2?.uppercased(),
                primaryAction: .character(item.1),
                swipeUpAction: item.2.map { .character($0) }
            ))
        }

        let row2Fractions: [Double] = [0.13, 0.185, 0.185, 0.185, 0.175, 0.14]
        let row2Avail = innerW - 5.0 * colGap
        let row2Specs: [(String, String?, KeyAction, KeyAction?)] = [
            ("⇧", nil, .shift, nil),
            ("Z X", "X", .character("z"), .character("x")),
            ("C V", "V", .character("c"), .character("v")),
            ("B N", "N", .character("b"), .character("n")),
            ("M", nil, .character("m"), nil),
            ("⌫", nil, .backspace, nil),
        ]
        var x2 = sideMargin
        for (idx, item) in row2Specs.enumerated() {
            let w = row2Avail * row2Fractions[idx]
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: x2, y: rowY(2), width: w, height: rowH),
                label: item.0,
                swipeUpLabel: item.1,
                primaryAction: item.2,
                swipeUpAction: item.3
            ))
            x2 += w + colGap
        }

        let bottomSpec: [(String, KeyAction, Double)] = [
            ("123", .switchLayer(.numbers), 0.13),
            ("🌐", .nextKeyboard, 0.11),
            ("中/英", .toggleLanguage, 0.13),
            ("空格", .space, 0.33),
            ("符", .switchLayer(.symbols), 0.11),
            ("换行", .enter, 0.19),
        ]
        let bottomAvail = innerW - Double(bottomSpec.count - 1) * colGap
        var bx = sideMargin
        for item in bottomSpec {
            let w = bottomAvail * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: bx, y: rowY(3), width: w, height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
            bx += w + colGap
        }

        return KeyLayer(id: .main, keys: keys)
    }

    private static func makeCompact18MainLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 1
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .main, index: seq)
        }

        let sideMargin = 0.012
        let topMargin = 0.02
        let colGap = 0.012
        let rowGap = 0.024
        let innerW = 1.0 - 2.0 * sideMargin
        let rowH = (1.0 - 2.0 * topMargin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { topMargin + Double(row) * (rowH + rowGap) }

        let w6 = (innerW - 5.0 * colGap) / 6.0
        let rows: [[(label: String, swipeLabel: String?, primary: KeyAction, swipe: KeyAction?)]] = [
            [
                ("Q W", "W", .character("q"), .character("w")),
                ("E R", "R", .character("e"), .character("r")),
                ("T", "5", .character("t"), .insertText("5")),
                ("Y", "6", .character("y"), .insertText("6")),
                ("U I", "I", .character("u"), .character("i")),
                ("O P", "P", .character("o"), .character("p")),
            ],
            [
                ("A", nil, .character("a"), nil),
                ("S D", "D", .character("s"), .character("d")),
                ("F G", "G", .character("f"), .character("g")),
                ("H", nil, .character("h"), nil),
                ("J K", "K", .character("j"), .character("k")),
                ("L", nil, .character("l"), nil),
            ],
            [
                ("⇧", nil, .shift, nil),
                ("Z X", "X", .character("z"), .character("x")),
                ("C V", "V", .character("c"), .character("v")),
                ("B N", "N", .character("b"), .character("n")),
                ("M", nil, .character("m"), nil),
                ("⌫", nil, .backspace, nil),
            ],
        ]

        for (rIdx, row) in rows.enumerated() {
            for (cIdx, item) in row.enumerated() {
                let x = sideMargin + Double(cIdx) * (w6 + colGap)
                keys.append(CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: x, y: rowY(rIdx), width: w6, height: rowH),
                    label: item.label,
                    swipeUpLabel: item.swipeLabel,
                    primaryAction: item.primary,
                    swipeUpAction: item.swipe
                ))
            }
        }

        let bottomSpec: [(String, KeyAction, Double)] = [
            ("123", .switchLayer(.numbers), 0.13),
            ("🌐", .nextKeyboard, 0.11),
            ("中/英", .toggleLanguage, 0.13),
            ("空格", .space, 0.33),
            ("符", .switchLayer(.symbols), 0.11),
            ("换行", .enter, 0.19),
        ]
        let bottomAvail = innerW - Double(bottomSpec.count - 1) * colGap
        var bx = sideMargin
        for item in bottomSpec {
            let w = bottomAvail * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: bx, y: rowY(3), width: w, height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
            bx += w + colGap
        }

        return KeyLayer(id: .main, keys: keys)
    }

    private static func makeWubi86MainLayer(templateIndex: Int) -> KeyLayer {
        let wubiRoots: [String: String] = [
            "q": "金", "w": "人", "e": "月", "r": "白", "t": "禾",
            "y": "言", "u": "立", "i": "水", "o": "火", "p": "之",
            "a": "工", "s": "木", "d": "大", "f": "土", "g": "王",
            "h": "目", "j": "日", "k": "口", "l": "田",
            "z": "万", "x": "幺", "c": "又", "v": "女", "b": "子", "n": "已", "m": "山",
        ]
        var base = makeMainLayer(templateIndex: templateIndex)
        base.keys = base.keys.map { key in
            var copy = key
            if case let .character(ch) = key.primaryAction, let root = wubiRoots[ch] {
                copy.swipeUpLabel = root
            }
            return copy
        }
        return base
    }

    private static func makeStroke5MainLayer(templateIndex: Int) -> KeyLayer {
        var keys: [CanvasKeySpec] = []
        var seq = 1
        func nextID() -> UUID {
            defer { seq += 1 }
            return makeKeyID(templateIndex: templateIndex, layer: .main, index: seq)
        }

        let sideMargin = 0.015
        let topMargin = 0.02
        let colGap = 0.014
        let rowGap = 0.024
        let innerW = 1.0 - 2.0 * sideMargin
        let rowH = (1.0 - 2.0 * topMargin - 3.0 * rowGap) / 4.0
        func rowY(_ row: Int) -> Double { topMargin + Double(row) * (rowH + rowGap) }

        let colFractions: [Double] = [0.14, 0.24, 0.24, 0.24, 0.14]
        let availW = innerW - 4.0 * colGap
        let colW = colFractions.map { $0 * availW }
        var colX: [Double] = []
        var cursor = sideMargin
        for w in colW {
            colX.append(cursor)
            cursor += w + colGap
        }

        let leftPuncts: [(String, KeyAction)] = [
            ("，", .insertText("，")),
            ("。", .insertText("。")),
            ("？", .insertText("？")),
        ]
        for (row, item) in leftPuncts.enumerated() {
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: colX[0], y: rowY(row), width: colW[0], height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
        }

        let strokeRows: [[(String, String?, KeyAction, KeyAction?)]] = [
            [
                ("一", "横", .character("h"), .insertText("1")),
                ("丨", "竖", .character("s"), .insertText("2")),
                ("丿", "撇", .character("p"), .insertText("3")),
            ],
            [
                ("丶", "点", .character("n"), .insertText("4")),
                ("乙", "折", .character("z"), .insertText("5")),
                ("通配", "*", .character("*"), .insertText("6")),
            ],
            [
                ("分词", "'", .character("'"), .insertText("7")),
                ("编辑", nil, .openTextEditPanel, nil),
                ("悬浮", nil, .toggleFloatingMode, nil),
            ],
        ]
        for row in 0..<3 {
            for col in 0..<3 {
                let cell = strokeRows[row][col]
                keys.append(CanvasKeySpec(
                    id: nextID(),
                    frame: NormalizedRect(x: colX[col + 1], y: rowY(row), width: colW[col + 1], height: rowH),
                    label: cell.0,
                    swipeUpLabel: cell.1,
                    primaryAction: cell.2,
                    swipeUpAction: cell.3
                ))
            }
        }

        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(0), width: colW[4], height: rowH),
            label: "⌫",
            primaryAction: .backspace
        ))
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(1), width: colW[4], height: rowH),
            label: "符",
            primaryAction: .switchLayer(.symbols)
        ))
        keys.append(CanvasKeySpec(
            id: nextID(),
            frame: NormalizedRect(x: colX[4], y: rowY(2), width: colW[4], height: rowH),
            label: "😊",
            primaryAction: .openEmojiPanel
        ))

        let bottomSpec: [(String, KeyAction, Double)] = [
            ("123", .switchLayer(.numbers), 0.14),
            ("🌐", .nextKeyboard, 0.12),
            ("中/英", .toggleLanguage, 0.16),
            ("空格", .space, 0.36),
            ("换行", .enter, 0.22),
        ]
        let bottomAvail = innerW - Double(bottomSpec.count - 1) * colGap
        var bx = sideMargin
        for item in bottomSpec {
            let w = bottomAvail * item.2
            keys.append(CanvasKeySpec(
                id: nextID(),
                frame: NormalizedRect(x: bx, y: rowY(3), width: w, height: rowH),
                label: item.0,
                primaryAction: item.1
            ))
            bx += w + colGap
        }

        return KeyLayer(id: .main, keys: keys)
    }

    private static func makeKeyID(templateIndex: Int, layer: LayerId, index: Int) -> UUID {
        let layerCode: Int = switch layer {
        case .main: 1
        case .symbols: 2
        case .numbers: 3
        }
        let hex = String(format: "22222222-%04X-%04X-0000-%012X", templateIndex, layerCode, index)
        return UUID(uuidString: hex)!
    }
}
