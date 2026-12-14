import AppKit
import ApplicationServices

/// Отчёт о том, может ли приложение управлять мышью: какие разрешения выданы
/// и какой из способов сдвига курсора реально работает. Помогает понять,
/// почему курсор не двигается, без чтения системных логов.
enum MouseDiagnostics {
    static func report(mouseMover: MouseMover) -> String {
        var lines: [String] = []

        lines.append("Приложение: \(Bundle.main.bundlePath)")
        lines.append("Исполняемый файл: \(Bundle.main.executablePath ?? "—")")
        lines.append("")
        lines.append("Универсальный доступ (AXIsProcessTrusted): \(yesNo(MouseMover.hasAccessibility))")
        lines.append("Отправка событий (CGPreflightPostEventAccess): \(yesNo(CGPreflightPostEventAccess()))")
        lines.append("Монитор ввода мыши: \(yesNo(mouseMover.isMonitoringUserInput))")
        if let lastInput = mouseMover.lastUserInput {
            let seconds = Date().timeIntervalSince(lastInput)
            lines.append("Последнее действие пользователя: \(Int(seconds)) сек назад")
        }
        lines.append("")

        guard let before = CGEvent(source: nil)?.location else {
            lines.append("Не удалось прочитать позицию курсора (CGEvent(source: nil) == nil).")
            return lines.joined(separator: "\n")
        }

        let target = CGPoint(x: before.x + 20, y: before.y)
        lines.append("Курсор до проверки: \(point(before))")
        lines.append("")

        let source = CGEventSource(stateID: .hidSystemState)
        let event = CGEvent(
            mouseEventSource: source,
            mouseType: .mouseMoved,
            mouseCursorPosition: target,
            mouseButton: .left
        )
        event?.post(tap: .cghidEventTap)
        let afterEvent = CGEvent(source: nil)?.location
        lines.append("CGEvent.post: \(result(from: before, to: afterEvent))")
        _ = CGWarpMouseCursorPosition(before)

        let warp = CGWarpMouseCursorPosition(target)
        let afterWarp = CGEvent(source: nil)?.location
        lines.append("CGWarpMouseCursorPosition [\(describe(warp))]: \(result(from: before, to: afterWarp))")
        _ = CGWarpMouseCursorPosition(before)

        let displayMove = CGDisplayMoveCursorToPoint(CGMainDisplayID(), target)
        let afterDisplay = CGEvent(source: nil)?.location
        lines.append("CGDisplayMoveCursorToPoint [\(describe(displayMove))]: \(result(from: before, to: afterDisplay))")
        _ = CGWarpMouseCursorPosition(before)

        return lines.joined(separator: "\n")
    }

    private static func result(from start: CGPoint, to end: CGPoint?) -> String {
        guard let end else { return "позицию прочитать не удалось" }
        let moved = abs(end.x - start.x) > 0.5 || abs(end.y - start.y) > 0.5
        return "курсор \(point(end)), \(moved ? "сдвинулся" : "НЕ сдвинулся")"
    }

    private static func point(_ point: CGPoint) -> String {
        "(\(Int(point.x)), \(Int(point.y)))"
    }

    private static func yesNo(_ value: Bool) -> String {
        value ? "да" : "нет"
    }

    private static func describe(_ error: CGError) -> String {
        error == .success ? "ok" : "ошибка \(error.rawValue)"
    }
}
