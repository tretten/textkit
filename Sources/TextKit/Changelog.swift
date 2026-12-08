import Foundation

/// Журнал изменений для пользователя («Что нового»). Дописывать сверху при заметных правках.
/// Кратко, в нашем тоне — не дев-журнал.
enum Changelog {
    struct Release {
        let version: String
        let ru: [String]
        let en: [String]
        /// Версия вышла бетой. ⚠️ ТОЛЬКО ДЛЯ ЗАГОЛОВКА ЗАПИСИ, И ЭТО ВАЖНО (задача 189, автор 26.08).
        /// Заголовок записи историчен: версия действительно вышла бетой, и это остаётся правдой
        /// навсегда. А вот в шапке меню и «О программе» такой флаг начал бы врать: при переводе
        /// в стабильные `promote-to-stable.sh` бинарь НЕ пересобирает, меняется только метка канала
        /// в appcast, и зашитое в сборку слово «бета» пережило бы само событие.
        var beta: Bool = false
    }

    /// ИМЕНА ВЕРСИЙ (решение автора 30.07). Как macOS называет релизы местами в Калифорнии, так мы
    /// называем их мелкими безобидными зверями — той же породы, что наш маскот. Имя привязано к
    /// ДЕСЯТКУ, а не к патчу: все 0.3.x живут под именем Pika, меняется оно семь раз за всю дорогу
    /// до 1.0. Каждое имя проверено на непересечение с Ubuntu: у них двадцать лет на этой теме,
    /// и Quokka с Numbat заняты их свежими релизами, а Pangolin, Meerkat, Koala и Narwhal — старыми.
    ///
    /// Не переводить: имя одинаковое во всех языках интерфейса, как Sonoma или Sequoia.
    /// Незнакомая версия (например будущая 1.1) вернёт nil — шапка меню просто покажет номер.
    private static let codenames: [String: String] = [
        "0.3": "Pika",        // пищуха: пискнула один раз и спряталась — собственно, звук «буп»
        "0.4": "Axolotl",     // аксолотль: всегда улыбается и отращивает обратно потерянное
        "0.5": "Kinkajou",    // кинкажу: ночной, язык 12 см, интересуется только мёдом
        "0.6": "Binturong",   // бинтуронг: пахнет попкорном, и это правда
        "0.7": "Kakapo",      // какапо: нелетающий попугай, при опасности замирает и ждёт
        "0.8": "Olinguito",   // олингито: сто лет лежал в музеях под чужим именем — зверь с не той раскладкой
        "0.9": "Aye-aye",     // ай-ай: стучит по дереву одним длинным пальцем
        "1.0": "Capybara",    // капибара: ничего не делает и всем нравится, потому что уже всё работает
    ]

    /// Имя релиза по номеру версии («0.3.1» → «Pika»). nil, если имени для десятка нет.
    /// Суффиксы третьего разряда не мешают: «0.3.2-dev» тоже даёт «Pika», потому что смотрим десяток.
    static func codename(for version: String) -> String? {
        let p = version.split(separator: ".")
        guard p.count >= 2 else { return nil }
        return codenames["\(p[0]).\(p[1])"]
    }

    /// «0.3.2 · Pika» — версия вместе с именем. ЕДИНЫЙ формат для всех мест, где мы показываем версию:
    /// шапка меню, низ левого списка настроек, «О программе». Через один помощник, чтобы разделитель и
    /// порядок не разъехались по трём файлам. Имени для десятка нет — вернётся просто номер.
    static func versionWithName(_ version: String) -> String {
        codename(for: version).map { "\(version) · \($0)" } ?? version
    }

