import Foundation
// Таблица проверок для Tools/voice-rules-test.sh. Отдельный main: в приложении эти файлы
// живут без AppKit, поэтому их можно собрать здесь в одиночку.
var fails = 0
func check(_ name: String, _ got: String, _ want: String) {
    if got == want { print("ok   \(name)") } else { fails += 1; print("FAIL \(name)\n     got:  \(got.debugDescription)\n     want: \(want.debugDescription)") }
}
let o = VoiceRuleOptions()
func r(_ s: String) -> String { VoicePostRules.apply(s, o) }
func cmd(_ s: String) -> String { VoicePostRules.apply(SpokenPunctuation.apply(s), o) }

check("паразиты", r("ну короче я эээ хотел сказать"), "Я хотел сказать")
check("ну в середине", r("я ну очень устал"), "Я ну очень устал")
check("I like it", r("I like it"), "I like it")
check("да да да", r("да да да"), "Да да да")
check("повтор", r("мы мы завтра встречаемся"), "Мы завтра встречаемся")
check("пробелы", r("привет ,  как дела ?"), "Привет, как дела?")
check("между запятыми", r("ну, как бы, я думаю"), "Я думаю")
check("значит вводное", r("я, значит, пошёл"), "Я пошёл")
check("значит смысловое", r("это значит много"), "Это значит много")
check("like вводное", r("it was, like, huge"), "It was huge")
check("метры", r("длина 5 м"), "Длина 5 м")
check("паразит в конце", r("я пошёл, короче."), "Я пошёл.")
check("скобки", r("( да )"), "(Да)")
check("пусто", r(""), "")
check("только паразиты", r("ну эээ короче"), "")
check("команды", cmd("купи хлеб запятая молоко точка"), "Купи хлеб, молоко.")
check("команда + знак распознавателя", cmd("купи хлеб, запятая, молоко, точка."), "Купи хлеб, молоко.")
check("исключение", cmd("с моей точки зрения это верно"), "С моей точки зрения это верно")
check("исключение точка зрения", cmd("это точка зрения автора"), "Это точка зрения автора")
check("вопрос и строка", cmd("как дела вопросительный знак новая строка пока"), "Как дела?\nПока")
check("точка с запятой", cmd("раз точка с запятой два"), "Раз; два")
check("en", cmd("buy milk comma bread period"), "Buy milk, bread.")
check("en period of", cmd("a period of time"), "A period of time")

// 3.6 абзацы: шесть предложений по восемь слов → один разрыв после четвёртого.
let sent = (1...6).map { "Предложение номер \($0) состоит ровно из восьми слов." }
let para = SmartParagraphs.apply(sent.joined(separator: " "))
check("абзацы", para, sent[0..<4].joined(separator: " ") + "\n\n" + sent[4...].joined(separator: " "))
check("короткие без абзаца", SmartParagraphs.apply("Да. Нет. Понял. Хорошо. Ладно."), "Да. Нет. Понял. Хорошо. Ладно.")
check("точка внутри слова", SmartParagraphs.apply("Версия 3.5 вышла. Сайт google.com работает, т.е. всё ок."), "Версия 3.5 вышла. Сайт google.com работает, т.е. всё ок.")
check("мессенджер без \\n", SmartParagraphs.flattenNewlines("раз\n\nдва\nтри"), "раз два три")

// 3.5 умные пробелы.
check("после запятой", SmartSpacing.apply("Как дела", before: "т,"), " как дела")
check("после точки", SmartSpacing.apply("следующий шаг", before: "во."), " Следующий шаг")
check("пустое поле", SmartSpacing.apply("привет", before: ""), "Привет")
check("после пробела", SmartSpacing.apply("Мир", before: "ет "), "мир")
check("после скобки", SmartSpacing.apply("Да", before: " ("), "да")
check("не читается", SmartSpacing.apply("Привет", before: nil), "Привет")
check("I", SmartSpacing.apply("I think", before: "nd"), " I think")
check("аббревиатура", SmartSpacing.apply("NASA says", before: "nd"), " NASA says")
check("словарь", SmartSpacing.apply("TextKit рулит", before: "и", keepsCase: { $0 == "TextKit" }), " TextKit рулит")
check("со знака", SmartSpacing.apply(", и ещё", before: "ет"), ", и ещё")

