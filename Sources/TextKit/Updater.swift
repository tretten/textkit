import AppKit
import Sparkle

/// Автообновления через Sparkle. Лента и ключ (SUFeedURL, SUPublicEDKey) есть в Info.plist только
/// у release-сборки (build-app.sh, TEXTKIT_RELEASE=1). У dev их нет, и апдейтер не заводится:
/// иначе прод-DMG перезаписал бы dev-копию. Разрешение на автопроверку Sparkle спрашивает сам
/// при втором запуске.
enum Updater {
    static let controller: SPUStandardUpdaterController? = {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            kbLog("updater: SUFeedURL нет (dev-сборка) — обновления выключены")
            return nil
        }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    static var isAvailable: Bool { controller != nil }

    /// Мы агент без значка в Dock: без активации окно Sparkle «Проверяю…» не выходит вперёд.
    static func checkNow() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }
}
