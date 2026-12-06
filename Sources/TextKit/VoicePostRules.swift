import Foundation

/// Правила постобработки диктовки без ИИ (пункты 3.1–3.3, 3.8): локально, мгновенно, детерминированно.
///
/// ⚠️ ЧИСТЫЙ ФАЙЛ: только Foundation, без AppKit и без синглтонов. Его компилирует отдельно
/// `Tools/voice-rules-test.sh`, и любая зависимость от приложения сломает тест.
struct VoiceRuleOptions: Codable, Equatable {
    var spaces = true       // 3.1 лишние пробелы
    var fillers = true      // 3.2 слова-паразиты
    var repeats = true      // 3.3 «я я» → «я»
    var capitalize = true   // 3.8 заглавная в начале
    var fillersRu = VoicePostRules.defaultFillersRu
    var fillersEn = VoicePostRules.defaultFillersEn
}

enum VoicePostRules {
    static let defaultFillersRu = ["э", "ээ", "эээ", "м", "мм", "ммм", "эм", "хм", "ну", "как бы", "типа",
                                   "короче", "в общем", "значит", "так сказать", "это самое", "блин"]
    static let defaultFillersEn = ["uh", "um", "uhm", "erm", "hmm", "like", "you know", "I mean", "basically",
                                   "actually", "sort of", "kind of"]

    /// Где неоднозначное слово можно удалять. Остальные слова из списков удаляются везде.
    ///
    /// Почему так: «ну», «значит», «like» бывают и паразитами, и полноценными словами
    /// («я ну очень устал», «I like it»). Безопасно удалять их только там, где они точно
    /// вводные: в начале фразы («Ну, я пошёл») и между запятыми («я, значит, пошёл»).
    /// Начало фразы — начало текста или место после «.», «!», «?», «…».
    enum Position { case anywhere, commas, startOrCommas }
    static let ambiguous: [String: Position] = [
        "ну": .startOrCommas, "значит": .commas,
        "like": .commas, "i mean": .startOrCommas, "actually": .commas, "kind of": .commas,
    ]

    static func apply(_ text: String, _ o: VoiceRuleOptions) -> String {
        var s = text
        if o.fillers { s = removeFillers(s, o.fillersRu + o.fillersEn) }
        if o.repeats { s = removeRepeats(s) }
        if o.spaces || o.fillers { s = cleanSpaces(s) }
        if o.capitalize { s = capitalizeFirst(s) }
        return s
    }

    // MARK: 3.1 Пробелы

