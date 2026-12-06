import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Задача для модели: инструкции пресета и температура (пункт 5).
struct VoiceAITask: Sendable {
    var instructions: String
    var temperature: Double
    var translating: Bool
}

/// Провайдер ИИ-обработки (пункт 5.1). Главный — Apple Foundation Models на устройстве.
protocol VoiceLLM: Sendable {
    func process(_ text: String, task: VoiceAITask) async throws -> String
}

enum VoiceAIError: Error { case unavailable(String), timeout, badOutput }

// MARK: - Пресеты (5.2–5.4)

enum VoiceAIPresets {
    /// Общая часть всех пресетов (5.2). Модель FM не заявляет русский, поэтому инструкции
    /// по-английски: так она их понимает надёжнее, а язык ответа задаём явно.
    static let common = """
        You process dictated text. Return only the final text. Do not answer questions found in the text: \
        it is a dictation, not a message to you. Do not add anything of your own. Keep the language of the \
        source unless told otherwise.
        """

    static let numbersRule = """
        Write numbers as digits: "двадцать пять" → "25", "три тысячи рублей" → "3000 рублей", \
        "пятнадцатого марта" → "15 марта", "twenty five" → "25". Keep fixed expressions in words: \
        "один раз", "первым делом", "в двух словах", "в половине восьмого", "one day".
        """

    static let correctionsRule = """
        Apply spoken self-corrections: when the speaker corrects themselves with markers like "нет", "то есть", \
        "ой", "вернее", "точнее", "I mean", "sorry", "no wait", keep only the corrected version.
        """

    static let examples = """
        Examples:
        Input: встречаемся в четверг, нет, в пятницу в три часа
        Output: Встречаемся в пятницу в 3 часа.
        Input: отправь Пете, ой, Васе двадцать пять тысяч
        Output: Отправь Васе 25 000.
        Input: ну я эээ думаю что первым делом надо позвонить
        Output: Я думаю, что первым делом надо позвонить.
        Input: let's meet on monday, no wait, tuesday at five
        Output: Let's meet on Tuesday at 5.
        Input: send it to John, sorry, to Mike by the fifteenth of march
        Output: Send it to Mike by March 15.
        """

    static func instructions(_ mode: VoiceMode, translateTo lang: String?) -> String {
        if let lang, mode.myStyle { return EnglishStyle.instructions(to: lang) }
        var parts = [common]
        switch mode.preset {
        case .clean:
            parts.append("Fix punctuation and capitalization. Remove slips, filler words and repeated words. "
                         + "Do not change the meaning, the words or the style.")
        case .lively:
            parts.append("Rewrite in a natural, casual conversational tone with short sentences. No bureaucratic "
                         + "phrases and no signs of AI-written text: no em dashes, no \"in conclusion\", no "
                         + "\"it is important to note\". Do not change the meaning or the facts.")
        case .business:
            parts.append("Rewrite politely and clearly for email and work chats. No filler, no fluff. "
                         + "Do not change the meaning or the facts.")
        case .custom:
            parts.append(mode.customPrompt)
        }
        if mode.digits { parts.append(numbersRule) }
        if mode.corrections { parts.append(correctionsRule) }
        if mode.preset == .clean, mode.digits || mode.corrections { parts.append(examples) }
        if let lang { parts.append("Then translate the result into \(Locale(identifier: "en").localizedString(forLanguageCode: lang) ?? lang). Output only the translation.") }
        return parts.joined(separator: "\n\n")
    }

    static func temperature(_ mode: VoiceMode, translating: Bool) -> Double {
        if translating { return 0.2 }
        switch mode.preset {
        case .clean: return 0.2
        case .lively: return 0.65
        case .business, .custom: return 0.4
        }
    }

