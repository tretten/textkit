import AppKit

/// Конвейер режима диктовки (пункт 2): распознанный текст → [R] правила → [AI] → [T] перевод →
/// [P] абзацы → [S] умные пробелы. `WhisperGhosts` и словарь применяет `deliver()` до него,
/// `applyOutputOptions` и вставку — после.
///
/// Логика шагов живёт в чистых файлах (VoicePostRules, SpokenPunctuation, SmartParagraphs,
/// SmartSpacing). Здесь только проводка настроек и чтение экрана. В лог — только длины (принцип №2).
enum VoicePipeline {
    /// С чем пришла диктовка: что было активно в момент НАЧАЛА записи (пункт 4.3).
    struct Context {
        var bundleID: String?
        var hotkeyMode: String?
        /// Длина записи в секундах — для статистики темпа речи (VoiceStats).
        var seconds: Double = 0
    }

    /// Выбрать режим и вырезать слово-триггер. Зовётся с текстом после словаря.
    static func select(_ text: String, _ ctx: Context) -> (mode: VoiceMode, text: String) {
        let s = AppSettings.shared
        return VoiceModeSelect.selectMode(hotkeyMode: ctx.hotkeyMode, text: text, bundleID: ctx.bundleID,
                                          domain: nil, manual: s.voiceCurrentMode, modes: s.voiceModes)
    }

    /// [R] Правила. Голосовые команды раньше паразитов: «точка» не должна стать паразитом.
    static func rules(_ text: String, _ mode: VoiceMode) -> String {
        var t = text
        if mode.punctuationCommands { t = SpokenPunctuation.apply(t, exceptions: mode.punctuationExceptions) }
        t = VoicePostRules.apply(t, mode.rules ?? AppSettings.shared.voiceRules)
        return mode.digits ? SpokenNumbers.apply(t) : t
    }

    /// [P] абзацы и запрет переводов строк в приложениях, где Enter отправляет сообщение.
    static func layout(_ text: String, _ mode: VoiceMode, _ ctx: Context) -> String {
        // «Как в чате» — после ИИ: модель могла вернуть запятые и заглавные.
        let chat = mode.chatStyle ? VoicePostRules.chat(text, keepsCase: VoiceDictionary.shared.keepsCase) : text
        var t = mode.paragraphs ? SmartParagraphs.apply(chat) : chat
        if let b = ctx.bundleID, AppSettings.shared.voiceEnterSendsApps.contains(b), t.contains("\n") {
            t = SmartParagraphs.flattenNewlines(t)
            kbLog("voice: переводы строк убраны — в этом приложении Enter отправляет сообщение")
        }
        return t
    }

    /// [S] Умные пробелы и регистр у курсора. Читает 3 символа перед кареткой (таймаут 50 мс
    /// внутри `AXScreenCheck`); не прочиталось — текст как есть.
    static func spacing(_ text: String, _ mode: VoiceMode) -> String {
        guard mode.smartSpacing else { return text }
        let before = AXScreenCheck.textBeforeCaret(maxLen: 3, emptyField: true)
        return SmartSpacing.apply(text, before: before, keepsCase: VoiceDictionary.shared.keepsCase,
                                  lowerStart: mode.chatStyle)
    }
    // MARK: - [AI] и [T] (асинхронно, пункты 5–7)

    /// Итог асинхронного этапа: текст и ключ L10n для тоста (если что-то пошло не по плану).
    struct Result { var text: String; var toast: String? }

    // Облако: модели с рассуждением молчат до конца ответа, 10 с обрывали длинные диктовки.
    static func timeout(_ p: VoiceMode.AI) -> Double { p == .fm ? 8 : p == .cloud ? 60 : 10 }

    static func provider(_ p: VoiceMode.AI) -> VoiceLLM? {
        switch p {
        case .fm:
            #if canImport(FoundationModels)
            if #available(macOS 26, *) { return FMProvider() }
            #endif
            return nil
        case .ollama: return VoiceAIRemote.ollama()
        case .cloud: return VoiceAIRemote.cloud()
        case .off: return nil
        }
    }

