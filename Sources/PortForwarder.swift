import Foundation

/// Запускает и останавливает ssh-туннели (`ssh -N -L`).
final class PortForwarder {
    enum Status: Equatable {
        case stopped
        case running
        case failed(String)
    }

    private var processes: [UUID: Process] = [:]
    private var stopping: Set<UUID> = []
    private var statuses: [UUID: Status] = [:]

    /// Вызывается на главной очереди при изменении статусов.
    var onChange: (() -> Void)?

    func status(for id: UUID) -> Status {
        statuses[id] ?? .stopped
    }

    var runningCount: Int {
        statuses.values.filter { $0 == .running }.count
    }

    func start(_ rule: PortForward, password: String?) {
        stop(rule.id)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = Self.arguments(for: rule)

        var environment = ProcessInfo.processInfo.environment
        if let password, !password.isEmpty {
            environment["SSH_ASKPASS"] = Self.askpassPath
            environment["SSH_ASKPASS_REQUIRE"] = "force"
            environment["DISPLAY"] = ":0"
            environment["ALWAYS_ACTIVE_SSH_PASSWORD"] = password
        } else {
            process.arguments?.append("-o")
            process.arguments?.append("BatchMode=yes")
        }
        process.environment = environment

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        process.terminationHandler = { [weak self] finished in
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async {
                self?.handleTermination(id: rule.id, status: finished.terminationStatus, output: output)
            }
        }

        do {
            try process.run()
            processes[rule.id] = process
            statuses[rule.id] = .running
        } catch {
            statuses[rule.id] = .failed(error.localizedDescription)
        }
        onChange?()
    }

    func stop(_ id: UUID) {
        guard let process = processes[id] else {
            statuses[id] = .stopped
            return
        }
        stopping.insert(id)
        process.terminate()
        processes[id] = nil
        statuses[id] = .stopped
        onChange?()
    }

    func stopAll() {
        for id in Array(processes.keys) {
            stop(id)
        }
    }

    private func handleTermination(id: UUID, status: Int32, output: String) {
        processes[id] = nil

        if stopping.remove(id) != nil {
            statuses[id] = .stopped
        } else if status == 0 {
            statuses[id] = .stopped
        } else {
            let message = output
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .last { !$0.isEmpty }
            statuses[id] = .failed(message ?? "ssh завершился с кодом \(status)")
        }
        onChange?()
    }

    private static func arguments(for rule: PortForward) -> [String] {
        [
            "-N",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=30",
            "-o", "ServerAliveCountMax=3",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ConnectTimeout=10",
            "-L", "127.0.0.1:\(rule.localPort):127.0.0.1:\(rule.remotePort)",
            rule.host
        ]
    }

    // MARK: - sshpass через askpass

    /// ssh без терминала берёт пароль у программы из SSH_ASKPASS.
    private static let askpassPath: String = {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("always-active-askpass-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let script = directory.appendingPathComponent("askpass.sh")
        let contents = """
        #!/bin/sh
        printf '%s\\n' "$ALWAYS_ACTIVE_SSH_PASSWORD"
        """
        try? contents.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: script.path
        )
        return script.path
    }()
}