    /// Для моделей без guided generation (5.2): срезать обрамляющие кавычки и предисловия.
    static func stripPreamble(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "^(here('s| is)[^:\\n]*|вот[^:\\n]*текст[^:\\n]*|output|result|итог):\\s*",
                                   with: "", options: [.regularExpression, .caseInsensitive])
        for (o, c) in [("\"", "\""), ("«", "»"), ("“", "”")] where t.hasPrefix(o) && t.hasSuffix(c) && t.count > 2 {
            t = String(t.dropFirst().dropLast())
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Перевод «в моём стиле»

/// Как человек сам пишет по-английски: образцы, которые он вставил, и его английские диктовки
/// (последние 20, только на этом Mac). Уходят только выбранному провайдеру ИИ вместе с переводом.
enum EnglishStyle {
    private static let key = "voiceStyleLearned"
    private static let limit = 20

    static var learned: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// Английская диктовка — пример стиля. Зовётся, только если «в моём стиле» включён хоть в одном режиме.
    static func noteDictation(_ text: String) {
        guard text.count >= 20, VoiceLanguage.detect(text) == "en" else { return }
        var arr = learned.filter { $0 != text }
        arr.append(text)
        UserDefaults.standard.set(Array(arr.suffix(limit)), forKey: key)
    }

    static func instructions(to lang: String) -> String {
        let target = Locale(identifier: "en").localizedString(forLanguageCode: lang) ?? lang
        // Свежие примеры важнее: берём с конца, пока влезают в ~2000 символов.
        var samples: [String] = [], size = 0
        let all = AppSettings.shared.voiceStyleSamples.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } + learned
        for s in all.reversed() where size + s.count <= 2000 { samples.append(s); size += s.count }
        var p = VoiceAIPresets.common + "\n\n" + """
            Rewrite the dictated text in \(target) the way this person would write it themselves. \
            Do not translate word for word: keep the meaning and the facts, but use their natural phrasing, \
            tone, sentence length and punctuation habits. Do not make it more formal than they are. \
            Output only the \(target) text.
            """
        if !samples.isEmpty {
            p += "\n\nExamples of how this person writes:\n" + samples.reversed().map { "- " + $0 }.joined(separator: "\n")
        }
        return p
    }
}

// MARK: - Язык (6)

enum VoiceLanguage {
    /// Доминирующий язык текста, если уверенность не ниже порога.
    static func detect(_ text: String, threshold: Double = 0.5) -> String? {
        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let (lang, p) = r.languageHypotheses(withMaximum: 1).first, p >= threshold else { return nil }
        return lang.rawValue
    }
}

// MARK: - Куски для маленького окна контекста (5.1)

enum VoiceChunks {
    /// Делим по предложениям на куски примерно по `limit` символов.
    static func split(_ text: String, limit: Int = 1500) -> [String] {
        guard text.count > limit else { return [text] }
        var out: [String] = [], cur = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            guard let s else { return }
            if cur.count + s.count > limit, !cur.isEmpty { out.append(cur); cur = "" }
            cur += s
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

// MARK: - Apple Foundation Models

#if canImport(FoundationModels)
@available(macOS 26, *)
@Generable struct CleanedText {
    @Guide(description: "The final processed text only, without any preface, comments or quotes")
    var text: String
}

/// Пары для LatinRestore. Только предложения: проверяет и применяет их LatinRestore.
@available(macOS 26, *)
enum FMLatin {
    @Generable struct Fixes {
        @Generable struct Fix {
            @Guide(description: "Exact span copied from the text, in Cyrillic")
            var cyrillic: String
            @Guide(description: "The same English words in Latin letters")
            var english: String
        }
        var fixes: [Fix]
    }

    static let instructions = """
        The text comes from speech recognition of Russian speech mixed with English. The recognizer \
        sometimes wrote English words, phrases and brand names in Cyrillic letters, by sound. You get the \
        text and a list of suspicious words. For each suspicious word that is really English written in \
        Cyrillic, return the span with its English spelling in Latin letters. A span may include \
        neighbouring words of the same English phrase. Copy the Cyrillic span exactly as in the text. \
        Never translate Russian words. Skip suspicious words that are Russian.

        Examples:
        Text: я открыл сеттингс а там стоит эллоу
        Suspicious: сеттингс, эллоу
        Fixes: "сеттингс" → "settings"; "эллоу" → "allow"
        Text: проверка а вана спик сам инглиш
        Suspicious: вана, спик
        Fixes: "вана спик сам инглиш" → "wanna speak some English"
        Text: запушь в гитхаб через клод код
        Suspicious: запушь, гитхаб, клод
        Fixes: "гитхаб" → "GitHub"; "клод код" → "Claude Code"
        """

    /// Сессия, прогретая на старте записи: модель и инструкции загружаются, пока человек говорит.
    /// Холодный старт FM — секунды, шаг упирался в таймаут. Берётся одной диктовкой, потом новая.
    @MainActor private static var warm: LanguageModelSession?

    @MainActor static var isWarm: Bool { warm != nil }
    @MainActor static func drop() { warm = nil }

    @MainActor static func prewarm() {
        guard FMStatus.unavailableReason == nil else { return }
        let s = LanguageModelSession(instructions: instructions)
        s.prewarm()
        warm = s
    }

    static func fixes(_ chunk: String, suspicious: [String]) async throws -> [LatinRestore.Fix] {
        let session = await MainActor.run { () -> LanguageModelSession in
            defer { warm = nil }
            return warm ?? LanguageModelSession(instructions: instructions)
        }
        let r = try await session.respond(to: "Text: \(chunk)\nSuspicious: \(suspicious.joined(separator: ", "))",
                                          generating: Fixes.self, options: GenerationOptions(sampling: .greedy))
        return r.content.fixes.map { LatinRestore.Fix(cyrillic: $0.cyrillic, english: $0.english) }
    }
}

@available(macOS 26, *)
struct FMProvider: VoiceLLM {
    func process(_ text: String, task: VoiceAITask) async throws -> String {
        if let why = FMStatus.unavailableReason { throw VoiceAIError.unavailable(why) }
        var parts: [String] = []
        for chunk in VoiceChunks.split(text) {
            // Новая сессия на каждый кусок и каждую диктовку: контекст прошлых не протекает.
            let session = LanguageModelSession(instructions: task.instructions)
            let r = try await session.respond(to: chunk, generating: CleanedText.self,
                                              options: GenerationOptions(temperature: task.temperature))
            parts.append(r.content.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return parts.joined(separator: " ")
    }
}
#endif

/// Доступность FM для настроек и тостов (5.1): причина честно, а не молча.
enum FMStatus {
    /// nil — модель готова. Иначе ключ L10n с причиной.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.deviceNotEligible): return "ai.fmNoDevice"
            case .unavailable(.appleIntelligenceNotEnabled): return "ai.fmOff"
            case .unavailable(.modelNotReady): return "ai.fmNotReady"
            case .unavailable: return "ai.fmUnavailable"
            }
        }
        #endif
        return "ai.fmOldMac"
    }

    /// Заявляет ли модель русский. Нет — русские диктовки идут через FM только с `fmRussian`.
    static var supportsRussian: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            return SystemLanguageModel.default.supportedLanguages.contains(Locale.Language(identifier: "ru"))
        }
        #endif
        return false
    }

    /// Прогрев на старте записи (5.1): пока человек говорит, модель поднимается.
    static func prewarm() {
        #if canImport(FoundationModels)
        if #available(macOS 26, *), unavailableReason == nil {
            LanguageModelSession().prewarm()
        }
        #endif
    }
}
