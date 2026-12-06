import Foundation

/// Умные пробелы и регистр у курсора (пункт 3.5), как в Spokenly: смотрим, что стоит перед
/// кареткой, и подстраиваем начало вставки.
///
/// `before` — последние 1–3 символа перед кареткой. `""` — поле пустое (каретка в начале),
/// `nil` — прочитать не удалось (терминал, поле без Accessibility): тогда ничего не меняем.
///
/// ⚠️ Чистый файл, без AppKit: его компилирует `Tools/voice-rules-test.sh`.
enum SmartSpacing {
    static let opening: Set<Character> = ["(", "[", "{", "«", "“", "„", "\"", "'", "‘"]
    static let sentenceEnd: Set<Character> = [".", "!", "?", "…"]

    /// `lowerStart` — «Как в чате»: начало предложения тоже с маленькой.
    static func apply(_ text: String, before: String?, keepsCase: (String) -> Bool = { _ in false },
                      lowerStart: Bool = false) -> String {
        guard let before, let first = text.first else { return text }
        var out = text
        let last = before.last
        // Пробел в начало: перед кареткой буква, цифра или знак без пробела. Вставка, которая
        // сама начинается со знака («, и ещё»), пробела не получает.
        if let last, !last.isWhitespace, !opening.contains(last),
           !first.isWhitespace, !",.!?…:;)]}»”".contains(first) {
            out = " " + out
        }
        // Регистр первой буквы.
        let prev = before.trimmingCharacters(in: .whitespaces).last
        let startsSentence = before.isEmpty || last == "\n" || prev == nil || sentenceEnd.contains(prev!)
        guard let i = out.firstIndex(where: { $0.isLetter }) else { return out }
        let word = String(out[i...].prefix(while: { $0.isLetter || $0 == "'" || $0 == "’" }))
        if startsSentence, !lowerStart {
            out.replaceSubrange(i...i, with: String(out[i]).uppercased())
        } else if !keepsIntentionalCase(word, keepsCase) {
            out.replaceSubrange(i...i, with: String(out[i]).lowercased())
        }
        return out
    }

    /// Слова, чей регистр намеренный: «I» (и «I'm», «I'll»), аббревиатуры из заглавных («NASA»,
    /// «МВД»), слова, которые пользователь сам записал в словарь с заглавной.
    static func keepsIntentionalCase(_ word: String, _ keepsCase: (String) -> Bool) -> Bool {
        if word == "I" || word.hasPrefix("I'") || word.hasPrefix("I’") { return true }
        let letters = word.filter { $0.isLetter }
        if letters.count >= 2, letters == letters.uppercased() { return true }
        if letters.dropFirst().contains(where: \.isUppercase) { return true }   // «GitHub», «iPhone»
        return keepsCase(word)
    }
}
