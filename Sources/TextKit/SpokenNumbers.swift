import Foundation

/// Числа цифрами без ИИ: «пять или шесть секунд» → «5 или 6 секунд», «двадцать пять тысяч» →
/// «25 000». Только русские количественные числительные во всех падежах.
///
/// Чего нет намеренно (ponytail): порядковых («пятнадцатого марта»), дробей и английских чисел.
/// Их делает ИИ-шаг «Числа цифрами». Добавить, если об этом попросят.
///
/// Осторожность: одиночное «один/одна…» остаётся словом («он пришёл один»), одиночные «тысяча»,
/// «миллион» тоже («тысячи людей»), устойчивые выражения из `keep` не трогаются.
///
/// ⚠️ Чистый файл: проверяет `Tools/voice-rules-test.sh`.
enum SpokenNumbers {
    /// Устойчивые выражения: числа в них остаются словами.
    static let keep = ["в двух словах", "на все сто", "в два счёта", "в два счета", "ноль внимания",
                       "ни одного", "ни одной", "ни одну", "семь пятниц", "семи пядей", "в трёх соснах",
                       "в трех соснах", "раз два три", "раз, два, три"]

    private static let keepRx = try! NSRegularExpression(
        pattern: keep.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|"))

    private static let lettersRx = try! NSRegularExpression(pattern: "\\p{L}+")

    private static let leadMults: Set = ["тысяча", "тысячу", "миллион", "миллиард"]

    private enum Kind { case unit, teen, ten, hundred, mult }

    private static let table: [String: (Int, Kind)] = {
        var t: [String: (Int, Kind)] = [:]
        func add(_ v: Int, _ k: Kind, _ forms: String) { for f in forms.split(separator: " ") { t[String(f)] = (v, k) } }
        add(0, .unit, "ноль нуль ноля нуля нулём нулем")
        add(1, .unit, "один одна одно одного одной одному одним одном одну")
        add(2, .unit, "два две двух двум двумя")
        add(3, .unit, "три трёх трех трём трем тремя")
        add(4, .unit, "четыре четырёх четырех четырём четырем четырьмя")
        // «семью» нет: это ещё и «семья» в винительном.
        add(5, .unit, "пять пяти пятью"); add(6, .unit, "шесть шести шестью"); add(7, .unit, "семь семи")
        add(8, .unit, "восемь восьми восемью восьмью"); add(9, .unit, "девять девяти девятью")
        for (v, w) in [(10, "десять"), (11, "одиннадцать"), (12, "двенадцать"), (13, "тринадцать"),
                       (14, "четырнадцать"), (15, "пятнадцать"), (16, "шестнадцать"), (17, "семнадцать"),
                       (18, "восемнадцать"), (19, "девятнадцать")] {
            let stem = w.dropLast()
            add(v, .teen, "\(w) \(stem)и \(stem)ью")
        }
        add(20, .ten, "двадцать двадцати двадцатью"); add(30, .ten, "тридцать тридцати тридцатью")
        add(40, .ten, "сорок сорока")
        add(50, .ten, "пятьдесят пятидесяти пятьюдесятью"); add(60, .ten, "шестьдесят шестидесяти шестьюдесятью")
        add(70, .ten, "семьдесят семидесяти семьюдесятью"); add(80, .ten, "восемьдесят восьмидесяти восемьюдесятью")
        add(90, .ten, "девяносто девяноста")
        add(100, .hundred, "сто ста"); add(200, .hundred, "двести двухсот двумстам двумястами двухстах")
        add(300, .hundred, "триста трёхсот трехсот трёмстам тремстам тремястами трёхстах трехстах")
        add(400, .hundred, "четыреста четырёхсот четырехсот четырёмстам четырехстам четырьмястами четырёхстах четырехстах")
        for (v, nom, obl, ins) in [(500, "пятьсот", "пяти", "пятью"), (600, "шестьсот", "шести", "шестью"),
                                   (700, "семьсот", "семи", "семью"), (800, "восемьсот", "восьми", "восемью"),
                                   (900, "девятьсот", "девяти", "девятью")] {
            add(v, .hundred, "\(nom) \(obl)сот \(obl)стам \(ins)стами \(obl)стах")
        }
        add(1_000, .mult, "тысяча тысячи тысяч тысячу тысячей тысячам тысячами тысячах")
        add(1_000_000, .mult, "миллион миллиона миллионов миллиону миллионом миллионах миллионами")
        add(1_000_000_000, .mult, "миллиард миллиарда миллиардов миллиарду миллиардом миллиардах миллиардами")
        return t
    }()

    private static func rank(_ k: Kind) -> Int {
        switch k { case .unit, .teen: return 1; case .ten: return 2; case .hundred: return 3; case .mult: return 4 }
    }

    static func apply(_ text: String) -> String {
        let ns = text as NSString
        let rx = Self.lettersRx
        let tokens = rx.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
        let lower = text.lowercased() as NSString
        // Диапазоны устойчивых выражений: группы, задевающие их, не трогаем.
        let kept = keepRx.matches(in: lower as String, range: NSRange(location: 0, length: lower.length)).map(\.range)

        var groups: [(range: NSRange, value: Int)] = []
        var i = 0
        while i < tokens.count {
            // Группа: слова-числительные подряд, между ними только пробелы, разряды по убыванию.
            var j = i, total = 0, cur = 0, segLast = 5, words = 0
            var lastMult = Int.max
            while j < tokens.count, let (v, k) = table[lower.substring(with: tokens[j])] {
                if j > i { guard isSpace(ns, tokens[j - 1], tokens[j]) else { break } }
                if k == .mult {
                    // Без числа перед собой — только «тысяча/тысячу/миллион…» («тысяча двести» = 1200).
                    // «тысяч пять» — это «около пяти тысяч», а не 1005.
                    guard words > 0 || Self.leadMults.contains(lower.substring(with: tokens[j])),
                          cur > 0 || total == 0, v < lastMult else { break }
                    total += max(cur, 1) * v; cur = 0; lastMult = v; segLast = 5
                } else {
                    guard fits(k, segLast), !(k == .unit && v == 0 && words > 0) else { break }
                    cur += v; segLast = rank(k)
                }
                words += 1; j += 1
            }
            // Порядковое последним словом — только в датах и годах: «пятнадцатого марта» → «15 марта»,
            // «в две тысячи двадцать шестом году» → «в 2026 году». Иначе («первым делом») — словом.
            var ordinal = false
            if j < tokens.count, let (v, k) = ordinals[lower.substring(with: tokens[j])],
               j > i ? isSpace(ns, tokens[j - 1], tokens[j]) : true,
               j + 1 < tokens.count, isSpace(ns, tokens[j], tokens[j + 1]),
               Self.dateWords.contains(lower.substring(with: tokens[j + 1])) {
                if k == .mult, v < lastMult {
                    total += max(cur, 1) * v; cur = 0; ordinal = true
                } else if k != .mult, fits(k, segLast) {
                    cur += v; ordinal = true
                }
                if ordinal { words += 1; j += 1 }
            }
            if words > 0 {
                let range = NSUnionRange(tokens[i], tokens[j - 1])
                let only = lower.substring(with: tokens[i])
                // «сорока» одна — скорее птица; «около сорока человек» тоже потеряем, это дешевле.
                let single1 = !ordinal && words == 1 && (table[only]?.0 == 1 || only == "сорока")
                let lonelyMult = !ordinal && words == 1 && table[only]?.1 == .mult
                let inKept = kept.contains { NSIntersectionRange($0, range).length > 0 }
                if !single1, !lonelyMult, !inKept { groups.append((range, total + cur)) }
                i = j
            } else {
                i += 1
            }
        }

        var out = text
        for g in groups.reversed() {
            guard let r = Range(g.range, in: out) else { continue }
            out.replaceSubrange(r, with: format(g.value))
        }
        return out
    }

    /// Следующий разряд меньше прошлого: «двадцать пять» можно, «пять шесть» и «двадцать пятнадцать» — нет.
    private static func fits(_ k: Kind, _ segLast: Int) -> Bool {
        rank(k) < segLast && !(segLast == 2 && k == .teen)
    }

    private static func isSpace(_ ns: NSString, _ a: NSRange, _ b: NSRange) -> Bool {
        ns.substring(with: NSRange(location: NSMaxRange(a), length: b.location - NSMaxRange(a))).allSatisfy(\.isWhitespace)
    }

    /// После порядкового: месяц в родительном или «год…».
    /// Слово целиком: «маяк» и «годовщина» не даты. «пятый год» — не год, а срок, поэтому без «год».
    private static let dateWords: Set = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа",
                                         "сентября", "октября", "ноября", "декабря", "года", "году", "годом", "годе"]

