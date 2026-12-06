import AppKit

/// Экран «Статистика» на главной («Основное»): серия дней, темп речи, надиктовано, сэкономлено,
/// приложения. Данные — `VoiceStats` (только числа). Собирается заново при каждом показе настроек.
enum StatsDashboard {
    static func make(width: CGFloat) -> NSView {
        let s = VoiceStats.load()
        let today = Date()
        let gap: CGFloat = 10

        let row = NSStackView(views: [paceCard(s), wordsCard(s, today), savedCard(s, today)])
        row.orientation = .horizontal; row.spacing = gap; row.alignment = .top; row.distribution = .fillEqually

        var views: [NSView] = [streakCard(s, today), row]
        if let apps = appsCard(s) { views.append(apps) }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical; stack.spacing = gap; stack.alignment = .leading
        for v in views { v.widthAnchor.constraint(equalToConstant: width).isActive = true }
        // Равная высота трёх карточек в ряду — по самой высокой.
        if let first = row.arrangedSubviews.first {
            for v in row.arrangedSubviews.dropFirst() { v.heightAnchor.constraint(equalTo: first.heightAnchor).isActive = true }
        }
        return stack
    }

    // MARK: - Карточки

    private static func streakCard(_ s: VoiceStats.Snapshot, _ today: Date) -> NSView {
        let k = s.streak(today: today)
        let big = bigNumber("\(k.current)", unit: days(k.current))
        var headViews: [NSView] = [big]
        if k.longest > 0 {
            headViews.append(Pill(String(format: L10n.t("stats.longest"), "\(k.longest) \(days(k.longest))"), symbol: "trophy"))
        }
        if s.days.isEmpty { headViews.append(caption(L10n.t("stats.empty"))) }
        // Компактно (ревью apple-design): число и рекорд слева, сетка дней справа в одну строку —
        // иначе статистика выталкивала настройки главного экрана под край окна.
        let left = NSStackView(views: headViews)
        left.orientation = .vertical; left.alignment = .leading; left.spacing = 8
        left.widthAnchor.constraint(equalToConstant: 118).isActive = true
        let map = Heatmap(days: s.days, today: today)
        let row = NSStackView(views: [left, map])
        row.orientation = .horizontal; row.alignment = .top; row.spacing = 14
        return card(title: L10n.t("stats.streak"), body: [row])
    }

    private static func paceCard(_ s: VoiceStats.Snapshot) -> NSView {
        let wpm = s.wpm
        let big = bigNumber(wpm.map { "\($0)" } ?? "—", unit: L10n.t("stats.wpm"))
        var body: [NSView] = [big]
        // «Быстрее печати» — только когда это правда; медленнее печати подпись была бы бессмыслицей.
        if let wpm, Double(wpm) / VoiceStats.typingWPM >= 1.1 {
            let x = Double(wpm) / VoiceStats.typingWPM
            let f = NumberFormatter(); f.maximumFractionDigits = 1; f.minimumFractionDigits = 1
            f.locale = L10n.locale
            body.append(caption(String(format: L10n.t("stats.faster"), f.string(from: x as NSNumber) ?? "\(x)")))
        }
        let g = Gauge(value: Double(wpm ?? 0))
        g.setAccessibilityLabel(String(format: L10n.t("stats.paceA11y"), wpm ?? 0, Int(VoiceStats.typingWPM)))
        body.append(g)
        return card(title: L10n.t("stats.pace"), body: body)
    }

    private static func wordsCard(_ s: VoiceStats.Snapshot, _ today: Date) -> NSView {
        // Всего — общий счётчик приложения: он старше дневной статистики и включает прежние диктовки.
        let total = max(AppSettings.shared.voiceWords, s.totalWords)
        let todayW = s.days[VoiceStats.key(today, .current)]?.words ?? 0
        let week = VoiceStats.Snapshot.lastDays(7, today: today).compactMap { s.days[$0]?.words }.reduce(0, +)
        return card(title: L10n.t("stats.words"), body: [
            bigNumber(grouped(total), unit: nil),
            // Обе полосы — доля от всего надиктованного: одинаковые на вид полосы значат одно и то же.
            BarRow(L10n.t("stats.today"), value: grouped(todayW), fraction: total > 0 ? Double(todayW) / Double(total) : 0),
            BarRow(L10n.t("stats.week"), value: grouped(week), fraction: total > 0 ? Double(week) / Double(total) : 0),
        ])
    }

