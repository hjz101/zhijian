import Foundation

/// Curated offline Emoji, Pinyin-to-Emoji lookup, Kaomoji, and quick-symbol catalog (zero network, <100 KB RAM).
public enum EmojiCatalog {
    public struct EmojiEntry: Hashable, Sendable {
        public let emoji: String
        public let keywords: [String]

        public init(_ emoji: String, _ keywords: [String]) {
            self.emoji = emoji
            self.keywords = keywords
        }
    }

    public static let entries: [EmojiEntry] = [
        // 表情与情绪
        EmojiEntry("😀", ["xiao", "kaixin", "hehe", "gaoxing"]),
        EmojiEntry("😄", ["xiao", "kaixin", "daxiao", "haha"]),
        EmojiEntry("😁", ["xiao", "xixi", "kaixin"]),
        EmojiEntry("😂", ["xiaoku", "haha", "xiao", "lei"]),
        EmojiEntry("🤣", ["xiaoku", "haha", "dagun"]),
        EmojiEntry("😊", ["kaixin", "weixiao", "xiao", "haixiu"]),
        EmojiEntry("😇", ["tianshi", "guai"]),
        EmojiEntry("🙂", ["weixiao", "hehe"]),
        EmojiEntry("😉", ["zhayan", "tiaopi"]),
        EmojiEntry("😌", ["fangxin", "shufu"]),
        EmojiEntry("😍", ["huachi", "ai", "xihuan", "se"]),
        EmojiEntry("🥰", ["ai", "xihuan", "xingfu", "kaixin"]),
        EmojiEntry("😘", ["qin", "qinqin", "wen", "me"]),
        EmojiEntry("😋", ["haochi", "chan", "meiwei"]),
        EmojiEntry("😛", ["tushe", "tiaopi"]),
        EmojiEntry("😜", ["tiaopi", "guilian"]),
        EmojiEntry("🤪", ["feng", "gaoxiao"]),
        EmojiEntry("😎", ["ku", "shuai", "mojing"]),
        EmojiEntry("🤩", ["xingxing", "chongbai", "wa"]),
        EmojiEntry("🥳", ["qingzhu", "paidui", "shengri"]),
        EmojiEntry("😏", ["deyi", "huaixiao"]),
        EmojiEntry("😒", ["wuyu", "buxie", "baiyan"]),
        EmojiEntry("😞", ["shiwang", "nanguo"]),
        EmojiEntry("😔", ["nanguo", "yumen", "shiluo"]),
        EmojiEntry("😟", ["danxin", "jiao"]),
        EmojiEntry("😕", ["kunhuo", "wunai"]),
        EmojiEntry("🙁", ["bukaixin", "nanguo"]),
        EmojiEntry("😣", ["tongku", "nanshou"]),
        EmojiEntry("😖", ["jiujie", "nanshou"]),
        EmojiEntry("😫", ["lei", "pibei", "kuailei"]),
        EmojiEntry("😩", ["lei", "wunai"]),
        EmojiEntry("🥺", ["kelian", "baituo", "qiqiu"]),
        EmojiEntry("😢", ["ku", "shangxin", "liulei", "nanguo"]),
        EmojiEntry("😭", ["daku", "ku", "shangxin", "wuwu"]),
        EmojiEntry("😤", ["shengqi", "heng", "qifen"]),
        EmojiEntry("😠", ["shengqi", "fennu", "qi"]),
        EmojiEntry("😡", ["fennu", "shengqi", "baonu"]),
        EmojiEntry("🤯", ["baozha", "zhenjing", "bengkui"]),
        EmojiEntry("😳", ["haixiu", "lianhong", "ganga"]),
        EmojiEntry("🥵", ["re", "haore"]),
        EmojiEntry("🥶", ["leng", "haoleng", "dong"]),
        EmojiEntry("😱", ["jingkong", "xiaren", "tiantian", "wa"]),
        EmojiEntry("😨", ["haipa", "kongju"]),
        EmojiEntry("😰", ["lenggan", "jinzhang", "han"]),
        EmojiEntry("😥", ["han", "wunai"]),
        EmojiEntry("😓", ["han", "ganga", "wuyu"]),
        EmojiEntry("🤗", ["baobao", "yongbao", "bao"]),
        EmojiEntry("🤔", ["sikao", "xiang", "yiwen"]),
        EmojiEntry("🤭", ["touxiao", "wuzui"]),
        EmojiEntry("🤫", ["xu", "anjing", "mimi"]),
        EmojiEntry("🤥", ["shuohuang", "pianz"]),
        EmojiEntry("😶", ["wuyu", "chenmo"]),
        EmojiEntry("😐", ["mianwubiaoqing", "wuyu"]),
        EmojiEntry("😑", ["wuyu", "mianwubiaoqing"]),
        EmojiEntry("😬", ["ganga", "ziya"]),
        EmojiEntry("🙄", ["baiyan", "wuyu"]),
        EmojiEntry("😮", ["jingya", "o"]),
        EmojiEntry("😲", ["zhenjing", "jingya"]),
        EmojiEntry("🥱", ["kun", "haqian"]),
        EmojiEntry("😴", ["shuijiao", "kun", "shui", "wanan"]),
        EmojiEntry("🤤", ["liukoushui", "chan"]),
        EmojiEntry("😵", ["yun", "touyun"]),
        EmojiEntry("🤐", ["bizui", "baomi"]),
        EmojiEntry("🥴", ["zui", "yun"]),
        EmojiEntry("🤢", ["exin", "tu"]),
        EmojiEntry("🤮", ["tu", "outu"]),
        EmojiEntry("🤧", ["ganmao", "penti"]),
        EmojiEntry("😷", ["kouzhao", "shengbing"]),
        EmojiEntry("🤒", ["fashao", "shengbing"]),
        EmojiEntry("🤑", ["qian", "facai"]),
        EmojiEntry("🤠", ["niuzai"]),
        EmojiEntry("😈", ["emo", "huaixiao"]),
        EmojiEntry("👻", ["gui", "youling"]),
        EmojiEntry("💀", ["kulou", "si"]),
        EmojiEntry("💩", ["dabian", "bianbian", "baba"]),
        EmojiEntry("🤡", ["xiaochou"]),
        EmojiEntry("🤖", ["jiqiren", "ai"]),
        // 手势与人物
        EmojiEntry("👍", ["zan", "hao", "bang", "niu", "dianzan", "ok"]),
        EmojiEntry("👎", ["cai", "buhao", "cha"]),
        EmojiEntry("👌", ["ok", "haode", "meiwenti", "xing"]),
        EmojiEntry("✌️", ["ye", "shengli", "jian"]),
        EmojiEntry("🤞", ["zhuyun", "qidao"]),
        EmojiEntry("🤟", ["aini", "yaogun"]),
        EmojiEntry("🤙", ["liu", "666", "dianhua"]),
        EmojiEntry("👏", ["guzhang", "paishou", "bang"]),
        EmojiEntry("🙌", ["huanhu", "wansui", "tai"]),
        EmojiEntry("🙏", ["xiexie", "baituo", "ganxie", "qidao", "heshi"]),
        EmojiEntry("🤝", ["woshou", "hezuo", "chengjiao"]),
        EmojiEntry("💪", ["jiayou", "liliang", "qiang", "jirou"]),
        EmojiEntry("👋", ["zaijian", "baibai", "nihao", "huishou"]),
        EmojiEntry("🤚", ["ting", "baibai"]),
        EmojiEntry("🫶", ["bixin", "ai", "xin"]),
        EmojiEntry("👀", ["kan", "yanjing", "weiguan"]),
        EmojiEntry("🧠", ["danao", "congming", "naodai"]),
        // 爱心与符号
        EmojiEntry("❤️", ["xin", "ai", "aixin", "xihuan", "aini"]),
        EmojiEntry("🧡", ["xin", "chengxin"]),
        EmojiEntry("💛", ["xin", "huangxin"]),
        EmojiEntry("💚", ["xin", "lvxin"]),
        EmojiEntry("💙", ["xin", "lanxin"]),
        EmojiEntry("💜", ["xin", "zixin"]),
        EmojiEntry("🖤", ["heixin", "xin"]),
        EmojiEntry("🤍", ["baixin", "xin"]),
        EmojiEntry("💔", ["xinsui", "shangxin"]),
        EmojiEntry("💕", ["aixin", "xin", "ai"]),
        EmojiEntry("💖", ["aixin", "shanxin"]),
        EmojiEntry("💯", ["manfen", "yibai", "wanmei"]),
        EmojiEntry("💢", ["shengqi", "nu"]),
        EmojiEntry("💥", ["baozha", "peng"]),
        EmojiEntry("💫", ["xingxing", "yun"]),
        EmojiEntry("💦", ["han", "shui"]),
        EmojiEntry("💤", ["shuijiao", "kun"]),
        EmojiEntry("🔥", ["huo", "remen", "niu", "re"]),
        EmojiEntry("✨", ["shanshan", "xingxing", "liang", "mei"]),
        EmojiEntry("⭐", ["xingxing", "xing"]),
        EmojiEntry("🌟", ["xingxing", "shanyao"]),
        EmojiEntry("⚡", ["shandian", "kuai", "dian"]),
        EmojiEntry("🎉", ["qingzhu", "gongxi", "kuaile", "lihua"]),
        EmojiEntry("🎊", ["qingzhu", "gongxi"]),
        EmojiEntry("🎈", ["qiqiu", "shengri"]),
        EmojiEntry("🎁", ["liwu", "shengri"]),
        EmojiEntry("🏆", ["jiangbei", "guanjun", "diyi"]),
        EmojiEntry("🎯", ["mubiao", "zhun"]),
        EmojiEntry("✅", ["dui", "wancheng", "ok", "gou"]),
        EmojiEntry("❌", ["cuo", "bu", "cha"]),
        EmojiEntry("⚠️", ["jinggao", "zhuyi"]),
        EmojiEntry("❓", ["wenhao", "shenme"]),
        EmojiEntry("❗", ["gantanhao", "zhongyao"]),
        EmojiEntry("💡", ["linggan", "zhuyi", "dengpao", "xiangfa"]),
        EmojiEntry("📌", ["zhiding", "tuding", "biaoji"]),
        // 动物与自然
        EmojiEntry("🐶", ["gou", "xiaogou", "wang"]),
        EmojiEntry("🐱", ["mao", "xiaomao", "miao"]),
        EmojiEntry("🐭", ["laoshu", "shu"]),
        EmojiEntry("🐹", ["cangshu"]),
        EmojiEntry("🐰", ["tuzi", "tu"]),
        EmojiEntry("🦊", ["huli"]),
        EmojiEntry("🐻", ["xiong"]),
        EmojiEntry("🐼", ["xiongmao", "guobao"]),
        EmojiEntry("🐨", ["kaola"]),
        EmojiEntry("🐯", ["laohu", "hu"]),
        EmojiEntry("🦁", ["shizi"]),
        EmojiEntry("🐮", ["niu"]),
        EmojiEntry("🐷", ["zhu", "xiaozhu"]),
        EmojiEntry("🐸", ["qingwa", "wa"]),
        EmojiEntry("🐵", ["houzi", "hou"]),
        EmojiEntry("🐔", ["ji"]),
        EmojiEntry("🐧", ["qie"]),
        EmojiEntry("🐦", ["niao"]),
        EmojiEntry("🦆", ["yazi", "ya"]),
        EmojiEntry("🦋", ["hudie"]),
        EmojiEntry("🐟", ["yu", "moyu"]),
        EmojiEntry("🐉", ["long"]),
        EmojiEntry("🌸", ["yinghua", "hua"]),
        EmojiEntry("🌹", ["meigui", "hua"]),
        EmojiEntry("🌻", ["xiangrikui", "hua"]),
        EmojiEntry("🍀", ["siyecao", "xingyun"]),
        EmojiEntry("🌈", ["caihong"]),
        EmojiEntry("☀️", ["taiyang", "qing", "zaoshang", "zaoan"]),
        EmojiEntry("🌙", ["yueliang", "wanan", "wanshang"]),
        EmojiEntry("☁️", ["yun", "yintian"]),
        EmojiEntry("🌧️", ["xiayu", "yu"]),
        EmojiEntry("❄️", ["xue", "xiaxue", "leng"]),
        // 食物与饮品
        EmojiEntry("🍎", ["pingguo", "shuiguo"]),
        EmojiEntry("🍊", ["juzi", "chengzi"]),
        EmojiEntry("🍉", ["xigua", "gua", "chigua"]),
        EmojiEntry("🍓", ["caomei"]),
        EmojiEntry("🍑", ["taozi", "tao"]),
        EmojiEntry("🍔", ["hanbao", "chifan"]),
        EmojiEntry("🍟", ["shutiao"]),
        EmojiEntry("🍕", ["pisa"]),
        EmojiEntry("🍜", ["mian", "lamian", "chifan"]),
        EmojiEntry("🍚", ["mifan", "fan", "chifan", "ganfan"]),
        EmojiEntry("🍣", ["shousi"]),
        EmojiEntry("🥟", ["jiaozi"]),
        EmojiEntry("🍰", ["dangao", "shengri", "tiandian"]),
        EmojiEntry("🎂", ["shengri", "dangao"]),
        EmojiEntry("🍦", ["bingqilin", "xuegao"]),
        EmojiEntry("☕", ["kafei", "cha", "tixing"]),
        EmojiEntry("🍵", ["cha", "lvcha", "hecha"]),
        EmojiEntry("🧋", ["naicha", "zhenzhu"]),
        EmojiEntry("🍺", ["pijiu", "hejiu", "ganbei"]),
        EmojiEntry("🍻", ["ganbei", "hejiu"]),
        EmojiEntry("🥂", ["ganbei", "qingzhu"]),
        // 工作、出行与物件
        EmojiEntry("📱", ["shouji", "dianhua"]),
        EmojiEntry("💻", ["diannao", "bangong", "daima", "gongzuo"]),
        EmojiEntry("⌨️", ["jianpan", "dazi"]),
        EmojiEntry("🎧", ["erji", "yinyue"]),
        EmojiEntry("📷", ["xiangji", "paizhao"]),
        EmojiEntry("📚", ["shu", "xuexi", "dushu"]),
        EmojiEntry("📝", ["biji", "jilu", "xie"]),
        EmojiEntry("📅", ["rili", "riqi", "richeng"]),
        EmojiEntry("⏰", ["naozhong", "shijian", "tixing"]),
        EmojiEntry("💰", ["qian", "facai", "hongbao"]),
        EmojiEntry("🧧", ["hongbao", "facai", "guonian"]),
        EmojiEntry("🚗", ["qiche", "kaiche", "che"]),
        EmojiEntry("✈️", ["feiji", "lvxing", "chuchai"]),
        EmojiEntry("🚀", ["huojian", "qifei", "fabu", "chong"]),
        EmojiEntry("🏠", ["jia", "huijia", "fangzi"]),
        EmojiEntry("🎵", ["yinyue", "ge", "changge"]),
        EmojiEntry("🎮", ["youxi", "wan"]),
        EmojiEntry("⚽", ["zuqiu", "yundong"]),
        EmojiEntry("🏀", ["lanqiu", "yundong"]),
        EmojiEntry("🏃", ["paobu", "yundong", "pao"]),
    ]