    /// [AI] → [T]. Всё, что не удалось, откатывается к тексту после [R] — диктовка не теряется.
    static func transform(_ input: String, _ m: VoiceMode) async -> Result {
        // [L] до ИИ: модели проще работать с «settings», чем с «сеттингс».
        let ruled = m.latinTerms ? await latin(input, m) : input
        var text = ruled
        var toast: String?
        let lang = VoiceLanguage.detect(ruled)
        let russian = lang == "ru"
        let wantTranslate = m.wantsTranslate(from: lang)
        var translatedByAI = false

        // Провайдеры по порядку: основной, затем запасной. Русский через FM — только если модель
        // его заявляет или в режиме включён экспериментальный «русский через FM».
        let primary: VoiceMode.AI = m.ai == .off ? (m.translate == .ai ? .fm : .off) : m.ai
        var chain = [primary, m.fallback].filter { $0 != .off }
        chain = chain.enumerated().filter { i, p in chain.firstIndex(of: p) == i }.map { $0.1 }
        if russian, !FMStatus.supportsRussian, !m.fmRussian, chain.contains(.fm) {
            kbLog("voice-ai: FM не заявляет русский, в режиме он выключен — FM пропускаю")
            chain.removeAll { $0 == .fm }
        }
        let aiTranslate = wantTranslate && m.translate == .ai
        if !chain.isEmpty, m.ai != .off || aiTranslate {
            let task = VoiceAITask(
                instructions: m.ai == .off
                    ? (m.myStyle ? EnglishStyle.instructions(to: m.targetLanguage)
                       : VoiceAIPresets.common + "\n\nTranslate the text into English. Output only the translation.")
                    : VoiceAIPresets.instructions(m, translateTo: aiTranslate ? m.targetLanguage : nil),
                temperature: VoiceAIPresets.temperature(m, translating: aiTranslate),
                translating: aiTranslate)
            var done = false
            for p in chain {
                guard let llm = provider(p) else { kbLog("voice-ai: провайдер \(p) недоступен"); continue }
                do {
                    let t0 = ProcessInfo.processInfo.systemUptime
                    var out = try await withTimeout(timeout(p)) { try await llm.process(ruled, task: task) }
                    if p != .fm { out = VoiceAIPresets.stripPreamble(out) }
                    kbLog("voice-ai: \(p) \(ruled.count) → \(out.count) симв. за \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))мс")
                    // Защита 5.2: пусто или раздулось вдвое — модель ответила не то. Для перевода
                    // вместо этого проверяем язык результата (пункт 6).
                    if out.isEmpty || (!aiTranslate && out.count > ruled.count * 2) {
                        kbLog("voice-ai: ответ \(p) отброшен (пусто или длиннее вдвое)"); continue
                    }
                    if aiTranslate, !VoiceMode.sameLanguage(VoiceLanguage.detect(out), m.targetLanguage) {
                        kbLog("voice-ai: \(p) вернул не \(m.targetLanguage) — перевод не засчитан")
                        if m.ai == .off { continue }
                        toast = "voice.trNotTarget"
                        // Обработка без перевода ценнее ничего: пусть Apple Translation доделает.
                        text = out; done = true; break
                    }
                    text = out; done = true; translatedByAI = aiTranslate
                    break
                } catch VoiceAIError.unavailable(let why) {
                    kbLog("voice-ai: \(p) недоступен (\(why))"); toast = why
                } catch {
                    kbLog("voice-ai: \(p) ошибка \(type(of: error)) \(errorKind(error))")
                }
            }
            if !done, m.ai != .off { toast = toast ?? "voice.aiFailed" }
        } else if m.ai != .off {
            toast = russian && !FMStatus.supportsRussian ? "ai.fmNoRussian" : "voice.aiFailed"
        }

        // [T] Apple Translation: режим `apple`, либо `ai`, который не смог перевести сам.
        // Язык источника — по тексту; не определился с порогом 0.5 — по тексту же с порогом ниже,
        // затем язык распознавания из настроек. Подставлять «ru» вслепую нельзя: диктуют на любом.
        let fixed = AppSettings.shared.voiceLanguage
        let source = lang ?? VoiceLanguage.detect(text, threshold: 0.3) ?? (fixed == "auto" ? nil : fixed)
        if wantTranslate, !translatedByAI, !VoiceMode.sameLanguage(VoiceLanguage.detect(text), m.targetLanguage),
           !VoiceMode.sameLanguage(source, m.targetLanguage) {
            if let from = source, let t = await appleTranslate(text, from: from, to: m.targetLanguage) {
                if VoiceMode.sameLanguage(VoiceLanguage.detect(t), m.targetLanguage) { text = t; if toast == "voice.trNotTarget" { toast = nil } }
                else { toast = "voice.trNotTarget"; kbLog("voice-tr: результат не \(m.targetLanguage) — вставляю без перевода") }
            } else if source == nil {
                toast = "voice.trNoLang"; kbLog("voice-tr: язык текста не определился — вставляю без перевода")
            } else {
                toast = toast ?? "voice.trNoPack"
            }
        }
        return Result(text: text, toast: toast)
    }

