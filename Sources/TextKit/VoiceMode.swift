import Foundation

/// Режим диктовки (пункт 4.1): какие шаги конвейера включены и когда режим выбирается сам.
///
/// ⚠️ Чистый файл, без AppKit: модель и `selectMode` проверяет `Tools/voice-rules-test.sh`.
struct VoiceMode: Codable, Identifiable, Equatable {
    enum AI: String, Codable, CaseIterable { case off, fm, ollama, cloud }
    enum Preset: String, Codable, CaseIterable { case clean, lively, business, custom }
    enum Translate: String, Codable, CaseIterable { case off, apple, ai }
    struct Hotkey: Codable, Equatable {
        var mode: String      // "key" — удержание или переключение как у основного хоткея; "hold" | "toggle" — своё
        var keyCode: Int
        var mods: UInt64
        var label: String
        /// nil — клавиша с модификаторами; "modkey" — одна клавиша-модификатор (keyCode стороны, mods — её маска).
        var kind: String? = nil
    }

    var id: String
    var name: String
    var icon = "mic"
    var builtin = false

    // [R] правила. nil = «как в общих настройках».
    var rules: VoiceRuleOptions?
    var punctuationCommands = false
    var punctuationExceptions = SpokenPunctuation.defaultExceptions
    var smartSpacing = true
    var chatStyle = false          // «Как в чате»: меньше запятых, без точки в конце, с маленькой
    var digits = false             // числа цифрами: правила (SpokenNumbers) и, если включён ИИ, его пункт 5.4
    var paragraphs = false

    // [AI]
    var ai = AI.off
    var preset = Preset.clean
    var customPrompt = ""
    var fallback = AI.off          // .off = вставить текст без ИИ
    var corrections = true         // 5.4 устные исправления
    var fmRussian = true           // русский через FM, хотя Apple его не заявляет (экспериментально)
    var latinTerms = false         // английские слова, записанные кириллицей, — латиницей (LatinRestore, через FM)

    // [T]
    var translate = Translate.off
    var targetLanguage = "en"
    var translateOnlyRussian = true
    var myStyle = false            // перевод ИИ в стиле человека, не дословно (EnglishStyle)

    // Триггеры (4.3)
    var apps: [String] = []
    var domains: [String] = []
    var triggerWords: [String] = []
    var hotkey: Hotkey?

    /// Меняет ли режим текст сильнее правил: тогда путь асинхронный (пункт 7).
    var isAsync: Bool { ai != .off || translate != .off || latinTerms }

    /// Переводить ли текст на языке `lang` (nil — язык не определился: без «только с русского» переводим).
    func wantsTranslate(from lang: String?) -> Bool {
        translate != .off && !VoiceMode.sameLanguage(lang, targetLanguage) && (!translateOnlyRussian || lang == "ru")
    }

    /// «en» и «en-US», «zh-Hans» и «zh» — один язык: сравниваем код без региона и письменности.
    static func sameLanguage(_ a: String?, _ b: String) -> Bool {
        let base = { (s: String) in s.split { $0 == "-" || $0 == "_" }.first.map(String.init) ?? s }
        return a.map { base($0) == base(b) } ?? false
    }
}

extension VoiceMode {
    static let normalID = "normal"
    static let translateID = "translate"

