import Foundation

/// Латиница для английских слов, которые распознаватель записал кириллицей по звучанию
/// («сеттингс» → «settings»). Parakeet в «Авто» сам так не умеет (у Spokenly то же самое,
/// английский у них возвращает отдельная модель-чистильщик после распознавания).
///
/// Модель (FM) лишь предлагает пары «кириллица → английский». Маленькая модель путается:
/// переводит русские слова и выдумывает. Поэтому пара принимается, только если кусок задевает
/// слово не из русского словаря, звучит похоже на английский вариант и есть в тексте целиком.
///
/// ⚠️ Чистый файл, без AppKit: проверяет `Tools/voice-rules-test.sh`.
enum LatinRestore {
    struct Fix { var cyrillic: String; var english: String }

    /// Кириллические слова, которых нет в русском словаре. Пусто — модель не зовём совсем.
    static func candidates(_ text: String, isRussian: (String) -> Bool) -> [String] {
        var seen = Set<String>()
        return words(text).filter { w in
            w.unicodeScalars.contains(where: isCyrillic) && !isRussian(w) && seen.insert(w.lowercased()).inserted
        }
    }

    /// Принятые пары возвращаются, чтобы их запомнить (`LatinLearned`): в следующий раз без модели.
    static func apply(_ text: String, _ fixes: [Fix], candidates: [String]) -> (text: String, used: [Fix]) {
        let cand = candidates.map { $0.lowercased() }
        var t = text
        var used: [Fix] = []
        for f in fixes {
            let en = f.english.trimmingCharacters(in: .whitespacesAndNewlines)
            guard en.contains(where: \.isLetter), en.unicodeScalars.allSatisfy(\.isASCII) else { continue }
            var span = f.cyrillic.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            var spanWords = words(span).map { $0.lowercased() }
            // Модель иногда копирует слово с опечаткой («сетингс» вместо «сеттингс»): одно слово
            // сопоставляем с ближайшим кандидатом.
            if spanWords.count == 1, !cand.contains(spanWords[0]),
               let near = cand.min(by: { distance($0, spanWords[0]) < distance($1, spanWords[0]) }),
               distance(near, spanWords[0]) <= 2 {
                span = near; spanWords = [near]
            }
            guard spanWords.contains(where: cand.contains), soundsAlike(span, en) else { continue }
            let next = replace(t, [Fix(cyrillic: span, english: en)])
            if next != t { t = next; used.append(Fix(cyrillic: span.lowercased(), english: en)) }
        }
        return (t, used)
    }

    /// Замена целых слов без учёта регистра. Заглавная в начале предложения остаётся заглавной
    /// («Сеттингс» → «Settings»), свой регистр у английского («iPhone», «GitHub») не трогаем.
    static func replace(_ text: String, _ pairs: [Fix]) -> String {
        var t = text
        for p in pairs {
            guard let rx = RegexCache.rx(
                "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: p.cyrillic) + "(?![\\p{L}\\p{N}])",
                .caseInsensitive) else { continue }
            for m in rx.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
                guard let r = Range(m.range, in: t) else { continue }
                let out = t[r].first?.isUppercase == true && !p.english.contains(where: \.isUppercase)
                    ? p.english.prefix(1).uppercased() + p.english.dropFirst() : p.english
                t.replaceSubrange(r, with: out)
            }
        }
        return t
    }

    // MARK: - Похоже ли звучит

    /// Грубая транслитерация обеих сторон и расстояние правки не больше половины длины.
    /// Отсекает выдумки вроде «запушь» → «launch», пропускает «эллоу» → «allow».
    static func soundsAlike(_ cyr: String, _ en: String) -> Bool {
        let a = squash(cyr.lowercased().map { translit[$0] ?? String($0) }.joined())
        var e = en.lowercased()
        for (x, y) in [("ph", "f"), ("c", "k"), ("w", "v"), ("y", "i"), ("q", "k"), ("x", "ks")] {
            e = e.replacingOccurrences(of: x, with: y)
        }
        let b = squash(e)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return Double(distance(a, b)) <= Double(max(a.count, b.count)) * 0.5
    }

    private static let translit: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh", "з": "z",
        "и": "i", "й": "i", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r",
        "с": "s", "т": "t", "у": "u", "ф": "f", "х": "h", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "sh",
        "ъ": "", "ы": "i", "ь": "", "э": "e", "ю": "u", "я": "a",
    ]

    /// Только буквы, двойные схлопнуты: «сеттингс» и «settings» → «setings».
    private static func squash(_ s: String) -> String {
        var out = ""
        for ch in s where ch.isLetter && ch != out.last { out.append(ch) }
        return out
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in stride(from: 1, through: b.count, by: 1) {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return row[b.count]
    }

    private static func isCyrillic(_ u: Unicode.Scalar) -> Bool { (0x0400...0x04FF).contains(u.value) }

    private static func words(_ s: String) -> [String] {
        s.split { !$0.isLetter }.map(String.init)
    }
}