    /// [L] Английские слова, записанные кириллицей, — латиницей (LatinRestore). FM только предлагает
    /// пары, принимает их LatinRestore. Все слова есть в русском словаре — FM не зовём, задержки нет.
    static func latin(_ input: String, _ m: VoiceMode) async -> String {
        // Выученное раньше — сразу, без модели. Не осталось подозрительных слов — модель не зовём.
        let text = LatinRestore.replace(input, LatinLearned.pairs)
        if text != input { kbLog("voice-latin: из выученного заменено, \(input.count) → \(text.count) симв.") }
        let cand = await MainActor.run { () -> [String] in
            let sc = NSSpellChecker.shared
            // Словарь может называться и «ru», и «ru_RU».
            guard let ru = sc.availableLanguages.first(where: { $0.hasPrefix("ru") }) else { return [] }
            return LatinRestore.candidates(text) {
                sc.checkSpelling(of: $0, startingAt: 0, language: ru, wrap: false,
                                 inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            }
        }
        // Как у основного ИИ: русский через FM — только если модель его заявляет или он разрешён в режиме.
        guard !cand.isEmpty, FMStatus.unavailableReason == nil, FMStatus.supportsRussian || m.fmRussian else {
            dropWarmFM(); return text
        }
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            let t0 = ProcessInfo.processInfo.systemUptime
            var fixes: [LatinRestore.Fix] = []
            // Без прогрева (режим выбран словом-триггером) первый ответ идёт с холодного старта: дольше ждём.
            var limit: Double = await MainActor.run { FMLatin.isWarm } ? 4 : 7
            // Таймаут на каждый кусок: сорвался один — пары остальных не теряются.
            for chunk in VoiceChunks.split(text) {
                let here = cand.filter { chunk.localizedCaseInsensitiveContains($0) }
                guard !here.isEmpty else { continue }
                do { fixes += try await withTimeout(limit) { try await FMLatin.fixes(chunk, suspicious: here) } }
                catch { kbLog("voice-latin: ошибка \(type(of: error)) \(errorKind(error))") }
                limit = 4
            }
            let (out, used) = LatinRestore.apply(text, fixes, candidates: cand)
            LatinLearned.add(used)
            kbLog("voice-latin: кандидатов \(cand.count), пар \(fixes.count), выучено \(used.count), изменено: \(out != text) за \(Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))мс")
            return out
        }
        #endif
        return text
    }

    /// Прогретая сессия не пригодилась (режим без латиницы, отмена, нечего проверять) — отпустить память.
    static func dropWarmFM() {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { Task { @MainActor in FMLatin.drop() } }
        #endif
    }

    /// Перевод на устройстве. nil — пакета нет, система старая или таймаут. Если пакета нет —
    /// баннер с докачкой, как у ⌃⌥T, а вставится непереведённый текст.
    @MainActor static func appleTranslate(_ text: String, from: String, to: String) async -> String? {
        #if canImport(Translation)
        if #available(macOS 15, *) {
            guard await TranslationEngine.shared.isInstalled(from: from, to: to) else {
                AppBanner.shared.show(
                    title: L10n.t("tr.needPackTitle"), body: L10n.t("tr.needPackBody"),
                    actions: [.init(title: L10n.t("tr.download"), coral: true) {
                        TranslationEngine.shared.presentDownload(pairs: [(from, to), (to, from)]) { _ in }
                    }])
                return nil
            }
            return await TranslationEngine.shared.translate(text, from: from, to: to)
        }
        #endif
        return nil
    }

    /// Тип ошибки FM без текста (принцип №2).
    private static func errorKind(_ e: Error) -> String {
        if case VoiceAIError.timeout = e { return "timeout" }
        let d = String(describing: e)
        for k in ["guardrailViolation", "contextSizeExceeded", "exceededContextWindowSize",
                  "unsupportedLanguageOrLocale", "assetsUnavailable", "rateLimited"] where d.contains(k) { return k }
        return "other"
    }

    private static func withTimeout<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { g in
            g.addTask { try await op() }
            g.addTask { try await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); throw VoiceAIError.timeout }
            defer { g.cancelAll() }
            return try await g.next()!
        }
    }
}

/// Пары, которые LatinRestore уже принимал: «сеттингс» → «settings». Только на этом Mac, в настройках;
/// забыть — кнопкой у тумблера режима (модель могла ошибиться, а ошибка иначе повторялась бы вечно).
enum LatinLearned {
    private static let key = "voiceLatinLearned"   // [[кириллица, английский]], новые в конце
    private static let limit = 500                 // ponytail: старые вытесняются, хватит с запасом

    static var pairs: [LatinRestore.Fix] {
        (UserDefaults.standard.array(forKey: key) as? [[String]] ?? [])
            .compactMap { $0.count == 2 ? LatinRestore.Fix(cyrillic: $0[0], english: $0[1]) : nil }
            // Та же проверка звучания, что при обучении: пара из старой версии или ошибочная не применяется.
            .filter { LatinRestore.soundsAlike($0.cyrillic, $0.english) }
            // Длинные раньше: «клод код» должно победить «клод».
            .sorted { $0.cyrillic.count > $1.cyrillic.count }
    }

    static var count: Int { pairs.count }

    static func add(_ new: [LatinRestore.Fix]) {
        guard !new.isEmpty else { return }
        var arr = (UserDefaults.standard.array(forKey: key) as? [[String]] ?? [])
        let keys = Set(new.map(\.cyrillic))
        arr.removeAll { keys.contains($0.first ?? "") }
        arr += new.map { [$0.cyrillic, $0.english] }
        UserDefaults.standard.set(Array(arr.suffix(limit)), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
