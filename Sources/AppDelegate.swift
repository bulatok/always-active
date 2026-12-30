import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let sleep = SleepManager()
    private let mouseMover = MouseMover()
    private let portProxy = PortProxy()

    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()

    /// Все функции приложения в порядке показа в меню.
    /// Новая функция = новый класс Feature + строка здесь.
    private lazy var features: [any Feature] = [sleep, mouseMover, portProxy]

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
        setupMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.toolTip = "Always Active"
        statusMenu.delegate = self
        statusItem.menu = statusMenu

        for feature in features {
            feature.onStateChange = { [weak self] in
                self?.refreshUI()
            }
            feature.onFailure = { [weak self] message in
                self?.showAlert(title: "Always Active", text: message)
            }
            feature.restore()
        }

        refreshUI()
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.teardown() }
    }

    // MARK: - UI

    /// Приложение живёт в строке меню и своего menu bar не показывает, но
    /// Cmd+C / Cmd+V / Cmd+A обрабатываются именно пунктами главного меню.
    /// Без него в текстовых полях (в том числе в диалоге NSAlert) вставка
    /// по Cmd+V не работает.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Скрыть Always Active",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Выйти из Always Active",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(withTitle: "Отменить", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Повторить", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(
            withTitle: "Вырезать",
            action: #selector(NSText.cut(_:)),
            keyEquivalent: "x"
        )
        editMenu.addItem(
            withTitle: "Копировать",
            action: #selector(NSText.copy(_:)),
            keyEquivalent: "c"
        )
        editMenu.addItem(
            withTitle: "Вставить",
            action: #selector(NSText.paste(_:)),
            keyEquivalent: "v"
        )
        editMenu.addItem(
            withTitle: "Выделить всё",
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        )
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func refreshUI() {
        guard statusItem != nil else { return }
        populate(statusMenu)
        updateIcon()
    }

    /// Пересобирает меню целиком: перед показом и после любого изменения.
    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()

        let header = NSMenuItem(title: "Always Active", action: nil, keyEquivalent: "")
        header.isEnabled = false
        header.image = menuIcon
        menu.addItem(header)
        menu.addItem(.separator())

        for feature in features {
            let toggle = NSMenuItem(
                title: feature.title,
                action: #selector(toggleFeature(_:)),
                keyEquivalent: ""
            )
            toggle.target = self
            toggle.representedObject = feature
            toggle.image = Self.statusDot(on: feature.isEnabled)
            toggle.attributedTitle = Self.title(for: feature)
            menu.addItem(toggle)

            if let details = feature.details {
                let detailsItem = NSMenuItem(title: details, action: nil, keyEquivalent: "")
                detailsItem.isEnabled = false
                detailsItem.indentationLevel = 1
                menu.addItem(detailsItem)
            }

            for item in feature.makeSettingsItems() {
                menu.addItem(item)
            }

            menu.addItem(.separator())
        }

        let loginItem = NSMenuItem(
            title: "Запускать при входе",
            action: #selector(toggleLoginItem),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(loginItem)

        let restart = NSMenuItem(
            title: "Перезапустить",
            action: #selector(restart),
            keyEquivalent: ""
        )
        restart.target = self
        menu.addItem(restart)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Выход", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    func menuWillOpen(_ menu: NSMenu) {
        // Пока открыто меню, курсор не должен убегать от пользователя.
        mouseMover.holdForUser()
        // Состояние могло измениться извне (батарея, права, pmset) — показываем актуальное.
        populate(menu)
        updateIcon()
    }

    func menuDidClose(_ menu: NSMenu) {
        mouseMover.releaseFromUserHold()
    }

    private func updateIcon() {
        let symbol: String
        switch sleep.state {
        case .needsSetup:
            symbol = "exclamationmark.triangle"
        case .on:
            symbol = "bolt.fill"
        case .pausedOnBattery:
            symbol = "pause.circle"
        case .off:
            symbol = mouseMover.isEnabled ? "cursorarrow.motionlines" : "moon.zzz"
        }

        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Always Active") {
            image.isTemplate = true
            statusItem.button?.image = image
            statusItem.button?.title = ""
        } else {
            statusItem.button?.image = nil
            statusItem.button?.title = sleep.isEnabled || mouseMover.isEnabled ? "AA" : "aa"
        }
    }

    // MARK: - Действия

    @objc private func toggleFeature(_ sender: NSMenuItem) {
        guard let feature = sender.representedObject as? any Feature else { return }
        feature.setEnabled(!feature.isEnabled)
        refreshUI()
    }

    @objc private func toggleLoginItem() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
        refreshUI()
    }

    @objc private func restart() {
        let url = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true

        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                if error == nil {
                    NSApp.terminate(nil)
                } else {
                    self?.showAlert(
                        title: "Always Active",
                        text: "Не удалось перезапустить приложение. Запустите его заново вручную."
                    )
                }
            }
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Оформление пунктов

    /// Название фичи + цветное «Вкл/Выкл».
    private static func title(for feature: any Feature) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: NSFont.systemFontSize)
        guard feature.showsStateText else {
            return NSAttributedString(
                string: feature.title,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.labelColor
                ]
            )
        }
        let title = NSMutableAttributedString(
            string: "\(feature.title)  ",
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor
            ]
        )
        title.append(
            NSAttributedString(
                string: feature.isEnabled ? "Вкл" : "Выкл",
                attributes: [
                    .font: font,
                    .foregroundColor: feature.isEnabled ? NSColor.systemGreen : NSColor.systemRed
                ]
            )
        )
        return title
    }

    /// Цветной «огонёк»: зелёный — включено, красный — выключено.
    private static func statusDot(on: Bool) -> NSImage {
        StatusDot.image(color: on ? .systemGreen : .systemRed)
    }

    private func showAlert(title: String, text: String) {
        mouseMover.holdForUser()
        defer { mouseMover.releaseFromUserHold() }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