    public static let allEmojis: [String] = entries.map(\.emoji)

    public static let kaomojis: [String] = [
        "(｡･ω･｡)", "(≧▽≦)", "( ´▽` )ﾉ", "(๑•̀ㅂ•́)و✧", "(*^▽^*)",
        "(｡♥‿♥｡)", "(づ｡◕‿‿◕｡)づ", "(っ´▽`)っ", "(´･ω･`)", "(T_T)",
        "(；´Д｀)", "(╯°□°）╯︵ ┻━┻", "┬─┬ノ( º _ ºノ)", "¯\\_(ツ)_/¯", "(¬_¬)",
        "(・_・;)", "(⊙_⊙)", "(°ー°〃)", "(；一_一)", "(￣▽￣)",
        "(￣∇￣)", "(ง •̀_•́)ง", "ヽ(✿ﾟ▽ﾟ)ノ", "(☆▽☆)", "(✧ω✧)",
        "(◍•ᴗ•◍)", "(●'◡'●)", "(◕ᴗ◕✿)", "(｡•̀ᴗ-)✧", "(^_−)☆",
        "(>_<)", "(ಥ_ಥ)", "(╥﹏╥)", "(っ˘̩╭╮˘̩)っ", "(´;ω;`)",
        "(｀・ω・´)", "(•̀ᴗ•́)و", "o(*￣▽￣*)ブ", "ヾ(≧▽≦*)o", "(o゜▽゜)o☆",
        "( ´ ▽ ` )", "( ´∀｀)", "(=^･ω･^=)", "ʕ•ᴥ•ʔ", "(ᵔᴥᵔ)",
        "( ˘ ³˘)♥", "(♥ω♥*)", "(｡-人-｡)", "m(_ _)m", "(^_^)/",
    ]

    public static let symbols: [String] = [
        "→", "←", "↑", "↓", "↔", "⇒", "⇐", "⇔",
        "✓", "✗", "★", "☆", "●", "○", "◆", "◇",
        "■", "□", "▲", "△", "▼", "▽", "•", "·",
        "±", "×", "÷", "≈", "≠", "≤", "≥", "∞",
        "°", "℃", "‰", "§", "※", "￥", "€", "£",
    ]

    private static let pinyinIndex: [String: [String]] = {
        var map: [String: [String]] = [:]
        for entry in entries {
            for kw in entry.keywords {
                var list = map[kw, default: []]
                if !list.contains(entry.emoji) {
                    list.append(entry.emoji)
                }
                map[kw] = list
            }
        }
        return map
    }()

    public static func matchingEmojis(forPinyin rawPinyin: String, limit: Int = 2) -> [String] {
        guard limit > 0 else { return [] }
        let normalized = rawPinyin
            .lowercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard !normalized.isEmpty else { return [] }
        guard let matches = pinyinIndex[normalized] else { return [] }
        return Array(matches.prefix(limit))
    }
}