    static func cleanSpaces(_ text: String) -> String {
        var s = text
        s = re(s, "[ \\t\\u00A0]+", " ")                       // двойные пробелы (переводы строк не трогаем)
        s = re(s, " +([,.!?:;…)»”])", "$1")                    // пробел перед знаком и закрывающей скобкой
        s = re(s, "([(«“]) +", "$1")                            // пробел после открывающей скобки и кавычки
        s = re(s, "^[ ,;]+", "")                                 // хвосты запятых после удалений в начале
        s = re(s, "(?m)^ +| +$", "")                             // пробелы у краёв строк
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 3.2 Паразиты

    static func removeFillers(_ text: String, _ words: [String]) -> String {
        // Длинные фразы раньше коротких: «в общем» не должно разваливаться на «в» + «общем».
        let list = Set(words.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            .sorted { $0.count > $1.count }
        var s = text
        for w in list {
            let pos = ambiguous[w] ?? .anywhere
            let x = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: w)
                .replacingOccurrences(of: " ", with: "\\s+") + "(?![\\p{L}\\p{N}])"
            // Между запятыми: «я, как бы, думаю» → «я думаю». Обе запятые принадлежат вводному слову.
            s = reCI(s, ",\\s*" + x + "\\s*,", "")
            if pos != .commas {
                // Начало фразы: «Ну, как бы, я…» → «как бы, я…» (дальше проход по следующему слову).
                s = reCI(s, "(^|[.!?…]\\s*)" + x + "\\s*,?\\s*", "$1")
            }
            if pos == .anywhere {
                // Конец фразы и середина. Цифра перед «м» — это метры, не трогаем.
                s = reCI(s, "(?<!\\p{N}[ \\t]{0,5})\\s*,?\\s*" + x + "(?=\\s*([.!?…]|$))", "")
                s = reCI(s, "(?<=[^\\p{N}\\s])\\s+" + x + "(\\s*,)?(?=\\s|$)", "")
            }
        }
        // Повторяем, пока есть что удалять: «ну, как бы, я» снимается в несколько проходов.
        return s == text ? s : removeFillers(s, words)
    }

    // MARK: 3.3 Повторы

    /// Ровно два одинаковых слова подряд → одно. Три и больше («да да да») — намеренно, не трогаем.
    static func removeRepeats(_ text: String) -> String {
        let ns = text as NSString
        let words = RegexCache.words
            .matches(in: text, range: NSRange(location: 0, length: ns.length)).map { $0.range }
        var drop: [NSRange] = []   // диапазоны «пробел + второе слово»
        var i = 0
        while i < words.count {
            var j = i
            while j + 1 < words.count,
                  ns.substring(with: words[j + 1]).lowercased() == ns.substring(with: words[i]).lowercased(),
                  ns.substring(with: NSRange(location: NSMaxRange(words[j]),
                                             length: words[j + 1].location - NSMaxRange(words[j])))
                      .allSatisfy({ $0 == " " }) {
                j += 1
            }
            if j == i + 1 {
                drop.append(NSRange(location: NSMaxRange(words[i]), length: NSMaxRange(words[j]) - NSMaxRange(words[i])))
            }
            i = j + 1
        }
        var out = text
        for r in drop.reversed() { out = (out as NSString).replacingCharacters(in: r, with: "") }
        return out
    }

    // MARK: 3.8 Заглавная

    static func capitalizeFirst(_ text: String) -> String {
        guard let i = text.firstIndex(where: { $0.isLetter }) else { return text }
        return text.replacingCharacters(in: i...i, with: String(text[i]).uppercased())
    }

    // MARK: Регулярки

    static func re(_ s: String, _ pattern: String, _ tmpl: String) -> String {
        RegexCache.replace(s, pattern, tmpl)
    }
    static func reCI(_ s: String, _ pattern: String, _ tmpl: String) -> String {
        RegexCache.replace(s, pattern, tmpl, .caseInsensitive)
    }

    // MARK: - «Как в чате»

    /// Запятые, которые в переписке обычно не ставят: перед союзами и вокруг вводных слов.
    static let chatConjunctions = ["что", "чтобы", "если", "когда", "потому что", "который", "которая", "которое",
                                   "которые", "которого", "которой", "котором", "которым", "которых", "где",
                                   "куда", "откуда", "как", "пока", "хотя", "ли",
                                   "that", "because", "if", "when", "which", "while", "so that"]
    static let chatIntro = ["наверное", "кстати", "конечно", "может быть", "видимо", "кажется", "по-моему",
                            "вообще-то", "во-первых", "во-вторых", "в общем", "честно говоря", "например",
                            "к сожалению", "к счастью", "в принципе", "допустим", "похоже", "в смысле",
                            "in theory", "actually", "basically", "honestly", "anyway", "by the way",
                            "of course", "obviously", "probably", "maybe", "well", "so", "I think",
                            "I guess", "for example", "in fact", "to be honest", "though", "too"]

    /// Как пишут в чате: меньше запятых, без точки в конце, предложения с маленькой буквы.
    /// Запятые перед «а» и «но» остаются. Намеренный регистр («I», «NASA», «GitHub», словарь) не трогаем.
    static func chat(_ text: String, keepsCase: (String) -> Bool = { _ in false }) -> String {
        let alt = { (list: [String]) in list.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") }
        let end = "(?![\\p{L}-])"
        var s = text
        // Только пробелы и табы: перевод строки — граница абзаца, его не склеиваем.
        s = reCI(s, ",[ \\t]+((?:\(alt(chatConjunctions)))\(end))", " $1")
        let intro = "((?:\(alt(chatIntro)))\(end))"
        s = reCI(s, ",[ \\t]+\(intro)[ \\t]*,[ \\t]*", " $1 ")                // «он, наверное, прав»
        s = reCI(s, "(^|\\n|[.!?…][ \\t]+)\(intro)[ \\t]*,[ \\t]*", "$1$2 ")   // «Наверное, он прав»
        s = reCI(s, ",[ \\t]+\(intro)(?=[ \\t]*(?:[.!?…\\n]|$))", " $1")       // «он прав, наверное.»
        // Точка в конце — нет. Многоточие, «?» и «!» остаются.
        if s.hasSuffix("."), !s.hasSuffix("..") { s.removeLast() }
        // Маленькая буква в начале предложений — тем же проходом, что «Не начинать с заглавной»
        // (имена, аббревиатуры, «U.S.A» не трогает), плюс «I» и «GitHub».
        return VoiceOutputCase.lowercasedSentenceStarts(s) { SmartSpacing.keepsIntentionalCase($0, keepsCase) }
    }
}

/// Скомпилированные регулярки по шаблону. Компиляция в разы дороже самого поиска: правила диктовки
/// собирали десятки регулярок на каждую фразу (~45 мс на главном потоке до вставки). NSCache
/// потокобезопасен, шаблоны зависят только от списков слов, поэтому после первой диктовки всё из кеша.
enum RegexCache {
    private static let cache = NSCache<NSString, NSRegularExpression>()
    /// Слова из букв и цифр — общий шаблон для токенизации.
    static let words = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+")

    static func rx(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = "\(options.rawValue)|\(pattern)" as NSString
        if let r = cache.object(forKey: key) { return r }
        guard let r = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        cache.setObject(r, forKey: key)
        return r
    }

    static func replace(_ s: String, _ pattern: String, _ tmpl: String,
                        _ options: NSRegularExpression.Options = []) -> String {
        guard let r = rx(pattern, options) else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: tmpl)
    }
}