// 4.3 выбор режима.
let modes = VoiceMode.builtins
func sel(_ hk: String? = nil, _ t: String, app: String? = nil, dom: String? = nil, man: String? = nil) -> String {
    let r = VoiceModeSelect.selectMode(hotkeyMode: hk, text: t, bundleID: app, domain: dom, manual: man, modes: modes)
    return r.mode.id + "|" + r.text
}
var bizDom = modes; bizDom[3].domains = ["mail.google.com"]
check("по умолчанию", sel(nil, "привет"), "normal|привет")
check("хоткей важнее всего", sel("clean", "переведи привет", app: "ru.keepcoder.Telegram"), "clean|переведи привет")
check("слово-триггер", sel(nil, "Переведи, я буду через десять минут", app: "com.apple.mail"), "translate|я буду через десять минут")
check("translate en", sel(nil, "translate: hello"), "translate|hello")
check("триггер не в начале", sel(nil, "я сказал переведи"), "normal|я сказал переведи")
check("триггер внутри слова", sel(nil, "переведите деньги"), "normal|переведите деньги")
check("приложение", sel(nil, "привет", app: "ru.keepcoder.Telegram"), "lively|привет")
check("приложение важнее ручного", sel(nil, "привет", app: "com.apple.mail", man: "clean"), "business|привет")
check("сайт", VoiceModeSelect.selectMode(hotkeyMode: nil, text: "x", bundleID: "com.apple.Safari", domain: "mail.google.com", manual: nil, modes: bizDom).mode.id, "business")
check("ручной", sel(nil, "привет", app: "com.apple.Notes", man: "clean"), "clean|привет")
check("неизвестный ручной", sel(nil, "привет", man: "нет такого"), "normal|привет")
let tr = modes.first { $0.id == VoiceMode.translateID }!
check("перевод не с русского", "\(tr.wantsTranslate(from: "pt")),\(tr.wantsTranslate(from: "en-US")),\(tr.wantsTranslate(from: nil))", "true,false,true")
check("старый JSON без полей", VoiceMode.decodeList(#"[{"id":"x","name":"X","ai":"fm"}]"#.data(using: .utf8)!)!.map { "\($0.id):\($0.ai):\($0.smartSpacing)" }.joined(separator: ","), "normal:off:true,x:fm:true")

// Латиница для английских слов (LatinRestore). Словарь — заглушка: «русские» слова перечислены.
let ru: Set<String> = ["проверка", "а", "сам", "инглиш", "и", "русский", "тоже", "я", "открыл", "там", "стоит",
                      "сделай", "в", "до", "пятницы", "файл"]
func lr(_ text: String, _ fixes: [(String, String)]) -> String {
    let c = LatinRestore.candidates(text, isRussian: { ru.contains($0.lowercased()) })
    return LatinRestore.apply(text, fixes.map { LatinRestore.Fix(cyrillic: $0.0, english: $0.1) }, candidates: c).text
}
check("латиница фраза", lr("Проверка. А вана спик сам инглиш и русский тоже.", [("вана спик сам инглиш", "wanna speak some English"), ("русский", "Russian")]),
      "Проверка. А wanna speak some English и русский тоже.")
check("латиница опечатка модели", lr("Я открыл сеттингс, а там стоит эллоу.", [("сетингс", "settings"), ("эллоу", "allow")]),
      "Я открыл settings, а там стоит allow.")
check("латиница выдумка", lr("Сделай коммит и запушь в гитхаб.", [("коммит", "commit"), ("запушь", "launch"), ("гитхаб", "GitHub")]),
      "Сделай commit и запушь в GitHub.")
check("латиница русское слово", lr("Файл до пятницы.", [("пятницы", "Friday"), ("Файл", "file")]), "Файл до пятницы.")
check("латиница заглавная", lr("Сеттингс открыл.", [("сеттингс", "settings")]), "Settings открыл.")
check("латиница свой регистр", lr("Айфон сел.", [("айфон", "iPhone")]), "iPhone сел.")
check("латиница выученное", LatinRestore.replace("Киборд и киборд, кибордист.", [LatinRestore.Fix(cyrillic: "киборд", english: "keyboard")]), "Keyboard и keyboard, кибордист.")
check("латиница что выучено", LatinRestore.apply("я открыл сеттингс", [LatinRestore.Fix(cyrillic: "Сеттингс", english: "settings"), LatinRestore.Fix(cyrillic: "открыл", english: "opened")], candidates: ["сеттингс"]).used.map { "\($0.cyrillic)=\($0.english)" }.joined(), "сеттингс=settings")
check("латиница не латиница", lr("Сеттингс открыл.", [("сеттингс", "сеттинг")]), "Сеттингс открыл.")

// Числа цифрами без ИИ (SpokenNumbers).
let nb = " "
func num(_ s: String) -> String { SpokenNumbers.apply(s) }
check("числа пять или шесть", num("секунд пять или шесть"), "секунд 5 или 6")
check("числа составное", num("двадцать пять тысяч рублей"), "25\(nb)000 рублей")
check("числа тысяча двести", num("тысяча двести метров"), "1200 метров")
check("числа миллионы", num("два миллиона триста тысяч"), "2\(nb)300\(nb)000")
check("числа падеж", num("около двадцати трёх человек"), "около 23 человек")
check("числа сто пять", num("сто пять"), "105")
check("числа подряд", num("пять шесть"), "5 6")
check("числа один", num("он пришёл один"), "он пришёл один")
check("числа двадцать одна", num("двадцать одна страница"), "21 страница")
check("числа тысячи людей", num("тысячи людей"), "тысячи людей")
check("числа устойчивое", num("в двух словах это так"), "в двух словах это так")
check("числа семью", num("с семью друзьями и семью"), "с семью друзьями и семью")
check("числа через дефис", num("два-три дня"), "2-3 дня")
check("числа запятая", num("пять, шесть"), "5, 6")
check("числа тысяч пять", num("тысяч пять или шесть двадцать пять тысяч пять или шесть"), "тысяч 5 или 6 25\(nb)005 или 6")
check("порядковые дата", num("пятнадцатого марта"), "15 марта")
check("порядковые составная дата", num("до двадцать третьего февраля"), "до 23 февраля")
check("порядковые год", num("в две тысячи двадцать шестом году"), "в 2026 году")
check("порядковые двухтысячный", num("в двухтысячном году"), "в 2000 году")
check("порядковые первое мая", num("Первое мая"), "1 мая")
check("порядковые первым делом", num("первым делом позвони"), "первым делом позвони")
check("порядковые этаж", num("на пятом этаже"), "на пятом этаже")
check("порядковые третье", num("третьего января"), "3 января")
check("числа заглавная", num("Пять минут"), "5 минут")

// «Как в чате» (VoicePostRules.chat).
func chat(_ s: String) -> String { VoicePostRules.chat(s) }
check("чат что", chat("Я думаю, что он придёт."), "я думаю что он придёт")
check("чат вводное", chat("Он, наверное, прав."), "он наверное прав")
check("чат вводное в начале", chat("Наверное, он прав. Кстати, завтра встреча."), "наверное он прав. кстати завтра встреча")
check("чат вводное в конце", chat("Он прав, наверное."), "он прав наверное")
check("чат а но", chat("Я пошёл, а он остался, но потом пришёл."), "я пошёл, а он остался, но потом пришёл")
check("чат вопрос", chat("Ты придёшь, если будет время?"), "ты придёшь если будет время?")
check("чат многоточие", chat("Ну что ж..."), "ну что ж...")
check("чат регистр", chat("I think so. GitHub упал. NASA молчит."), "I think so. GitHub упал. NASA молчит")
check("чат который", chat("Файл, который ты прислал, открылся."), "файл который ты прислал, открылся")
check("чат кавычки", chat("Он сказал: «Привет»."), "он сказал: «Привет»")
check("пробелы GitHub", SmartSpacing.apply("GitHub упал", before: "и "), "GitHub упал")
check("пробелы маленькая", SmartSpacing.apply("Привет", before: "", lowerStart: true), "привет")

check("чат английский", chat("In theory, this should be in English now."), "in theory this should be in English now")
check("чат english that", chat("I think, that it works, probably."), "I think that it works probably")
check("чат смесь", chat("Я открыл settings, и, кстати, там всё ок."), "я открыл settings, и кстати там всё ок")

check("миграция чисел", VoiceMode.decodeList(#"[{"id":"a","name":"A","ai":"fm"},{"id":"b","name":"B","ai":"fm","numbers":false},{"id":"c","name":"C"}]"#.data(using: .utf8)!)!.map { "\($0.id):\($0.digits)" }.joined(separator: ","), "normal:false,a:true,b:false,c:false")

// Находки qa.
check("чат абзацы", chat("Я пошёл,\nесли что пиши."), "я пошёл,\nесли что пиши")
check("чат абзац вводное", chat("Готово.\nКстати, завтра."), "готово.\nкстати завтра")
check("чат U.S.A", chat("Он из U.S.A, смотри example.Com."), "он из U.S.A, смотри example.Com")
check("чат имя", chat("Вера придёт."), "Вера придёт")
check("числа маяк", num("второй маяк и первую годовщину"), "второй маяк и первую годовщину")
check("числа пятый год", num("пятый год живу"), "пятый год живу")
check("числа года", num("с первого года"), "с 1 года")
check("числа пятистам", num("по пятистам рублей и с семьюстами"), "по 500 рублей и с 700")
check("числа сорока", num("сорока улетела"), "сорока улетела")
check("числа сорок пять", num("сорока пяти минут"), "45 минут")

// Статистика: серия, рекорд, темп, сэкономленное время.
do {
    let cal = Calendar(identifier: .gregorian)
    let today = cal.date(from: DateComponents(year: 2026, month: 11, day: 23))!
    let day = VoiceStats.Day(words: 120, seconds: 60, count: 2)
    let st = VoiceStats.Snapshot(days: ["2026-11-22": day, "2026-11-21": day, "2026-11-19": day,
                                        "2026-11-18": day, "2026-11-17": day, "2026-11-16": day], apps: [:])
    let k = st.streak(today: today, calendar: cal)
    check("серия со вчера", "\(k.current)", "2")
    check("рекорд", "\(k.longest)", "4")
    check("темп", "\(st.wpm ?? -1)", "120")
    let m = st.minutes()
    check("печать мин", "\(Int(m.typing))", "18")
    check("речь мин", "\(Int(m.speaking))", "6")
    check("пусто темп", "\(VoiceStats.Snapshot(days: [:], apps: [:]).wpm == nil)", "true")
    check("неделя ключи", VoiceStats.Snapshot.lastDays(2, today: today, calendar: cal).joined(separator: ","),
          "2026-11-23,2026-11-22")
}

if fails > 0 { print("\(fails) провал(ов)"); exit(1) }
print("все проверки прошли")
