import AppKit

/// Проброс портов с сервера на локальный Mac через ssh-туннели.
final class PortProxy: NSObject, Feature {
    private enum Keys {
        static let enabled = "portProxy.enabled"
    }

    private let defaults = UserDefaults.standard
    private let forwarder = PortForwarder()
    private var windowController: PortProxyWindowController?
    private var desiredOn: Bool

    var onStateChange: (() -> Void)?
    var onFailure: ((String) -> Void)?

    override init() {
        desiredOn = defaults.bool(forKey: Keys.enabled)
        super.init()
        forwarder.onChange = { [weak self] in
            self?.onStateChange?()
        }
    }

    // MARK: - Feature

    var title: String { "Port Proxy" }

    /// Состояние видно по каждому правилу, «Вкл»/«Выкл» рядом с названием не нужно.
    var showsStateText: Bool { false }

    var isEnabled: Bool { desiredOn }

    var details: String? {
        guard desiredOn else { return nil }
        if rules.isEmpty {
            return "Правил пока нет"
        }
        return "Запущено туннелей: \(forwarder.runningCount) из \(rules.count)"
    }

    func setEnabled(_ enabled: Bool) {
        desiredOn = enabled
        defaults.set(enabled, forKey: Keys.enabled)

        if enabled {
            startAll()
        } else {
            forwarder.stopAll()
        }
        onStateChange?()
    }

    func restore() {
        if desiredOn {
            startAll()
        }
    }

    func teardown() {
        forwarder.stopAll()
    }

    func makeSettingsItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        if rules.isEmpty {
            let empty = NSMenuItem(title: "Пока нет правил", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            empty.indentationLevel = 1
            items.append(empty)
        }

        for rule in rules {
            let status = forwarder.status(for: rule.id)
            // Пункт с собственной view: название, статус и кнопка «Открыть».
            let item = NSMenuItem(title: rule.displayName, action: nil, keyEquivalent: "")
            item.representedObject = rule.id

            let row = PortProxyMenuItemView(
                name: rule.displayName,
                color: rule.uiColor,
                statusText: status.text,
                statusColor: color(for: status)
            )
            row.onActivate = { [weak self] in
                self?.toggle(rule)
            }
            row.onOpen = { [weak self] in
                self?.openInBrowser(rule)
            }
            item.view = row
            items.append(item)
        }

        let manage = NSMenuItem(
            title: "Настроить проксирования…",
            action: #selector(openManager),
            keyEquivalent: ""
        )
        manage.target = self
        manage.indentationLevel = 1
        items.append(manage)

        return items
    }

    // MARK: - Правила

    var rules: [PortForward] { PortForwardStore.load() }

    func status(for id: UUID) -> PortForwarder.Status {
        forwarder.status(for: id)
    }

    func startRule(_ rule: PortForward) {
        guard rule.isValid else { return }
        forwarder.start(rule, password: PortForwardPasswords.password(for: rule.id))
    }

    func stopRule(_ id: UUID) {
        forwarder.stop(id)
    }

    /// Запускает недостающие туннели и обновляет меню после правок в окне.
    func reconcile() {
        if desiredOn {
            for rule in rules where forwarder.status(for: rule.id) != .running {
                startRule(rule)
            }
        }
        onStateChange?()
    }

    func showManager() {
        NSApp.activate(ignoringOtherApps: true)

        if windowController == nil {
            windowController = PortProxyWindowController(proxy: self)
        }
        windowController?.showWindow(nil)
        windowController?.window?.makeKeyAndOrderFront(nil)
        windowController?.refresh()
    }

    // MARK: - Действия меню

    private func toggle(_ rule: PortForward) {
        if forwarder.status(for: rule.id) == .running {
            stopRule(rule.id)
        } else {
            startRule(rule)
        }
    }

    /// Открывает локальный адрес туннеля в браузере по умолчанию.
    func openInBrowser(_ rule: PortForward) {
        guard let url = URL(string: "http://127.0.0.1:\(rule.localPort)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openManager() {
        showManager()
    }

    // MARK: - Внутреннее

    private func startAll() {
        for rule in rules {
            startRule(rule)
        }
    }

    private func color(for status: PortForwarder.Status) -> NSColor {
        switch status {
        case .running: return .systemGreen
        case .stopped: return .systemRed
        case .failed: return .systemOrange
        }
    }
}

extension PortForwarder.Status {
    var text: String {
        switch self {
        case .running: return "Запущен"
        case .stopped: return "Остановлен"
        case .failed(let message): return "Ошибка: \(message)"
        }
    }
}
