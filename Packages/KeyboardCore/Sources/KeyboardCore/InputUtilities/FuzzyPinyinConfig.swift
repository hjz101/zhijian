import Foundation

/// User-configurable Fuzzy Pinyin (模糊音) pair toggles for full-pinyin input.
public struct FuzzyPinyinConfig: Codable, Hashable, Sendable {
    public static let none = FuzzyPinyinConfig()

    public var zZh: Bool
    public var cCh: Bool
    public var sSh: Bool
    public var nL: Bool
    public var fH: Bool
    public var rL: Bool
    public var anAng: Bool
    public var enEng: Bool
    public var inIng: Bool
    public var ianIang: Bool
    public var uanUang: Bool

    public init(
        zZh: Bool = false,
        cCh: Bool = false,
        sSh: Bool = false,
        nL: Bool = false,
        fH: Bool = false,
        rL: Bool = false,
        anAng: Bool = false,
        enEng: Bool = false,
        inIng: Bool = false,
        ianIang: Bool = false,
        uanUang: Bool = false
    ) {
        self.zZh = zZh
        self.cCh = cCh
        self.sSh = sSh
        self.nL = nL
        self.fH = fH
        self.rL = rL
        self.anAng = anAng
        self.enEng = enEng
        self.inIng = inIng
        self.ianIang = ianIang
        self.uanUang = uanUang
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.zZh = try c.decodeIfPresent(Bool.self, forKey: .zZh) ?? false
        self.cCh = try c.decodeIfPresent(Bool.self, forKey: .cCh) ?? false
        self.sSh = try c.decodeIfPresent(Bool.self, forKey: .sSh) ?? false
        self.nL = try c.decodeIfPresent(Bool.self, forKey: .nL) ?? false
        self.fH = try c.decodeIfPresent(Bool.self, forKey: .fH) ?? false
        self.rL = try c.decodeIfPresent(Bool.self, forKey: .rL) ?? false
        self.anAng = try c.decodeIfPresent(Bool.self, forKey: .anAng) ?? false
        self.enEng = try c.decodeIfPresent(Bool.self, forKey: .enEng) ?? false
        self.inIng = try c.decodeIfPresent(Bool.self, forKey: .inIng) ?? false
        self.ianIang = try c.decodeIfPresent(Bool.self, forKey: .ianIang) ?? false
        self.uanUang = try c.decodeIfPresent(Bool.self, forKey: .uanUang) ?? false
    }

    public var hasAnyEnabled: Bool {
        zZh || cCh || sSh || nL || fH || rL || anAng || enEng || inIng || ianIang || uanUang
    }

    /// Generates standard Rime `speller/algebra` bidirectional `derive` rules for enabled fuzzy pairs.
    public func rimeAlgebraRules() -> [String] {
        var rules: [String] = []
        if zZh {
            rules.append("derive/^z([a-z])/zh$1/")
            rules.append("derive/^zh([a-z])/z$1/")
        }
        if cCh {
            rules.append("derive/^c([a-z])/ch$1/")
            rules.append("derive/^ch([a-z])/c$1/")
        }
        if sSh {
            rules.append("derive/^s([a-z])/sh$1/")
            rules.append("derive/^sh([a-z])/s$1/")
        }
        if nL {
            rules.append("derive/^n([a-z])/l$1/")
            rules.append("derive/^l([a-z])/n$1/")
        }
        if fH {
            rules.append("derive/^f([a-z])/h$1/")
            rules.append("derive/^h([a-z])/f$1/")
        }
        if rL {
            rules.append("derive/^r([a-z])/l$1/")
            rules.append("derive/^l([a-z])/r$1/")
        }
        if anAng {
            rules.append("derive/([a-z])an$/$1ang/")
            rules.append("derive/([a-z])ang$/$1an/")
        }
        if enEng {
            rules.append("derive/([a-z])en$/$1eng/")
            rules.append("derive/([a-z])eng$/$1en/")
        }
        if inIng {
            rules.append("derive/([a-z])in$/$1ing/")
            rules.append("derive/([a-z])ing$/$1in/")
        }
        if ianIang {
            rules.append("derive/([a-z])ian$/$1iang/")
            rules.append("derive/([a-z])iang$/$1ian/")
        }
        if uanUang {
            rules.append("derive/([a-z])uan$/$1uang/")
            rules.append("derive/([a-z])uang$/$1uan/")
        }
        return rules
    }

    /// Generates a `freekey_pinyin.custom.yaml` patch payload for Rime userDataDir.
    public func customPatchYAML() -> String {
        let rules = rimeAlgebraRules()
        guard !rules.isEmpty else { return "" }
        var lines = [
            "patch:",
            "  speller/algebra/+:",
        ]
        for rule in rules {
            lines.append("    - \(rule)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Generates bounded alternative full-pinyin input strings for runtime fuzzy lookup fallback
    /// (without requiring a full Rime prism recompile). Capped at `limit` variants.
    public func alternativePinyinInputs(for rawInput: String, limit: Int = 4) -> [String] {
        guard hasAnyEnabled, !rawInput.isEmpty, rawInput.count <= 24, limit > 0 else {
            return []
        }
        let lower = rawInput.lowercased()
        guard lower.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }

        var variants: [String] = []
        var seen: Set<String> = [lower]

        func addVariant(_ candidate: String) {
            guard variants.count < limit, !candidate.isEmpty, seen.insert(candidate).inserted else { return }
            variants.append(candidate)
        }

        // Initial swaps at start of input.
        let initialPairs: [(Bool, String, String)] = [
            (zZh, "zh", "z"),
            (cCh, "ch", "c"),
            (sSh, "sh", "s"),
            (nL, "n", "l"),
            (fH, "f", "h"),
            (rL, "r", "l"),
        ]
        for (enabled, lhs, rhs) in initialPairs where enabled {
            if lower.hasPrefix(lhs) {
                addVariant(rhs + lower.dropFirst(lhs.count))
            } else if lower.hasPrefix(rhs) {
                addVariant(lhs + lower.dropFirst(rhs.count))
            }
        }

        // Final swaps at end of input.
        let finalPairs: [(Bool, String, String)] = [
            (ianIang, "iang", "ian"),
            (uanUang, "uang", "uan"),
            (anAng, "ang", "an"),
            (enEng, "eng", "en"),
            (inIng, "ing", "in"),
        ]
        for (enabled, lhs, rhs) in finalPairs where enabled {
            if lower.hasSuffix(lhs) {
                addVariant(String(lower.dropLast(lhs.count)) + rhs)
            } else if lower.hasSuffix(rhs) {
                addVariant(String(lower.dropLast(rhs.count)) + lhs)
            }
        }

        return variants
    }
}
