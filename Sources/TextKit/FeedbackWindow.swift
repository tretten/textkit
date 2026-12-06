import AppKit

/// TextKit: своего сервера отзывов нет. Все входы («Сообщить о проблеме», «Написать разработчику»)
/// открывают лог диагностики локально.
final class FeedbackWindowController {
    static let shared = FeedbackWindowController()
    func show() { Permissions.openDiagnosticLog() }
}