    static let releases: [Release] = [
        // 0.6 «Binturong» — настройки по задачам и автообновление.
        Release(version: "0.6",
            ru: [
                "TextKit теперь обновляется сам: раз в сутки проверяет новую версию, если вы разрешили. Проверить вручную можно в меню TextKit и в «О программе». Это четвёртый случай, когда приложение выходит в сеть.",
                "Настройки разложены по задачам: семь разделов вместо девяти. Перевод выделенного текста стоит первым в «Тексте и переводе», перевод диктовки — отдельным блоком в «Голосовом наборе», история и доступ — в «Приватности».",
                "Окно приветствия сразу спрашивает, какими кнопками переключать раскладку, диктовать и диктовать с переводом.",
                "На новых установках раскладка по 🌐 переключается без задержки, если вы не назначили на 🌐 что-то своё.",
                "Когда значок TextKit есть в Dock, в строке меню появились обычные меню: TextKit, Файл, Правка, Окно.",
            ],
            en: [
                "TextKit now updates itself: once a day it checks for a new version, if you allow it. You can check by hand in the TextKit menu and in About. This is the fourth case when the app goes online.",
                "Settings are grouped by task: seven sections instead of nine. Translating selected text comes first in Text & Translation, dictation translation has its own block in Voice input, history and access live in Privacy.",
                "The welcome window asks right away which keys switch the layout, start dictation and start dictation with translation.",
                "On new installs the 🌐 key switches the layout without the delay, unless you have given 🌐 another job.",
                "When TextKit shows in the Dock, the menu bar has the usual menus: TextKit, File, Edit, Window.",
            ]),
        // 0.5 «Kinkajou» — первая версия TextKit.
        Release(version: "0.5",
            ru: [
                "Первая версия TextKit: исправление раскладки и голосовой ввод, всё работает на этом Mac без учётных записей и проверки обновлений.",
                "Главный экран показывает статистику диктовки: серию дней, темп речи в словах в минуту, сколько слов надиктовано, сколько времени сэкономлено по сравнению с печатью и в каких приложениях вы диктуете. Хранятся только числа, текст никуда не попадает.",
                "Режимы диктовки: у каждого режима свой хоткей, свой значок и свои правила. Режим можно выбрать по приложению или словом в начале фразы.",
                "Английские слова в русской речи пишутся латиницей: «сеттингс» становится «settings». Это делает Apple Intelligence на самом Mac, а принятые слова запоминаются, и в следующий раз модель уже не нужна.",
                "Числа цифрами без ИИ: «двадцать пять тысяч» превращается в «25 000», «пятнадцатого марта» — в «15 марта».",
                "Режим «Как в чате»: меньше запятых, без точки в конце, предложения с маленькой буквы.",
                "Перевод на английский «в моём стиле»: TextKit учится на ваших английских диктовках и переводит так, как написали бы вы.",
                "Правила обработки текста после диктовки работают в 10–15 раз быстрее (замер: 45 → 3 мс на фразу), поэтому текст появляется в поле раньше.",
                "Длинная диктовка, которая не успела вставиться, больше не теряется, а сохраняется в историю. Эмодзи больше не ломаются при вставке, а громкость возвращается, даже если выйти из приложения посреди диктовки.",
            ],
            en: [
                "The first TextKit release: layout fixing and voice typing, all on this Mac with no accounts and no update checks.",
                "The main screen shows dictation stats: your streak, speaking pace in words per minute, words dictated, time saved compared with typing and the apps you dictate in. Only numbers are stored; your text goes nowhere.",
                "Dictation modes: each mode has its own hotkey, icon and rules. A mode can be picked by app or by a word at the start of the phrase.",
                "English words in Russian speech come out in Latin letters: «сеттингс» becomes “settings”. Apple Intelligence does it on your Mac, and accepted words are remembered so the model is not needed next time.",
                "Numbers as digits without AI: «двадцать пять тысяч» becomes “25 000”, «пятнадцатого марта» becomes “15 марта”.",
                "“Like in chat” style: fewer commas, no period at the end, sentences start in lowercase.",
                "Translation to English “in my style”: TextKit learns from your English dictations and translates the way you would write.",
                "Text rules after dictation run 10–15 times faster (measured: 45 → 3 ms per phrase), so text lands in the field sooner.",
                "A long dictation that missed its moment is no longer lost but saved to history. Emoji no longer break on insert, and volume comes back even if you quit in the middle of a dictation.",
            ]),
    ]
}
