import Foundation

/// Голосовые команды пунктуации (пункт 3.7): «точка», «запятая», «новая строка» → знаки.
///
/// Распознаватель часто сам ставит знаки рядом с командой («хлеб, запятая, молоко.»), поэтому
/// команда съедает соседние запятые и точки распознавателя и ставит ровно свой знак.
/// Исключения («точка зрения») маскируются до замены: внутрь слова вставляется невидимый
/// WORD JOINER, команда его не узнаёт, а в конце маркер снимается.
///
/// ⚠️ Чистый файл, без AppKit: его компилирует `Tools/voice-rules-test.sh`.
enum SpokenPunctuation {
    static let defaultExceptions = [
        "точка зрения", "точка доступа", "точка на карте", "точка отсчёта", "точка опоры", "точка роста",
        "a period of", "the period", "period of time", "a dash of", "new line of", "comma separated",
    ]

    /// (фраза, что вставить). Порядок не важен: сортируем по длине, чтобы «точка с запятой»
    /// не развалилась на «точка» + «с запятой».
    static let commands: [(String, String)] = [
        ("точка с запятой", "; "), ("вопросительный знак", "? "), ("восклицательный знак", "! "),
        ("многоточие", "… "), ("двоеточие", ": "), ("запятая", ", "), ("точка", ". "), ("тире", " — "),
        ("новая строка", "\n"), ("новый абзац", "\n\n"),
        ("открыть скобку", " ("), ("закрыть скобку", ") "), ("открыть кавычки", " «"), ("закрыть кавычки", "» "),
        ("full stop", ". "), ("period", ". "), ("comma", ", "), ("question mark", "? "),
        ("exclamation mark", "! "), ("exclamation point", "! "), ("colon", ": "), ("semicolon", "; "),
        ("dash", " — "), ("ellipsis", "… "), ("new line", "\n"), ("new paragraph", "\n\n"),
        ("open parenthesis", " ("), ("close parenthesis", ") "), ("open quote", " “"), ("close quote", "” "),
    ]

    private static let joiner = "\u{2060}"

    static func apply(_ text: String, exceptions: [String] = defaultExceptions) -> String {
        var s = text
        for e in exceptions where !e.isEmpty {
            let pat = "(?<![\\p{L}])(" + word(e) + ")(?![\\p{L}])"
            // Маркер после первой буквы: «т⁠очка зрения» уже не совпадёт с командой «точка».
            s = mask(s, pat)
        }
        let before = s
        for (cmd, mark) in commands.sorted(by: { $0.0.count > $1.0.count }) {
            let pat = "[ \\t]*[,.;:]?[ \\t]*(?<![\\p{L}])" + word(cmd) + "(?![\\p{L}])[ \\t]*[,.]?"
            s = RegexCache.replace(s, pat, NSRegularExpression.escapedTemplate(for: mark), .caseInsensitive)
        }
        if s != before {
            s = RegexCache.replace(s, ",\\s*([.!?…;:])", "$1")
            s = RegexCache.replace(s, "([.!?,;:])[.,]+", "$1")
            s = RegexCache.replace(s, "[ \\t]*\\n[ \\t]*", "\n")
            s = capitalizeSentences(s)
        }
        return s.replacingOccurrences(of: joiner, with: "")
    }

    private static func word(_ phrase: String) -> String {
        NSRegularExpression.escapedPattern(for: phrase).replacingOccurrences(of: " ", with: "\\s+")
    }

    private static func mask(_ s: String, _ pat: String) -> String {
        guard let rx = RegexCache.rx(pat, .caseInsensitive) else { return s }
        var out = s
        for m in rx.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).reversed() {
            let r = m.range(at: 1)
            guard r.length > 1 else { continue }
            let first = (out as NSString).rangeOfComposedCharacterSequence(at: r.location)
            out = (out as NSString).replacingCharacters(in: NSRange(location: NSMaxRange(first), length: 0), with: joiner)
        }
        return out
    }

    /// Заглавная после конца предложения, которое поставила команда («привет. как дела» → «… Как»).
    static func capitalizeSentences(_ s: String) -> String {
        var out = ""
        var upNext = false
        for ch in s {
            if upNext, ch.isLetter { out += ch.uppercased(); upNext = false; continue }
            out.append(ch)
            if ".!?…\n".contains(ch) { upNext = true } else if !ch.isWhitespace { upNext = false }
        }
        return out
    }
}
