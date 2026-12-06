import AppKit

// Контролы с замыканиями для раздела «Режимы» (пункт 4.4). У режима два десятка полей, и
// заводить на каждое @objc-селектор в окне настроек значило бы раздуть его ещё на сотню методов.

final class ActionSwitch: NSSwitch {
    private let onChange: (Bool) -> Void
    init(_ on: Bool, _ onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        state = on ? .on : .off
        target = self; action = #selector(fire)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() { onChange(state == .on) }
}

final class ActionPopup: NSPopUpButton {
    private let onChange: (Int) -> Void
    init(_ titles: [String], selected: Int, _ onChange: @escaping (Int) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero, pullsDown: false)
        addItems(withTitles: titles)
        selectItem(at: selected)
        target = self; action = #selector(fire)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() { onChange(indexOfSelectedItem) }
}

final class ActionButton: NSButton {
    private let onClick: () -> Void
    init(_ title: String, _ onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        target = self; action = #selector(fire)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fire() { onClick() }
}

/// Однострочное поле: сохраняет по Enter и при уходе фокуса.
final class ActionField: NSTextField, NSTextFieldDelegate {
    private let onCommit: (String) -> Void
    init(_ value: String, width: CGFloat = 220, secure: Bool = false, placeholder: String? = nil,
         _ onCommit: @escaping (String) -> Void) {
        self.onCommit = onCommit
        super.init(frame: .zero)
        stringValue = value
        placeholderString = placeholder
        delegate = self
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func controlTextDidEndEditing(_ obj: Notification) { onCommit(stringValue) }
}

final class ActionSecureField: NSSecureTextField, NSTextFieldDelegate {
    private let onCommit: (String) -> Void
    init(placeholder: String, width: CGFloat = 220, _ onCommit: @escaping (String) -> Void) {
        self.onCommit = onCommit
        super.init(frame: .zero)
        placeholderString = placeholder
        delegate = self
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func controlTextDidEndEditing(_ obj: Notification) { onCommit(stringValue) }
}

/// Многострочный список «по слову или фразе на строку» (паразиты, исключения, приложения,
/// триггеры) или многострочная инструкция. Сохраняет при уходе фокуса.
final class ListEditor: NSScrollView, NSTextViewDelegate {
    private let onCommit: (String) -> Void
    private let tv = PlaceholderTextView()
    init(_ text: String, height: CGFloat = 84, placeholder: String? = nil, _ onCommit: @escaping (String) -> Void) {
        self.onCommit = onCommit
        super.init(frame: .zero)
        tv.placeholder = placeholder
        hasVerticalScroller = true
        // Скруглённая рамка, как у полей ввода macOS, вместо квадратного bezel.
        borderType = .noBorder
        wantsLayer = true
        layer?.cornerRadius = 8; layer?.cornerCurve = .continuous; layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        drawsBackground = true; backgroundColor = .textBackgroundColor
        tv.drawsBackground = false
        tv.isRichText = false
        tv.font = .systemFont(ofSize: 12)
        tv.string = text
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 6, height: 7)
        tv.delegate = self
        documentView = tv
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    func textDidEndEditing(_ notification: Notification) { onCommit(tv.string) }
    func textDidChange(_ notification: Notification) { tv.needsDisplay = true }   // плейсхолдер
    override func viewDidChangeEffectiveAppearance() {   // CGColor не следует за темой сам
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.borderColor = NSColor.separatorColor.cgColor }
    }

    static func lines(_ s: String) -> [String] {
        s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// Пункт меню с замыканием (меню «…» у строки режима).
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

/// Строка списка, которая открывает редактор по клику. Кнопки внутри клик забирают себе.
/// Подсветка при наведении и нажатии, срабатывает на отпускании внутри строки (как строки
/// Системных настроек): так видно, что строка нажимается, и нажатие можно отменить, уведя мышь.
final class ClickRow: NSStackView {
    var onClick: (() -> Void)?
    private var hover = false, pressed = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true; paint() }
    override func mouseExited(with event: NSEvent) { hover = false; pressed = false; paint() }
    override func mouseDown(with event: NSEvent) { pressed = true; paint() }
    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside != pressed { pressed = inside; paint() }
    }
    override func mouseUp(with event: NSEvent) {
        let fire = pressed && bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = false; paint()
        if fire { onClick?() }
    }
    private func paint() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(pressed ? 0.09 : hover ? 0.045 : 0).cgColor
    }
}

/// Окно листа: Escape закрывает (cancelOperation), Return — кнопка по умолчанию.
final class SheetWindow: NSWindow {
    var onCancel: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// NSTextView с серым плейсхолдером, пока текста нет (у NSTextView своего нет).
final class PlaceholderTextView: NSTextView {
    var placeholder: String? { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let placeholder else { return }
        let pad = textContainer?.lineFragmentPadding ?? 5
        let r = bounds.insetBy(dx: textContainerInset.width + pad, dy: textContainerInset.height)
        (placeholder as NSString).draw(with: r, options: [.usesLineFragmentOrigin], attributes: [
            .font: font ?? .systemFont(ofSize: 12), .foregroundColor: NSColor.placeholderTextColor])
    }
}
