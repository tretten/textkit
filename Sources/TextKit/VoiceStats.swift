import Foundation

/// Статистика диктовки для экрана «Статистика»: серия дней, темп речи, сэкономленное время, приложения.
///
/// Хранит ТОЛЬКО числа: по дням — слова, секунды речи и число диктовок; по приложениям — слова
/// (ключ — bundle id). Текста нет ни в каком виде (правило проекта). Всё локально, в UserDefaults.
///
/// ⚠️ Чистый файл, без AppKit: расчёт проверяет `Tools/voice-rules-test.sh`.
enum VoiceStats {
    /// Скорость набора, с которой сравниваем речь. 40 слов в минуту — средняя печать.
    static let typingWPM = 40.0

    struct Day: Codable, Equatable { var words = 0; var seconds = 0.0; var count = 0 }

    struct Snapshot {
        var days: [String: Day]        // "yyyy-MM-dd" → итоги дня
        var apps: [String: Int]        // bundle id → слова

        var totalWords: Int { days.values.reduce(0) { $0 + $1.words } }
        var totalSeconds: Double { days.values.reduce(0) { $0 + $1.seconds } }

        /// Слов в минуту по всем диктовкам с известной длиной. nil — данных ещё нет.
        var wpm: Int? {
            let timed = days.values.filter { $0.seconds > 0 }
            let w = timed.reduce(0) { $0 + $1.words }, s = timed.reduce(0) { $0 + $1.seconds }
            guard s >= 5, w > 0 else { return nil }
            return Int((Double(w) / (s / 60)).rounded())
        }

        /// Минуты: сколько заняла бы печать этих слов и сколько заняла речь.
        /// Только дни с известной длиной записи: иначе слова без секунд завышали бы «сэкономлено».
        func minutes(_ keys: [String]? = nil) -> (typing: Double, speaking: Double) {
            let ds = (keys.map { $0.compactMap { days[$0] } } ?? Array(days.values)).filter { $0.seconds > 0 }
            let w = ds.reduce(0) { $0 + $1.words }, s = ds.reduce(0) { $0 + $1.seconds }
            return (Double(w) / VoiceStats.typingWPM, s / 60)
        }

        /// Текущая серия (сегодня или, если сегодня ещё не диктовали, вчера) и самая длинная.
        func streak(today: Date, calendar: Calendar = .current) -> (current: Int, longest: Int) {
            let active = Set(days.filter { $0.value.count > 0 }.keys)
            var current = 0
            var d = today
            if !active.contains(VoiceStats.key(d, calendar)) { d = calendar.date(byAdding: .day, value: -1, to: d)! }
            while active.contains(VoiceStats.key(d, calendar)) {
                current += 1
                d = calendar.date(byAdding: .day, value: -1, to: d)!
            }
            var longest = 0, run = 0
            var prev: Date?
            for k in active.sorted() {
                guard let date = VoiceStats.parse(k, calendar) else { continue }
                if let p = prev, calendar.dateComponents([.day], from: p, to: date).day == 1 { run += 1 } else { run = 1 }
                longest = max(longest, run); prev = date
            }
            return (current, max(longest, current))
        }

        /// Ключи последних `n` дней, включая сегодня.
        static func lastDays(_ n: Int, today: Date, calendar: Calendar = .current) -> [String] {
            (0..<n).map { VoiceStats.key(calendar.date(byAdding: .day, value: -$0, to: today)!, calendar) }
        }
    }

    // MARK: - Хранение

    private static let daysKey = "voiceStatsDays", appsKey = "voiceStatsApps"

    static func load(_ d: UserDefaults = .standard) -> Snapshot {
        let days = (d.data(forKey: daysKey)).flatMap { try? JSONDecoder().decode([String: Day].self, from: $0) } ?? [:]
        let apps = d.dictionary(forKey: appsKey) as? [String: Int] ?? [:]
        return Snapshot(days: days, apps: apps)
    }

    /// Учесть одну диктовку. Зовётся с главного потока (VoiceController).
    static func record(words: Int, seconds: Double, app: String?, now: Date = Date(), _ d: UserDefaults = .standard) {
        guard words > 0 else { return }
        var s = load(d)
        let k = key(now, .current)
        var day = s.days[k] ?? Day()
        day.words += words; day.seconds += max(0, seconds); day.count += 1
        s.days[k] = day
        if let app, !app.isEmpty { s.apps[app, default: 0] += words }
        if let data = try? JSONEncoder().encode(s.days) { d.set(data, forKey: daysKey) }
        d.set(s.apps, forKey: appsKey)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Открытый главный экран перестраивается по нему (иначе цифры стояли бы до переоткрытия).
    static let changed = Notification.Name("app.textkit.voiceStatsChanged")

    // MARK: - Ключи дней

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func parse(_ key: String, _ calendar: Calendar) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
}
