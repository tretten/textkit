import Foundation

/// Caps Lock как мгновенный переключатель языка — БЕЗ включения самого капса.
///
/// Почему не event tap: замок Caps (LED + верхний регистр) включается в HID-драйвере, НИЖЕ
/// session-тапа — проглатывание flagsChanged событие прячет, но замок уже включён (проверено
/// 24.07 на живой машине: капс загорался, язык не переключался). Ровно поэтому референсный
/// опенсорс (CapsLockSwitcher) идёт другим путём, и мы за ним:
///
/// РЕМАП НА УРОВНЕ HID: usage 0x700000039 (Caps) → 0x700000090 (LANG1, «корейская» клавиша,
/// у которой в macOS НЕТ никакого системного действия — ни замка, ни LED). Применяется через
/// `hidutil property --set UserKeyMapping` (официальный механизм Apple, TN2450: root не нужен,
/// действует на все клавиатуры). Физический Caps приходит к нам обычным keyDown с keyCode 104
/// (LANG1) — EventTap его глотает и переключает язык.
///
/// Свойства механизма:
/// - НЕ переживает перезагрузку (TN2450) → повторно применяем при каждом старте (reconcile).
/// - Глобальный список ремапов. Мы применяем СВОЙ ремап только если список ПУСТ, а снимаем,
///   только если в нём ровно наш (`current()` читает список каждый раз, флагу не верим).
///   Если у пользователя уже есть свои ремапы (Karabiner-style) — НЕ вмешиваемся и пишем в лог.
/// - Снимаем: при выключении тумблера/смене комбинации, при выходе приложения. После падения
///   без restore ремап снимет reconcile() следующего запуска (настройка выключена → remove).
enum CapsRemap {
    /// Виртуальный keyCode, которым LANG1 приходит в CGEventTap.
    static let lang1KeyCode: Int64 = 104

    private static let mappingJSON =
        #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":0x700000039,"HIDKeyboardModifierMappingDst":0x700000090}]}"#

    /// Нужен ли ремап при текущих настройках?
    ///
    /// ⚠️ ДВЕ ФУНКЦИИ, А НЕ ОДНА (21.08.2026, отзыв #160 и ещё несколько до него). Caps Lock можно
    /// отдать либо мгновенной смене языка, либо ручному переключению последнего слова — механизм у
    /// них общий, отличается только то, кого зовём на LANG1. Одновременно两 не бывает: страж
    /// комбинаций (`HotkeyGuard`) сравнивает голые модификаторы по keyCode и не даст назначить
    /// одну клавишу двум функциям.
    static var wanted: Bool {
        let s = AppSettings.shared
        let instant = s.instantSwitchEnabled && s.instantSwitchMode == "modkey" && s.instantSwitchKeyCode == 57
        let manual  = s.hotkeyMode == "modkey" && s.hotkeyKeyCode == 57
        return instant || manual
    }

    /// Привести состояние системы к настройкам. Звать: на старте, после изменения настроек
    /// мгновенного переключения, при выходе (через removeIfOurs). Работает асинхронно (subprocess).
    static func reconcile() {
        let want = wanted
        DispatchQueue.global(qos: .userInitiated).async {
            want ? apply() : removeIfOurs()
        }
    }

    /// Почему Caps-режим не включился. `nil` — всё в порядке.
    ///
    /// ⚠️ ЗАВЕДЕНО, ПОТОМУ ЧТО ОТКАЗ БЫЛ МОЛЧАЛИВЫМ (01.08.2026). Оба провала ниже писались только
    /// в лог, а человек видел ровно одно: тумблер включён, Caps Lock язык не меняет. Дальше он
    /// решает, что сломано приложение, и уходит. Отказ, о котором знает только лог, для человека
    /// неотличим от бага — а причина у нас на руках и объясняется одной строкой.
    enum Failure { case foreignMapping, hidutilFailed }
    private(set) static var failure: Failure? {
        didSet {
            guard failure != oldValue else { return }
            DispatchQueue.main.async { NotificationCenter.default.post(name: .capsRemapStatusChanged, object: nil) }
        }
    }

    private enum Current { case empty, ours, foreign }

    /// Что сейчас в системном списке ремапов. Флагу `capsRemapApplied` не верим: он переживает
    /// перезагрузку, а список нет, и после ребута там могут оказаться чужие ремапы.
    private static func current() -> Current? {
        guard let out = run(["property", "--get", "UserKeyMapping"]) else { return nil }
        func values(_ field: String) -> Set<String> {
            let rx = try! NSRegularExpression(pattern: "HIDKeyboardModifierMapping\(field) = (\\d+)")
            return Set(rx.matches(in: out, range: NSRange(out.startIndex..., in: out))
                .compactMap { Range($0.range(at: 1), in: out).map { String(out[$0]) } })
        }
        let src = values("Src"), dst = values("Dst")
        if src.isEmpty { return .empty }
        // 0x700000039 (Caps) → 0x700000090 (LANG1) в десятичном виде, как печатает hidutil.
        return src == ["30064771129"] && dst == ["30064771216"] ? .ours : .foreign
    }

    private static func apply() {
        switch current() {
        case .ours?:
            AppSettings.shared.capsRemapApplied = true
            failure = nil
        case .empty?:
            if run(["property", "--set", mappingJSON]) != nil {
                AppSettings.shared.capsRemapApplied = true
                failure = nil
                kbLog("caps: ремап Caps→LANG1 применён (hidutil), капс-замок отключён на время режима")
            } else {
                failure = .hidutilFailed
                kbLog("caps: hidutil не отработал — Caps-режим не активирован")
            }
        case .foreign?:
            // Чужие ремапы клавиш (hidutil/Karabiner-скрипты). Молча перезаписать = сломать чужое.
            AppSettings.shared.capsRemapApplied = false
            kbLog("caps: у системы уже есть свои ремапы клавиш — Caps-режим их не трогает и НЕ активирован")
            failure = .foreignMapping
        case nil:
            failure = .hidutilFailed
            kbLog("caps: hidutil не отработал — Caps-режим не активирован")
        }
    }

    static func removeIfOurs() {
        failure = nil   // режим выключают — жаловаться больше не на что
        guard AppSettings.shared.capsRemapApplied else { return }
        // Чистим список, только если в нём ровно наш ремап: чужие (появились после ребута) не трогаем.
        // hidutil не ответил — флаг оставляем, снимем при следующем reconcile.
        guard let cur = current() else { return }
        guard cur == .ours else {
            AppSettings.shared.capsRemapApplied = false
            kbLog("caps: в списке ремапов не только наш — оставляю как есть")
            return
        }
        guard run(["property", "--set", #"{"UserKeyMapping":[]}"#]) != nil else { return }
        AppSettings.shared.capsRemapApplied = false
        kbLog("caps: ремап Caps→LANG1 снят, капс снова обычный")
    }

    /// Синхронный вызов hidutil; nil = не запустился/ненулевой код выхода.
    private static func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