    /// Порядковые: основа + окончания всех родов и падежей.
    private static let ordinals: [String: (Int, Kind)] = {
        var t: [String: (Int, Kind)] = [:]
        let ends = ["ый", "ий", "ой", "ого", "ому", "ым", "ом", "ая", "ую", "ое", "ые", "ых", "ыми"]
        let stems: [(String, Int, Kind)] = [
            ("перв", 1, .unit), ("втор", 2, .unit), ("четвёрт", 4, .unit), ("четверт", 4, .unit),
            ("пят", 5, .unit), ("шест", 6, .unit), ("седьм", 7, .unit), ("восьм", 8, .unit), ("девят", 9, .unit),
            ("десят", 10, .teen), ("одиннадцат", 11, .teen), ("двенадцат", 12, .teen), ("тринадцат", 13, .teen),
            ("четырнадцат", 14, .teen), ("пятнадцат", 15, .teen), ("шестнадцат", 16, .teen),
            ("семнадцат", 17, .teen), ("восемнадцат", 18, .teen), ("девятнадцат", 19, .teen),
            ("двадцат", 20, .ten), ("тридцат", 30, .ten), ("сороков", 40, .ten), ("пятидесят", 50, .ten),
            ("шестидесят", 60, .ten), ("семидесят", 70, .ten), ("восьмидесят", 80, .ten), ("девяност", 90, .ten),
            ("сот", 100, .hundred), ("двухсот", 200, .hundred), ("трёхсот", 300, .hundred), ("трехсот", 300, .hundred),
            ("четырёхсот", 400, .hundred), ("четырехсот", 400, .hundred), ("пятисот", 500, .hundred),
            ("шестисот", 600, .hundred), ("семисот", 700, .hundred), ("восьмисот", 800, .hundred),
            ("девятисот", 900, .hundred), ("тысячн", 1000, .mult), ("двухтысячн", 2000, .mult),
        ]
        for (stem, v, k) in stems { for e in ends { t[stem + e] = (v, k) } }
        for f in "третий третьего третьему третьим третьем третья третьей третью третье третьи третьих третьими"
            .split(separator: " ") { t[String(f)] = (3, .unit) }
        return t
    }()

    /// 25000 → «25 000». Обычный пробел: неразрывный незаметно ломает вставку в терминал и таблицы. До 9999 слитно.
    static func format(_ n: Int) -> String {
        guard n >= 10_000 else { return String(n) }
        return groups.string(from: n as NSNumber) ?? String(n)
    }

    private static let groups: NumberFormatter = {
        let f = NumberFormatter(); f.usesGroupingSeparator = true; f.groupingSize = 3; f.groupingSeparator = " "
        return f
    }()
}
