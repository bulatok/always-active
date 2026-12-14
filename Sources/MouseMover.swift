import AppKit
import ApplicationServices

/// Непрерывно двигает курсор по горизонтали: от левого края экрана до правого
/// и обратно, «отскакивая» от краёв. Система и мессенджеры считают пользователя
/// активным и не уходят в idle/«away».
///
/// Для отправки событий курсора нужен доступ в «Универсальный доступ»
/// (System Settings → Privacy & Security → Accessibility).
final class MouseMover: NSObject, Feature {
    static let speedOptions: [(title: String, pointsPerSecond: CGFloat)] = [
        ("Спокойно", 400),
        ("Обычно", 800),
        ("Быстро", 1600)
    ]

    private enum Keys {
        static let enabled = "mouseMover.enabled"
        static let speed = "mouseMover.speed"
    }

    /// Кадр анимации: 60 раз в секунду.
    private static let frameInterval: TimeInterval = 1.0 / 60.0
    private static let defaultSpeed: CGFloat = 800
    /// Отступ от края экрана, чтобы курсор оставался видимым.
    private static let edgeMargin: CGFloat = 2
    /// Пауза после действий пользователя: если 5 секунд не трогать мышь,
    /// движение возобновится само.
    private static let userPause: TimeInterval = 5
    /// Сколько ждать после включения, чтобы не поймать «хвост» мышиных
    /// событий от самого клика по меню.
    private static let enableGrace: TimeInterval = 0.75
    /// То же — сразу после закрытия меню приложения.
    private static let menuGrace: TimeInterval = 0.4
    /// Метка на наших синтетических событиях.
    private static let syntheticUserData: Int64 = 0x414C_5741 // "ALWA"
    /// Насколько курсор должен разойтись с нашей траекторией, чтобы считать,
    /// что его двигает пользователь (резервная проверка без монитора).
    private static let interferenceTolerance: CGFloat = 2
    /// Сдвиг для ручной проверки «Проверить управление мышью».
    private static let testStep: CGFloat = 20

    private let defaults: UserDefaults
    private(set) var isEnabled: Bool
    private(set) var speed: CGFloat

    private var timer: Timer?
    /// 1 — вправо, -1 — влево; стартуем налево.
    private var direction: CGFloat = -1
    private var lastFrameTime: TimeInterval = 0
    private var pauseUntil: TimeInterval = 0
    /// Пока открыто меню или диалог, курсор не двигаем.
    private var isHeld = false
    /// Куда мы поставили курсор в прошлый раз — чтобы отличить наше движение
    /// от движения пользователя.
    private var lastPosition: CGPoint?
    /// Глобальный монитор мышиных событий: ловит реальный ввод пользователя.
    private var eventMonitor: Any?
    /// До какого момента игнорировать события (защита от «хвоста» клика).
    private var ignoreInputUntil: TimeInterval = 0

