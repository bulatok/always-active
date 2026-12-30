import AppKit

/// Возможность приложения в строке меню.
///
/// Каждая функция («не спать при закрытой крышке», «двигать мышью», …) — это
/// отдельный объект, реализующий `Feature`. AppDelegate собирает из фич меню:
/// переключатель + необязательная строка состояния + пункты настроек.
///
/// Чтобы добавить новую функцию:
/// 1. Создайте класс (наследник `NSObject`, чтобы работали @objc-действия меню),
///    реализующий `Feature`.
/// 2. Храните состояние в `UserDefaults` и восстанавливайте его в `restore()`.
/// 3. Зарегистрируйте экземпляр в `AppDelegate.features` — меню соберётся само.
protocol Feature: AnyObject {
    /// Название пункта-переключателя в меню.
    var title: String { get }

    /// Включена ли функция по выбору пользователя (галочка в меню).
    var isEnabled: Bool { get }

    /// Необязательная пометка о состоянии под переключателем:
    /// например, «Пауза — работа от батареи» или «Нужен доступ…».
    var details: String? { get }

    /// Показывать ли рядом с названием текстовое «Вкл»/«Выкл».
    /// У порт-прокси состояние своё у каждого правила, поэтому текст не нужен.
    var showsStateText: Bool { get }

    /// Включить или выключить функцию по действию пользователя.
    func setEnabled(_ enabled: Bool)

    /// Восстановить сохранённое состояние при запуске приложения.
    func restore()

    /// Снять системные эффекты перед выходом, сохранив выбор пользователя.
    func teardown()

    /// Пункты настроек, которые показываются под переключателем.
    func makeSettingsItems() -> [NSMenuItem]

    /// Вызывается фичей, когда её состояние изменилось и меню пора пересобрать.
    var onStateChange: (() -> Void)? { get set }

    /// Вызывается фичей при ошибке: показываем модальное окно.
    var onFailure: ((String) -> Void)? { get set }
}

extension Feature {
    var details: String? { nil }
    var showsStateText: Bool { true }
}

/// Цветной «огонёк» для пунктов меню.
enum StatusDot {
    static func image(color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            color.withAlphaComponent(0.3).setFill()
            NSBezierPath(ovalIn: NSRect(x: 1, y: 1, width: 14, height: 14)).fill()
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 4, y: 4, width: 8, height: 8)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
