import AppKit

/// Окно со списком проксирований: добавление, изменение, запуск и остановка.
final class PortProxyWindowController: NSWindowController,
    NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {

    private weak var proxy: PortProxy?
    private var rules: [PortForward] = []
    private let tableView = NSTableView()
    private var refreshTimer: Timer?
    private var editButton: NSButton!
    private var removeButton: NSButton!
    private var startButton: NSButton!
    private var stopButton: NSButton!

    init(proxy: PortProxy) {
        self.proxy = proxy

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 360),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Port Proxy"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        buildUI()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - UI

    private func buildUI() {
        guard let window, let content = window.contentView else { return }

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.doubleAction = #selector(editSelected)
        tableView.target = self

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "Название"
        nameColumn.width = 160
        let ruleColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("rule"))
        ruleColumn.title = "Проксирование"
        ruleColumn.width = 260
        let statusColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("status"))
        statusColumn.title = "Статус"
        statusColumn.width = 180
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(ruleColumn)
        tableView.addTableColumn(statusColumn)
        scroll.documentView = tableView

        let add = makeButton("Добавить…", #selector(addRule))
        editButton = makeButton("Изменить…", #selector(editSelected))
        removeButton = makeButton("Удалить", #selector(removeSelected))
        startButton = makeButton("Запустить", #selector(startSelected))
        stopButton = makeButton("Остановить", #selector(stopSelected))

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(
            views: [add, editButton, removeButton, spacer, startButton, stopButton]
        )
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(scroll)
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.bottomAnchor.constraint(equalTo: stack.topAnchor, constant: -10),

            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12)
        ])

        updateButtons()
    }

    private func makeButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    /// Обновить список при повторном открытии окна.
    func refresh() {
        reload()
    }

    private func reload() {
        let selectedID = selectedRule?.id
        rules = proxy?.rules ?? []
        tableView.reloadData()
        // reloadData сбрасывает выделение — восстанавливаем его по правилу.
        if let selectedID,
           let row = rules.firstIndex(where: { $0.id == selectedID }) {
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        updateButtons()
        startRefreshTimer()
    }

    private func startRefreshTimer() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.refreshStatuses()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Обновляет только тексты статусов. Перезагружать таблицу нельзя:
    /// `reloadData()` сбрасывает выделение, и выбрать правило невозможно.
    private func refreshStatuses() {
        let column = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("status"))
        guard column >= 0 else { return }

        for row in rules.indices {
            guard let cell = tableView.view(
                atColumn: column,
                row: row,
                makeIfNecessary: false
            ) as? NSTableCellView else {
                continue
            }
            cell.textField?.stringValue = proxy?.status(for: rules[row].id).text ?? ""
        }
    }

    private func updateButtons() {
        let hasSelection = selectedRule != nil
        for button in [editButton, removeButton, startButton, stopButton] {
            button?.isEnabled = hasSelection
        }
    }

    private func stopRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func windowWillClose(_ notification: Notification) {
        stopRefreshTimer()
    }

    // MARK: - Таблица

    func numberOfRows(in tableView: NSTableView) -> Int {
        rules.count
    }

    func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        guard row < rules.count else { return nil }
        let rule = rules[row]
        let identifier = tableColumn?.identifier ?? NSUserInterfaceItemIdentifier("cell")

        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = identifier
            let field = NSTextField(labelWithString: "")
            field.lineBreakMode = .byTruncatingMiddle
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(field)
            cell.textField = field
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }

        switch identifier.rawValue {
        case "name":
            // Цветной кружок + название правила.
            let text = NSMutableAttributedString(
                string: "●  ",
                attributes: [
                    .foregroundColor: rule.uiColor,
                    .font: NSFont.systemFont(ofSize: 11)
                ]
            )
            text.append(NSAttributedString(
                string: rule.displayName,
                attributes: [.foregroundColor: NSColor.labelColor]
            ))
            cell.textField?.attributedStringValue = text
        case "status":
            cell.textField?.stringValue = proxy?.status(for: rule.id).text ?? ""
        default:
            cell.textField?.stringValue = rule.title
        }
        return cell
    }

    private var selectedRule: PortForward? {
        let row = tableView.selectedRow
        guard row >= 0, row < rules.count else { return nil }
        return rules[row]
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    // MARK: - Действия

    @objc private func addRule() {
        presentEditor(for: nil)
    }

    @objc private func editSelected() {
        guard let rule = selectedRule else { return }
        presentEditor(for: rule)
    }

    @objc private func removeSelected() {
        guard let rule = selectedRule else { return }

        let alert = NSAlert()
        alert.messageText = "Удалить «\(rule.displayName)»?"
        alert.informativeText = rule.title
        alert.addButton(withTitle: "Удалить")
        alert.addButton(withTitle: "Отмена")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        proxy?.stopRule(rule.id)
        PortForwardPasswords.remove(for: rule.id)
        PortForwardStore.save(rules.filter { $0.id != rule.id })
        reload()
        proxy?.reconcile()
    }

    @objc private func startSelected() {
        guard let rule = selectedRule else { return }
        proxy?.startRule(rule)
        refreshStatuses()
    }

    @objc private func stopSelected() {
        guard let rule = selectedRule else { return }
        proxy?.stopRule(rule.id)
        refreshStatuses()
    }

    // MARK: - Форма

    private func presentEditor(for rule: PortForward?) {
        let alert = NSAlert()
        alert.messageText = rule == nil ? "Новое проксирование" : "Изменить проксирование"
        alert.addButton(withTitle: "Сохранить")
        alert.addButton(withTitle: "Отмена")

        let nameField = NSTextField(string: rule?.name ?? "")
        nameField.placeholderString = "например, Grafana"

        let colorWell = NSColorWell()
        colorWell.color = rule?.uiColor
            ?? NSColor(hex: PortForward.palette[rules.count % PortForward.palette.count])
            ?? .systemBlue
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            colorWell.widthAnchor.constraint(equalToConstant: 44),
            colorWell.heightAnchor.constraint(equalToConstant: 24)
        ])

        let hostField = NSTextField(string: rule?.host ?? "")
        hostField.placeholderString = "user@server"
        let remoteField = NSTextField(string: rule.map { String($0.remotePort) } ?? "")
        remoteField.placeholderString = "8080"
        let localField = NSTextField(string: rule.map { String($0.localPort) } ?? "")
        localField.placeholderString = "8080"
        let passwordField = NSSecureTextField(
            string: rule.flatMap { PortForwardPasswords.password(for: $0.id) } ?? ""
        )
        passwordField.placeholderString = "если сервер спрашивает пароль"

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Название:"), nameField],
            [NSTextField(labelWithString: "Цвет:"), colorWell],
            [NSTextField(labelWithString: "Сервер (user@host):"), hostField],
            [NSTextField(labelWithString: "Порт сервера:"), remoteField],
            [NSTextField(labelWithString: "Локальный порт:"), localField],
            [NSTextField(labelWithString: "Пароль:"), passwordField]
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.frame = NSRect(x: 0, y: 0, width: 420, height: 190)
        alert.accessoryView = grid

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty,
              let remote = Int(remoteField.stringValue), (1...65535).contains(remote),
              let local = Int(localField.stringValue), (1...65535).contains(local)
        else {
            let error = NSAlert()
            error.messageText = "Проверьте поля"
            error.informativeText = "Нужны адрес вида user@host и порты от 1 до 65535."
            error.runModal()
            return
        }

        var updated = rule ?? PortForward()
        updated.name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        updated.color = colorWell.color.hexString
        updated.host = host
        updated.remotePort = remote
        updated.localPort = local

        let wasRunning = rule.map { proxy?.status(for: $0.id) == .running } ?? false
        if rule != nil {
            proxy?.stopRule(updated.id)
        }

        let password = passwordField.stringValue
        if password.isEmpty {
            PortForwardPasswords.remove(for: updated.id)
        } else {
            PortForwardPasswords.set(password, for: updated.id)
        }

        var saved = rules
        if let index = saved.firstIndex(where: { $0.id == updated.id }) {
            saved[index] = updated
        } else {
            saved.append(updated)
        }
        PortForwardStore.save(saved)

        reload()
        if wasRunning {
            proxy?.startRule(updated)
        } else {
            proxy?.reconcile()
        }
    }
}