    private static func savedCard(_ s: VoiceStats.Snapshot, _ today: Date) -> NSView {
        let all = s.minutes()
        let week = s.minutes(VoiceStats.Snapshot.lastDays(7, today: today))
        let saved = max(0, all.typing - all.speaking)
        let weekSaved = max(0, week.typing - week.speaking)
        let top = max(all.typing, all.speaking, 0.001)
        // Плашка «за неделю» — под числом, а не у заголовка: в трети ширины заголовок обрезался.
        var body: [NSView] = [bigDuration(saved)]
        if weekSaved >= 1 {
            body.append(Pill(String(format: L10n.t("stats.savedWeek"), duration(weekSaved)), symbol: nil, tint: .systemGreen))
        }
        return card(title: L10n.t("stats.saved"), body: body + [
            BarRow(L10n.t("stats.typingAt"), value: duration(all.typing),
                   fraction: all.typing / top),
            BarRow(L10n.t("stats.speaking"), value: duration(all.speaking), fraction: all.speaking / top),
        ])
    }

    private static func appsCard(_ s: VoiceStats.Snapshot) -> NSView? {
        let total = s.apps.values.reduce(0, +)
        guard total > 0 else { return nil }
        let sorted = s.apps.sorted { $0.value > $1.value }
        let top = sorted.prefix(3)
        var rows: [NSView] = top.map { id, w in
            let (name, icon) = appInfo(id)
            return BarRow(name, value: "\(grouped(w)) · \(percent(w, total))", fraction: Double(w) / Double(total), icon: icon)
        }
        let rest = sorted.dropFirst(3)
        if !rest.isEmpty {
            let w = rest.reduce(0) { $0 + $1.value }
            rows.append(BarRow(String(format: L10n.t("stats.otherApps"), rest.count), value: "\(grouped(w)) · \(percent(w, total))",
                               fraction: Double(w) / Double(total),
                               icon: NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)))
        }
        return card(title: L10n.t("stats.apps"), body: rows)
    }

    // MARK: - Сборка

    private static func card(title: String, body: [NSView]) -> NSView {
        let head = NSTextField(labelWithString: title)
        head.font = .systemFont(ofSize: 13, weight: .semibold)
        head.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [head] + body)
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 8
        stack.setCustomSpacing(6, after: head)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let c = CardView()
        c.wantsLayer = true
        c.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: c.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: c.bottomAnchor, constant: -14),
        ])
        for v in [head] + body {
            // Плашка — по своей ширине, но не шире карточки (в трети ширины длинная строка обрежется).
            (v is Pill ? v.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor)
                       : v.widthAnchor.constraint(equalTo: stack.widthAnchor)).isActive = true
        }
        return c
    }

    private static func bigNumber(_ n: String, unit: String?) -> NSView {
        let s = NSMutableAttributedString(string: n, attributes: bigAttrs)
        if let unit {
            s.append(NSAttributedString(string: " " + unit, attributes: unitAttrs))
        }
        let l = NSTextField(labelWithAttributedString: s)
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    /// Цифры крупно и моноширинно (не прыгают при смене значения), единицы — мелко и серым.
    private static let bigAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold), .foregroundColor: NSColor.labelColor]
    private static let unitAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]

    /// «5 ч 41 мин»: числа как у остальных карточек, «ч» и «мин» — как единица в «102 сл/мин».
    private static func bigDuration(_ minutes: Double) -> NSView {
        let m = Int(minutes.rounded())
        let (h, mi) = (L10n.t("dur.big.h"), L10n.t("dur.big.min"))
        let parts: [(String, String)] = m < 60 ? [("\(m)", mi)] : [("\(m / 60)", h), ("\(m % 60)", mi)]
        let s = NSMutableAttributedString()
        for (n, u) in parts {
            s.append(NSAttributedString(string: n, attributes: bigAttrs))
            s.append(NSAttributedString(string: u, attributes: unitAttrs))
        }
        return NSTextField(labelWithAttributedString: s)
    }

    private static func caption(_ t: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: t)
        l.font = .systemFont(ofSize: 11.5); l.textColor = .secondaryLabelColor
        return l
    }

    // MARK: - Форматы

    static func days(_ n: Int) -> String {
        L10n.plural("x.day", n)
    }

    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        if m < 60 { return String(format: L10n.t("dur.min"), m) }
        return String(format: L10n.t("dur.hm"), m / 60, m % 60)
    }

    private static func grouped(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal
        f.locale = L10n.locale
        return f.string(from: n as NSNumber) ?? "\(n)"
    }

    private static func percent(_ part: Int, _ total: Int) -> String {
        "\(Int((Double(part) / Double(max(total, 1)) * 100).rounded()))%"
    }

    private static func appInfo(_ bundleID: String) -> (String, NSImage?) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            // Приложение удалили: показываем хвост идентификатора («com.foo.Bar» → «Bar»).
            let name = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            return (name, NSImage(systemSymbolName: "app", accessibilityDescription: nil))
        }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }
}

// MARK: - Мелкие виды

