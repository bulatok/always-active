import AppKit
import Foundation

/// Управляет режимом «не засыпать при закрытой крышке»:
/// pmset disablesleep (через привилегированного помощника) + caffeinate.
final class SleepManager: NSObject {
    enum Policy: String {
        case acOnly
        case always
    }

    enum State {
        case off
        case on
        case pausedOnBattery
        case needsSetup
    }

    private enum Keys {
        static let desired = "desiredOn"
        static let policy = "policy"
    }

    private let defaults = UserDefaults.standard

    private(set) var desiredOn: Bool
    private(set) var policy: Policy
    private(set) var isOnAC = true

    private var caffeinate: Process?
    private var timer: Timer?
    private var lastAppliedActive: Bool?

    var onStateChange: (() -> Void)?
    var onFailure: ((String) -> Void)?

    override init() {
        desiredOn = defaults.bool(forKey: Keys.desired)
        policy = Policy(rawValue: defaults.string(forKey: Keys.policy) ?? "") ?? .acOnly
        super.init()
    }

    var helperInstalled: Bool { Helper.isInstalled }

    /// Должен ли режим быть активен прямо сейчас с учётом политики питания.
    var active: Bool { desiredOn && (policy == .always || isOnAC) }

    var state: State {
        if desiredOn && !helperInstalled { return .needsSetup }
        if !desiredOn { return .off }
        return active ? .on : .pausedOnBattery
    }

    // MARK: - Жизненный цикл

    func start() {
        // Если помощника нет, восстановить режим не получится — сбрасываем желание.
        if desiredOn && !helperInstalled {
            desiredOn = false
            defaults.set(false, forKey: Keys.desired)
        }

        isOnAC = Self.readOnAC()
        apply()

        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    func shutdown() {
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopCaffeinate()

        if Helper.isInstalled {
            _ = Helper.setSleepDisabled(false)
        }
    }

    // MARK: - Пользовательские действия

    func setDesired(_ on: Bool) {
        desiredOn = on
        defaults.set(on, forKey: Keys.desired)
        if on {
            isOnAC = Self.readOnAC()
        }
        apply()
    }

    func setPolicy(_ newPolicy: Policy) {
        policy = newPolicy
        defaults.set(newPolicy.rawValue, forKey: Keys.policy)
        apply()
    }

    /// Выключает режим без обращения к помощнику (после его удаления).
    func forceOff() {
        desiredOn = false
        defaults.set(false, forKey: Keys.desired)
        stopCaffeinate()
        lastAppliedActive = false
        onStateChange?()
    }

    // MARK: - Внутренняя логика

    @objc private func systemDidWake() {
        poll()
    }

    private func poll() {
        let ac = Self.readOnAC()
        if ac != isOnAC {
            isOnAC = ac
            apply()
            return
        }

        // Если настройку поменяли извне, возвращаем актуальное состояние.
        if desiredOn && Helper.isInstalled {
            let actual = Self.readSleepDisabled()
            if actual != active {
                lastAppliedActive = actual
                apply()
            }
        }
    }

    private func apply() {
        guard desiredOn, Helper.isInstalled else {
            stopCaffeinate()
            if Helper.isInstalled {
                _ = Helper.setSleepDisabled(false)
            }
            lastAppliedActive = false
            onStateChange?()
            return
        }

        let shouldBeActive = active

        if shouldBeActive != lastAppliedActive {
            let result = Helper.setSleepDisabled(shouldBeActive)
            if !result.ok {
                let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                onFailure?(
                    shouldBeActive
                        ? "Не удалось включить режим: \(output)"
                        : "Не удалось выключить режим: \(output)"
                )
                if shouldBeActive {
                    // Не показываем «включено», если включить не получилось.
                    desiredOn = false
                    defaults.set(false, forKey: Keys.desired)
                    stopCaffeinate()
                    lastAppliedActive = false
                    onStateChange?()
                }
                return
            }
        }

        if shouldBeActive {
            startCaffeinate()
        } else {
            stopCaffeinate()
        }

        lastAppliedActive = shouldBeActive
        onStateChange?()
    }

    private func startCaffeinate() {
        if let process = caffeinate, process.isRunning { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        // -w <pid>: caffeinate сам завершится, если приложение упадёт или выйдет.
        process.arguments = ["-dims", "-w", String(ProcessInfo.processInfo.processIdentifier)]

        do {
            try process.run()
            caffeinate = process
        } catch {
            caffeinate = nil
        }
    }

    private func stopCaffeinate() {
        if let process = caffeinate {
            if process.isRunning {
                process.terminate()
            }
            caffeinate = nil
        }
    }

    private static func readOnAC() -> Bool {
        Shell.run("/usr/bin/pmset", ["-g", "ps"]).output.contains("AC Power")
    }

    private static func readSleepDisabled() -> Bool {
        let output = Shell.run("/usr/bin/pmset", ["-g"]).output
        for line in output.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "SleepDisabled" {
                return parts.last == "1"
            }
        }
        return false
    }
}

// MARK: - Feature

extension SleepManager: Feature {
    var title: String { "Не засыпать при закрытой крышке" }

