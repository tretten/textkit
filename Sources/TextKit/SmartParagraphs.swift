import Foundation

/// Умные абзацы (пункт 3.6), как в Spokenly: длинная диктовка делится на абзацы на концах
/// предложений. Новый абзац начинается после 45+ слов или после четырёх предложений минимум по
/// четыре слова. Короткие предложения («Да.», «Понял.») в счёт не идут.
///
/// ⚠️ Чистый файл, без AppKit: его компилирует `Tools/voice-rules-test.sh`.
enum SmartParagraphs {
    static func apply(_ text: String, maxWords: Int = 45, sentences: Int = 4, minWords: Int = 4) -> String {
        var out = ""
        var words = 0, longSentences = 0
        var sentence = ""
        func flush(_ end: Bool) {
            out += sentence
            let n = sentence.split(whereSeparator: { $0.isWhitespace }).count
            words += n
            if n >= minWords { longSentences += 1 }
            sentence = ""
            if end, words >= maxWords || longSentences >= sentences {
                out = out.trimmingCharacters(in: .whitespaces) + "\n\n"
                words = 0; longSentences = 0
            }
        }
        var chars = Array(text)[...]
        while let ch = chars.popFirst() {
            if ch == "\n" {                       // абзац, который уже есть, обнуляет счёт
                flush(false); out.append(ch); words = 0; longSentences = 0
                continue
            }
            sentence.append(ch)
            // Конец предложения: знак, за которым пробел. Хвост «...» и «?!» доедаем целиком.
            // «3.5», «google.com», «т.е.» — не конец: после знака не пробел.
            if ".!?…".contains(ch), chars.first.map({ $0.isWhitespace }) ?? true {
                while chars.first == " " { chars.removeFirst() }
                flush(!chars.isEmpty)
                if !chars.isEmpty, !out.hasSuffix("\n") { out.append(" ") }
            }
        }
        flush(false)
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Переводы строк в приложениях, где Enter отправляет сообщение: не вставляем вовсе
    /// (решение владельца продукта), а склеиваем в пробел. Иначе «новая строка» в Telegram
    /// отправила бы недописанное сообщение.
    static func flattenNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "[ \\t]*\\n+[ \\t]*", with: " ", options: .regularExpression)
    }
}
