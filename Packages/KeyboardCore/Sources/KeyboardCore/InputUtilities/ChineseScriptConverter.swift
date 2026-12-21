import Foundation

/// Pure-local, zero-dependency Simplified <-> Traditional Chinese converter.
/// Combines high-frequency phrase disambiguation with Apple Foundation's built-in ICU
/// `Hans-Hant` / `Hant-Hans` transforms (0 KB extra bundle size, < 100 KB runtime overhead).
public enum ChineseScriptConverter {
    private static let hansToHant = StringTransform("Hans-Hant")
    private static let hantToHans = StringTransform("Hant-Hans")

    /// Converts Simplified Chinese text to Traditional Chinese.
    /// Protects disambiguated phrase spans with Private Use Area placeholders before ICU runs
    /// so identity-protected phrases (e.g. 「皇后」「公里」) are never overwritten by ICU.
    public static func toTraditional(_ text: String) -> String {
        convert(text, transform: hansToHant, pairs: s2tPhrases.map { ($0.0, $0.1) })
    }

    /// Converts Traditional Chinese text to Simplified Chinese.
    public static func toSimplified(_ text: String) -> String {
        convert(text, transform: hantToHans, pairs: s2tPhrases.map { ($0.1, $0.0) })
    }

    private static func convert(
        _ text: String,
        transform: StringTransform,
        pairs: [(String, String)]
    ) -> String {
        guard !text.isEmpty else { return text }
        var working = text
        var restorations: [(token: String, target: String)] = []
        var tokenIndex: UInt32 = 0xE000

        for (source, target) in pairs where working.contains(source) {
            // Find an unused PUA scalar as an atomic placeholder that ICU leaves untouched.
            while tokenIndex <= 0xF8FF {
                guard let scalar = UnicodeScalar(tokenIndex) else { break }
                let token = String(scalar)
                tokenIndex += 1
                if !working.contains(token) {
                    working = working.replacingOccurrences(of: source, with: token)
                    restorations.append((token, target))
                    break
                }
            }
        }

        var transformed = working.applyingTransform(transform, reverse: false) ?? working
        for (token, target) in restorations {
            transformed = transformed.replacingOccurrences(of: token, with: target)
        }
        return transformed
    }

    // High-frequency phrase disambiguation where context matters (e.g., 发 -> 髮 vs 發, 面 -> 麵 vs 面).
    private static let s2tPhrases: [(String, String)] = [
        ("头发", "頭髮"), ("发现", "發現"), ("发展", "發展"), ("发送", "發送"), ("发生", "發生"),
        ("后来", "後來"), ("后面", "後面"), ("皇后", "皇后"), ("之后", "之後"), ("以后", "以後"),
        ("里面", "裡面"), ("公里", "公里"), ("家里", "家裡"), ("这里", "這裡"), ("那里", "那裡"),
        ("手机", "手機"), ("电脑", "電腦"), ("软件", "軟件"), ("硬件", "硬件"), ("键盘", "鍵盤"),
        ("输入法", "輸入法"), ("系统", "系統"), ("设置", "設置"), ("网络", "網絡"), ("连接", "連接"),
        ("备份", "備份"), ("恢复", "恢復"), ("二维码", "二維碼"),
        ("台湾", "臺灣"), ("中国", "中國"), ("简体", "簡體"), ("繁体", "繁體"),
        ("干净", "乾淨"), ("干活", "幹活"), ("干部", "幹部"), ("干燥", "乾燥"),
        ("面条", "麵條"), ("面包", "麵包"), ("见面", "見面"), ("界面", "界面"),
        ("出丑", "出醜"), ("丑陋", "醜陋"), ("钟表", "鐘錶"), ("手表", "手錶"),
        ("计划", "計劃"), ("画画", "畫畫"), ("画布", "畫布"), ("皮肤", "皮膚"),
    ]
}