    var onStateChange: (() -> Void)?
    var onFailure: ((String) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Keys.enabled)
        let stored = defaults.double(forKey: Keys.speed)
        speed = stored > 0 ? CGFloat(stored) : Self.defaultSpeed
        super.init()
    }

    // MARK: - Feature

    var title: String { "Двигать мышью" }

    var details: String? {
        guard isEnabled, !Self.hasAccessibility else { return nil }
        return "Нужен доступ к «Универсальному доступу»"
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Keys.enabled)

        if enabled {
            if !Self.hasAccessibility {
                Self.requestAccessibility()
                onFailure?(
                    "Чтобы двигать мышью, разрешите Always Active в «Универсальном доступе»: "
                    + "Системные настройки → Конфиденциальность и безопасность → Универсальный доступ. "
                    + "Разрешение подхватится без перезапуска."
                )
            }
            ignoreInputUntil = ProcessInfo.processInfo.systemUptime + Self.enableGrace
            startMonitoringUserInput()
            restartTimer()
        } else {
            stopTimer()
            stopMonitoringUserInput()
        }
        onStateChange?()
    }

    func restore() {
        if isEnabled {
            ignoreInputUntil = ProcessInfo.processInfo.systemUptime + Self.enableGrace
            startMonitoringUserInput()
            restartTimer()
        }
    }

    func teardown() {
        stopTimer()
        stopMonitoringUserInput()
    }

    /// Приостановить анимацию, чтобы пользователь спокойно работал с меню
    /// или диалогом, не отгоняя курсор.
    func pauseForUser() {
        pauseUntil = ProcessInfo.processInfo.systemUptime + Self.userPause
    }

    /// Заморозить курсор на время открытого меню или диалога.
    func holdForUser() {
        isHeld = true
    }

    func releaseFromUserHold() {
        isHeld = false
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        ignoreInputUntil = ProcessInfo.processInfo.systemUptime + Self.menuGrace
    }

    // MARK: - Ввод пользователя

    /// Ловит реальные движения и клики мышью. Наши собственные синтетические
    /// события отфильтровываются, поэтому любое действие пользователя
    /// мгновенно выключает фичу.
    private func startMonitoringUserInput() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [
                .mouseMoved,
                .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                .leftMouseDown, .rightMouseDown, .otherMouseDown,
                .scrollWheel
            ]
        ) { [weak self] event in
            self?.handleUserEvent(event)
        }
    }

    private func stopMonitoringUserInput() {
        guard let eventMonitor else { return }
        NSEvent.removeMonitor(eventMonitor)
        self.eventMonitor = nil
    }

    private func handleUserEvent(_ event: NSEvent) {
        guard isEnabled, !isHeld else { return }
        guard ProcessInfo.processInfo.systemUptime >= ignoreInputUntil else { return }

        if let cgEvent = event.cgEvent {
            // Не реагируем на события, которые отправили мы сами.
            if cgEvent.getIntegerValueField(.eventSourceUserData) == Self.syntheticUserData {
                return
            }
            if cgEvent.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) {
                return
            }
        }

        // Пользователь взялся за мышь — уступаем ему и продлеваем паузу.
        lastUserInput = Date()
        pauseUntil = ProcessInfo.processInfo.systemUptime + Self.userPause
    }

    /// Для диагностики: установлен ли монитор реального ввода.
    var isMonitoringUserInput: Bool { eventMonitor != nil }
    private(set) var lastUserInput: Date?

    func makeSettingsItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        let speedItem = NSMenuItem(title: "Скорость", action: nil, keyEquivalent: "")
        speedItem.indentationLevel = 1
        let speedMenu = NSMenu()
        for option in Self.speedOptions {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(selectSpeed(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = Double(option.pointsPerSecond)
            item.state = abs(speed - option.pointsPerSecond) < 0.5 ? .on : .off
            speedMenu.addItem(item)
        }
        speedItem.submenu = speedMenu
        items.append(speedItem)

        let test = NSMenuItem(
            title: "Проверить управление мышью…",
            action: #selector(testNow),
            keyEquivalent: ""
        )
        test.target = self
        test.indentationLevel = 1
        items.append(test)

        if !Self.hasAccessibility {
            let access = NSMenuItem(
                title: "Открыть «Универсальный доступ»…",
                action: #selector(openAccessibilitySettings),
                keyEquivalent: ""
            )
            access.target = self
            access.indentationLevel = 1
            items.append(access)
        }

        let diagnostics = NSMenuItem(
            title: "Диагностика доступа…",
            action: #selector(showDiagnostics),
            keyEquivalent: ""
        )
        diagnostics.target = self
        diagnostics.indentationLevel = 1
        items.append(diagnostics)

        return items
    }

    // MARK: - Действия меню

    @objc private func selectSpeed(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else { return }
        speed = CGFloat(value)
        defaults.set(value, forKey: Keys.speed)
        onStateChange?()
    }

    @objc private func testNow() {
        pauseForUser()

        if !Self.hasAccessibility {
            Self.requestAccessibility()
        }

        let before = CGEvent(source: nil)?.location
        if let before {
            moveCursor(to: CGPoint(x: before.x + Self.testStep, y: before.y))
        }

        // Проверяем, что курсор действительно сдвинулся, и честно сообщаем,
        // если macOS блокирует управление мышью.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            let after = CGEvent(source: nil)?.location

            if after == before {
                self.onFailure?(
                    "Курсор не сдвинулся — macOS не разрешает Always Active управлять мышью.\n\n"
                    + "Включите приложение в «Системные настройки → Конфиденциальность и "
                    + "безопасность → Универсальный доступ». Если оно там уже есть, "
                    + "выключите и включите переключатель заново (после пересборки "
                    + "бинаря разрешение сбрасывается), затем перезапустите приложение."
                )
            } else if !Self.hasAccessibility {
                self.onFailure?(
                    "Курсор сдвинулся, но доступа в «Универсальном доступе» нет: "
                    + "приложения могут не считать это активностью. Выдайте доступ в "
                    + "«Системные настройки → Конфиденциальность и безопасность → "
                    + "Универсальный доступ»."
                )
            }
        }
    }

    @objc private func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func showDiagnostics() {
        holdForUser()
        defer { releaseFromUserHold() }

        NSApp.activate(ignoringOtherApps: true)

        let report = MouseDiagnostics.report(mouseMover: self)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Диагностика управления мышью"
        alert.informativeText = report
        alert.addButton(withTitle: "Скопировать")
        alert.addButton(withTitle: "OK")

        if alert.runModal() == .alertFirstButtonReturn {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(report, forType: .string)
        }
    }

    // MARK: - Движение

    private func restartTimer() {
        stopTimer()
        lastFrameTime = ProcessInfo.processInfo.systemUptime
        lastPosition = nil
        pauseUntil = 0

        let timer = Timer(timeInterval: Self.frameInterval, repeats: true) { [weak self] _ in
            self?.frame()
        }
        timer.tolerance = Self.frameInterval / 4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func frame() {
        // Не проверяем AXIsProcessTrusted: разрешение может быть выдано уже
        // запущенному процессу. Без доступа macOS просто отбросит событие.
        guard isEnabled, !isHeld else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(max(now - lastFrameTime, 0), 0.1)
        lastFrameTime = now

        guard let current = CGEvent(source: nil)?.location else { return }

        // Нажатая кнопка мыши — пользователь точно рядом, уступаем ему.
        if CGEventSource.buttonState(.combinedSessionState, button: .left)
            || CGEventSource.buttonState(.combinedSessionState, button: .right) {
            lastPosition = current
            pauseUntil = now + Self.userPause
            return
        }

        // Резервная проверка, если глобальный монитор событий недоступен:
        // курсор ушёл с нашей траектории — значит, его двигает пользователь.
        if eventMonitor == nil,
           let last = lastPosition,
           abs(current.x - last.x) > Self.interferenceTolerance
            || abs(current.y - last.y) > Self.interferenceTolerance {
            lastPosition = current
            pauseUntil = now + Self.userPause
            return
        }

        let step = speed * CGFloat(elapsed)

        if now < pauseUntil {
            lastPosition = current
            return
        }

        let bounds = Self.displayBounds(containing: current)
        let minX = bounds.minX + Self.edgeMargin
        let maxX = bounds.maxX - Self.edgeMargin
        let minY = bounds.minY + Self.edgeMargin
        let maxY = bounds.maxY - Self.edgeMargin

        var x = current.x + step * direction
        let y = min(max(current.y, minY), maxY)

        // Отскок от краёв экрана.
        if x <= minX {
            x = minX
            direction = 1
        } else if x >= maxX {
            x = maxX
            direction = -1
        }

        moveCursor(to: CGPoint(x: x, y: y))
    }

    private func moveCursor(to target: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        let event = CGEvent(
            mouseEventSource: source,
            mouseType: .mouseMoved,
            mouseCursorPosition: target,
            mouseButton: .left
        )
        // Помечаем событие, чтобы монитор не принял его за действие пользователя.
        event?.setIntegerValueField(.eventSourceUserData, value: Self.syntheticUserData)
        event?.post(tap: .cghidEventTap)

        // Если событие не сдвинуло курсор, пробуем «телепорт», а затем
        // устаревший, но иногда работающий без TCC-разрешения API.
        if CGEvent(source: nil)?.location != target {
            _ = CGWarpMouseCursorPosition(target)
        }
        if CGEvent(source: nil)?.location != target {
            _ = CGDisplayMoveCursorToPoint(CGMainDisplayID(), target)
        }

        // Запоминаем фактическое положение курсора: по нему отличаем движение
        // пользователя от нашего.
        lastPosition = CGEvent(source: nil)?.location ?? target
    }

    private static func displayBounds(containing point: CGPoint) -> CGRect {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return CGDisplayBounds(CGMainDisplayID())
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return CGDisplayBounds(CGMainDisplayID())
        }

        for display in displays {
            let bounds = CGDisplayBounds(display)
            if bounds.contains(point) {
                return bounds
            }
        }
        return CGDisplayBounds(CGMainDisplayID())
    }

    // MARK: - Разрешение

    static var hasAccessibility: Bool {
        AXIsProcessTrusted() || CGPreflightPostEventAccess()
    }

    /// Показывает системный запрос доступа (если он ещё не выдавался).
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}
