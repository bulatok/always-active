import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let manager = SleepManager()
    private var statusItem: NSStatusItem!

    private lazy var menuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let image = NSImage(contentsOf: url)
        else {
            return nil
        }
        image.size = NSSize(width: 16, height: 16)
        return image
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        manager.onStateChange = { [weak self] in
            self?.refreshUI()
        }
        manager.onFailure = { [weak self] message in
            self?.showAlert(title: "Ошибка режима", text: message)
        }

        manager.start()
        refreshUI()
    }

    func applicationWillTerminate(_ notification: Notification) {
        manager.shutdown()
    }

    // MARK: - UI

    private func refreshUI() {
        guard statusItem != nil else { return }
        statusItem.menu = buildMenu()
        updateIcon()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let header = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.image = menuIcon
        menu.addItem(header)
        menu.addItem(.separator())

        let toggle = NSMenuItem(
            title: "Не засыпать при закрытой крышке",
            action: #selector(toggleMode),
            keyEquivalent: ""
        )
        toggle.target = self
        toggle.state = manager.desiredOn ? .on : .off
        menu.addItem(toggle)

        if !manager.helperInstalled {
            let setup = NSMenuItem(
                title: "Настроить права (один раз)…",
                action: #selector(setupHelper),
                keyEquivalent: ""
            )
            setup.target = self
            menu.addItem(setup)
        }

        menu.addItem(.separator())

        let powerHeader = NSMenuItem(title: "Держать включённым", action: nil, keyEquivalent: "")
        powerHeader.isEnabled = false
        menu.addItem(powerHeader)

        let acOnly = NSMenuItem(title: "Только от сети", action: #selector(useACOnly), keyEquivalent: "")
        acOnly.target = self
        acOnly.state = manager.policy == .acOnly ? .on : .off
        menu.addItem(acOnly)

        let always = NSMenuItem(
            title: "Всегда, в том числе от батареи",
            action: #selector(useAlways),
            keyEquivalent: ""
        )
        always.target = self
        always.state = manager.policy == .always ? .on : .off
        menu.addItem(always)

        menu.addItem(.separator())

        let loginItem = NSMenuItem(
            title: "Запускать при входе",
            action: #selector(toggleLoginItem),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(loginItem)

        if manager.helperInstalled {
            let uninstall = NSMenuItem(
                title: "Удалить привилегированного помощника…",
                action: #selector(uninstallHelper),
                keyEquivalent: ""
            )
            uninstall.target = self
            menu.addItem(uninstall)
        }

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Выход", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    private var headerTitle: String {
        switch manager.state {
        case .off:
            return "Выключено — крышка усыпляет Mac"
        case .on:
            return "Включено — крышку можно закрывать"
        case .pausedOnBattery:
            return "Пауза — работа от батареи"
        case .needsSetup:
            return "Нужна настройка прав"
        }
    }

    private func updateIcon() {
        let symbol: String
        switch manager.state {
        case .off:
            symbol = "moon.zzz"
        case .on:
            symbol = "bolt.fill"
        case .pausedOnBattery:
            symbol = "pause.circle"
        case .needsSetup:
            symbol = "exclamationmark.triangle"
        }

        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Always Active") {
            image.isTemplate = true
            statusItem.button?.image = image
            statusItem.button?.title = ""
        } else {
            statusItem.button?.image = nil
            statusItem.button?.title = manager.active ? "AA" : "aa"
        }
    }

    // MARK: - Действия

    @objc private func toggleMode() {
        if !manager.desiredOn && !manager.helperInstalled {
            NSApp.activate(ignoringOtherApps: true)
            let result = Helper.install()
            guard result.ok else {
                showAlert(title: "Не удалось настроить права", text: result.message)
                return
            }
        }
        manager.setDesired(!manager.desiredOn)
    }

    @objc private func setupHelper() {
        NSApp.activate(ignoringOtherApps: true)
        let result = Helper.install()
        if !result.ok {
            showAlert(title: "Не удалось настроить права", text: result.message)
        }
        refreshUI()
    }

    @objc private func uninstallHelper() {
        let result = Helper.uninstall()
        if result.ok {
            manager.forceOff()
        } else {
            showAlert(title: "Не удалось удалить помощника", text: result.message)
        }
        refreshUI()
    }

    @objc private func useACOnly() {
        manager.setPolicy(.acOnly)
        refreshUI()
    }

    @objc private func useAlways() {
        manager.setPolicy(.always)
        refreshUI()
    }

    @objc private func toggleLoginItem() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
        refreshUI()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showAlert(title: String, text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