    static let messengers = ["ru.keepcoder.Telegram", "com.tdesktop.Telegram", "com.tinyspeck.slackmacgap",
                             "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "com.hnc.Discord"]

    static let builtins: [VoiceMode] = [
        VoiceMode(id: normalID, name: "Обычный", icon: "mic", builtin: true),
        VoiceMode(id: "clean", name: "Чистка (ИИ)", icon: "sparkles", builtin: true, digits: true, ai: .fm, preset: .clean),
        VoiceMode(id: "lively", name: "Живо", icon: "bubble.left.and.bubble.right", builtin: true, digits: true,
                  ai: .fm, preset: .lively, apps: messengers),
        VoiceMode(id: "business", name: "Деловой", icon: "briefcase", builtin: true, digits: true, paragraphs: true,
                  ai: .fm, preset: .business, apps: ["com.apple.mail", "com.microsoft.Outlook"]),
        // Имя «Перевод EN» — ключ для `title`, показывается «Перевод → <язык>».
        VoiceMode(id: translateID, name: "Перевод EN", icon: "globe", builtin: true,
                  translate: .apple, translateOnlyRussian: false, triggerWords: ["переведи", "translate"]),
    ]

    /// Список из JSON настроек. Каждый режим накладывается на режим по умолчанию, поэтому поля,
    /// которых не было в старой версии, получают значения по умолчанию, а не ломают разбор.
    static func decodeList(_ data: Data) -> [VoiceMode]? {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let base = try? JSONSerialization.jsonObject(
                  with: JSONEncoder().encode(VoiceMode(id: "", name: ""))) as? [String: Any] else { return nil }
        let list = raw.compactMap { item -> VoiceMode? in
            var merged = base.merging(item) { $1 }
            // Раньше у ИИ был свой тумблер чисел (`numbers`, по умолчанию вкл.). Теперь один `digits`:
            // режим с ИИ, где числа были включены, их не теряет.
            if item["digits"] == nil, (item["ai"] as? String ?? "off") != "off", item["numbers"] as? Bool ?? true {
                merged["digits"] = true
            }
            guard let d = try? JSONSerialization.data(withJSONObject: merged) else { return nil }
            return try? JSONDecoder().decode(VoiceMode.self, from: d)
        }
        return list.isEmpty ? nil : withNormal(list)
    }

    /// «Обычный» удалить нельзя: если его нет, возвращаем встроенный.
    static func withNormal(_ list: [VoiceMode]) -> [VoiceMode] {
        list.contains { $0.id == normalID } ? list : [builtins[0]] + list
    }
}

/// Выбор режима (пункт 4.3). Приоритет: хоткей режима → слово-триггер в начале диктовки →
/// приложение → сайт → выбранный вручную → «Обычный».
enum VoiceModeSelect {
    static func selectMode(hotkeyMode: String?, text: String, bundleID: String?, domain: String?,
                           manual: String?, modes: [VoiceMode]) -> (mode: VoiceMode, text: String) {
        let byID = { (id: String?) in id.flatMap { id in modes.first { $0.id == id } } }
        if let m = byID(hotkeyMode) { return (m, text) }
        for m in modes {
            for w in m.triggerWords {
                if let rest = stripTrigger(w, from: text) { return (m, rest) }
            }
        }
        if let b = bundleID, let m = modes.first(where: { $0.apps.contains(b) }) { return (m, text) }
        if let d = domain?.lowercased(),
           let m = modes.first(where: { $0.domains.contains { d == $0.lowercased() || d.hasSuffix("." + $0.lowercased()) } }) {
            return (m, text)
        }
        if let m = byID(manual) { return (m, text) }
        return (byID(VoiceMode.normalID) ?? VoiceMode.builtins[0], text)
    }

    /// «Переведи, я буду…» → «я буду…». Сравнение без учёта регистра и знаков; nil — триггера нет.
    static func stripTrigger(_ trigger: String, from text: String) -> String? {
        let want = words(trigger)
        guard !want.isEmpty else { return nil }
        let ns = text as NSString
        let found = RegexCache.words.matches(in: text, range: NSRange(location: 0, length: ns.length)).prefix(want.count)
        guard found.count == want.count,
              zip(found, want).allSatisfy({ ns.substring(with: $0.0.range).lowercased() == $0.1 }),
              let last = found.last else { return nil }
        let rest = ns.substring(from: NSMaxRange(last.range))
        return String(rest.drop { !$0.isLetter && !$0.isNumber && !"«“(\"".contains($0) })
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