/// Капсула с подписью: «🏆 Рекорд 4 дня», «+24 мин за неделю».
private final class Pill: NSView {
    private let tint: NSColor?
    init(_ text: String, symbol: String?, tint: NSColor? = nil) {
        self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: 11.5, weight: .medium)
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        l.textColor = tint ?? .secondaryLabelColor
        var views: [NSView] = [l]
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            let iv = NSImageView(image: img)
            iv.contentTintColor = .secondaryLabelColor
            iv.symbolConfiguration = .init(pointSize: 10, weight: .medium)
            views.insert(iv, at: 0)
        }
        let st = NSStackView(views: views)
        st.spacing = 4; st.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([st.leadingAnchor.constraint(equalTo: leadingAnchor), st.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     st.topAnchor.constraint(equalTo: topAnchor), st.bottomAnchor.constraint(equalTo: bottomAnchor)])
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(text)
    }
    required init?(coder: NSCoder) { fatalError() }

    // Фон пересчитывается при смене темы: cgColor от динамического цвета иначе застывает.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 9; layer?.cornerCurve = .continuous
        layer?.backgroundColor = (tint ?? .labelColor).withAlphaComponent(tint == nil ? 0.07 : 0.14).cgColor
    }
}

/// Строка «название — значение» с полосой доли под ней.
private final class BarRow: NSView {
    private let fraction: Double
    init(_ name: String, value: String, fraction: Double, icon: NSImage? = nil) {
        self.fraction = min(1, max(0, fraction.isFinite ? fraction : 0))
        super.init(frame: .zero)
        let n = NSTextField(labelWithString: name)
        n.font = .systemFont(ofSize: 12.5); n.lineBreakMode = .byTruncatingTail
        n.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let v = NSTextField(labelWithString: value)
        v.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); v.textColor = .secondaryLabelColor
        v.setContentCompressionResistancePriority(.required, for: .horizontal)
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        var views: [NSView] = [n, spacer, v]
        if let icon {
            let iv = NSImageView(image: icon)
            iv.imageScaling = .scaleProportionallyUpOrDown
            iv.widthAnchor.constraint(equalToConstant: 16).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 16).isActive = true
            views.insert(iv, at: 0)
        }
        let st = NSStackView(views: views)
        st.orientation = .horizontal; st.spacing = 6; st.alignment = .centerY
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([
            st.leadingAnchor.constraint(equalTo: leadingAnchor), st.trailingAnchor.constraint(equalTo: trailingAnchor),
            st.topAnchor.constraint(equalTo: topAnchor), heightAnchor.constraint(equalToConstant: 24),
        ])
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel("\(name): \(value)")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = NSRect(x: 0, y: 0, width: bounds.width, height: 4)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
        guard fraction > 0 else { return }
        NSColor.labelColor.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: max(4, r.width * fraction), height: 4), xRadius: 2, yRadius: 2).fill()
    }
    override var isFlipped: Bool { false }
}

/// Сетка дней: столбец — неделя, строка — день недели. Темнее — больше слов. Недель столько,
/// сколько влезает в ширину. Наведение показывает день и число слов, сегодня обведено.
private final class Heatmap: NSView, NSViewToolTipOwner {
    private let days: [String: VoiceStats.Day]
    private let today: Date
    private let cal = Calendar.current
    private let size: CGFloat = 11, gap: CGFloat = 3, top: CGFloat = 16
    private var step: CGFloat { size + gap }

    init(days: [String: VoiceStats.Day], today: Date) {
        self.days = days; self.today = today
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: top + 7 * step - gap).isActive = true
        setAccessibilityElement(true); setAccessibilityRole(.image)
        let active = days.values.filter { $0.count > 0 }.count
        setAccessibilityLabel(String(format: L10n.t("stats.heatmapA11y"), active))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    private var weeks: Int { max(4, Int((bounds.width + gap) / step)) }
    private var start: Date {
        let weekday = (cal.component(.weekday, from: today) - cal.firstWeekday + 7) % 7
        return cal.date(byAdding: .day, value: -(weeks - 1) * 7 - weekday, to: cal.startOfDay(for: today))!
    }
    private func origin(_ w: Int, _ d: Int) -> NSPoint {
        // Сетка прижата вправо: последний столбец — текущая неделя у правого края.
        NSPoint(x: bounds.width - CGFloat(weeks - w) * step + gap, y: top + CGFloat(d) * step)
    }

    override func layout() {
        super.layout()
        removeAllToolTips()
        for w in 0..<weeks { for d in 0..<7 {
            addToolTip(NSRect(origin: origin(w, d), size: NSSize(width: size, height: size)), owner: self, userData: nil)
        } }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
                       userData data: UnsafeMutableRawPointer?) -> String {
        let w = weeks - 1 - Int((bounds.width - point.x) / step)
        let d = Int((point.y - top) / step)
        guard let date = cal.date(byAdding: .day, value: w * 7 + d, to: start), date <= today else { return "" }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return String(format: L10n.t("stats.dayTip"), f.string(from: date), days[VoiceStats.key(date, cal)]?.words ?? 0)
    }