    var isEnabled: Bool { desiredOn }

    var details: String? {
        switch state {
        case .pausedOnBattery:
            return "Пауза — работа от батареи"
        case .needsSetup:
            return "Нужна настройка прав"
        case .off, .on:
            return nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled && !helperInstalled {
            NSApp.activate(ignoringOtherApps: true)
            let result = Helper.install()
            guard result.ok else {
                onFailure?("Не удалось настроить права: \(result.message)")
                onStateChange?()
                return
            }
        }
        setDesired(enabled)
    }

    func restore() {
        start()
    }

    func teardown() {
        shutdown()
    }

    func makeSettingsItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        let policyItem = NSMenuItem(title: "Держать включённым", action: nil, keyEquivalent: "")
        policyItem.indentationLevel = 1
        let policyMenu = NSMenu()

        let acOnly = NSMenuItem(
            title: "Только от сети",
            action: #selector(selectACOnly),
            keyEquivalent: ""
        )
        acOnly.target = self
        acOnly.state = policy == .acOnly ? .on : .off
        policyMenu.addItem(acOnly)

        let always = NSMenuItem(
            title: "Всегда, в том числе от батареи",
            action: #selector(selectAlways),
            keyEquivalent: ""
        )
        always.target = self
        always.state = policy == .always ? .on : .off
        policyMenu.addItem(always)

        policyItem.submenu = policyMenu
        items.append(policyItem)

        if helperInstalled {
            let uninstall = NSMenuItem(
                title: "Удалить привилегированного помощника…",
                action: #selector(uninstallHelper),
                keyEquivalent: ""
            )
            uninstall.target = self
            uninstall.indentationLevel = 1
            items.append(uninstall)
        } else {
            let setup = NSMenuItem(
                title: "Настроить права (один раз)…",
                action: #selector(setupHelper),
                keyEquivalent: ""
            )
            setup.target = self
            setup.indentationLevel = 1
            items.append(setup)
        }

        return items
    }

    // MARK: - Действия меню

    @objc private func selectACOnly() {
        setPolicy(.acOnly)
        onStateChange?()
    }

    @objc private func selectAlways() {
        setPolicy(.always)
        onStateChange?()
    }

    @objc private func setupHelper() {
        NSApp.activate(ignoringOtherApps: true)
        let result = Helper.install()
        if !result.ok {
            onFailure?("Не удалось настроить права: \(result.message)")
        }
        onStateChange?()
    }

    @objc private func uninstallHelper() {
        let result = Helper.uninstall()
        if result.ok {
            forceOff()
        } else {
            onFailure?("Не удалось удалить помощника: \(result.message)")
        }
        onStateChange?()
    }
}