    override func draw(_ dirtyRect: NSRect) {
        // «Увеличить контраст» и графитовый акцент: бледная активная клетка не должна сливаться с пустой.
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let emptyA: CGFloat = contrast ? 0.14 : 0.07, minA: CGFloat = contrast ? 0.6 : 0.45
        let maxWords = max(1, days.values.map(\.words).max() ?? 1)
        let monthFmt = DateFormatter()
        monthFmt.locale = L10n.locale
        monthFmt.dateFormat = "LLL"
        let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                                                          .foregroundColor: NSColor.secondaryLabelColor]
        let todayKey = VoiceStats.key(today, cal)
        for w in 0..<weeks {
            // Подпись — только у недели, где месяц начинается, и не у самой правой.
            if let first = cal.date(byAdding: .day, value: w * 7, to: start),
               cal.component(.day, from: first) <= 7, w < weeks - 2 {
                (monthFmt.string(from: first).capitalized as NSString)
                    .draw(at: NSPoint(x: origin(w, 0).x, y: 0), withAttributes: labelAttrs)
            }
            for d in 0..<7 {
                guard let date = cal.date(byAdding: .day, value: w * 7 + d, to: start), date <= today else { continue }
                let key = VoiceStats.key(date, cal)
                let words = days[key]?.words ?? 0
                let color: NSColor = words == 0
                    ? NSColor.labelColor.withAlphaComponent(emptyA)
                    : NSColor.controlAccentColor.withAlphaComponent(minA + (1 - minA) * min(1, CGFloat(words) / CGFloat(maxWords)))
                color.setFill()
                let r = NSRect(origin: origin(w, d), size: NSSize(width: size, height: size))
                NSBezierPath(roundedRect: r, xRadius: 2.5, yRadius: 2.5).fill()
                if key == todayKey {
                    NSColor.labelColor.withAlphaComponent(0.55).setStroke()
                    let o = NSBezierPath(roundedRect: r.insetBy(dx: -1.5, dy: -1.5), xRadius: 3.5, yRadius: 3.5)
                    o.lineWidth = 1.2; o.stroke()
                }
            }
        }
    }
}

/// Полукруглая шкала темпа 0…200 слов в минуту с отметкой скорости печати.
private final class Gauge: NSView {
    private let value: Double
    private let maxValue = 200.0
    init(value: Double) {
        self.value = value
        super.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: 64).isActive = true
        setAccessibilityElement(true); setAccessibilityRole(.levelIndicator)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let lw: CGFloat = 8
        let radius = min(bounds.width / 2 - lw, bounds.height - lw - 14)
        let c = NSPoint(x: bounds.midX, y: 14 + lw / 2)
        func arc(to frac: Double, _ color: NSColor) {
            let p = NSBezierPath()
            p.appendArc(withCenter: c, radius: radius, startAngle: 180, endAngle: 180 - 180 * CGFloat(frac), clockwise: true)
            p.lineWidth = lw; p.lineCapStyle = .round
            color.setStroke(); p.stroke()
        }
        arc(to: 1, NSColor.labelColor.withAlphaComponent(0.08))
        let frac = min(1, max(0, value / maxValue))
        if frac > 0 { arc(to: frac, .controlAccentColor) }
        // Отметка «печать» и подпись рядом с ней, внутри дуги, — чтобы было видно, к чему подпись.
        let t = Double.pi * (1 - VoiceStats.typingWPM / maxValue)
        func at(_ r: CGFloat) -> NSPoint { NSPoint(x: c.x + CGFloat(cos(t)) * r, y: c.y + CGFloat(sin(t)) * r) }
        let tick = NSBezierPath(); tick.move(to: at(radius - lw)); tick.line(to: at(radius + lw)); tick.lineWidth = 1.5
        NSColor.labelColor.withAlphaComponent(0.6).setStroke(); tick.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
        let typing = L10n.t("stats.typingMark") as NSString
        let lp = at(radius - lw - 3)
        typing.draw(at: NSPoint(x: lp.x + 3, y: lp.y - typing.size(withAttributes: attrs).height + 2), withAttributes: attrs)
        ("0" as NSString).draw(at: NSPoint(x: c.x - radius - 3, y: 0), withAttributes: attrs)
        let maxS = "200" as NSString
        maxS.draw(at: NSPoint(x: c.x + radius - maxS.size(withAttributes: attrs).width + 4, y: 0), withAttributes: attrs)
    }
}
