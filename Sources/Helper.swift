import Foundation

/// Привилегированный помощник: root-скрипт, которому разрешено менять
/// `pmset disablesleep` без пароля через /etc/sudoers.d/always-active.
enum Helper {
    static let scriptPath = "/usr/local/libexec/always-active-helper"
    static let sudoersPath = "/etc/sudoers.d/always-active"

    private static let helperScript = """
    #!/bin/sh
    # Привилегированный помощник Always Active.
    # Вызывать без пароля разрешено правилом /etc/sudoers.d/always-active.
    case "$1" in
      enable)  exec /usr/bin/pmset -a disablesleep 1 ;;
      disable) exec /usr/bin/pmset -a disablesleep 0 ;;
      *) echo "usage: $0 enable|disable" >&2; exit 2 ;;
    esac
    """

    private static let sudoersLine = """
    %admin ALL=(root) NOPASSWD: /usr/local/libexec/always-active-helper enable, /usr/local/libexec/always-active-helper disable
    """

    static var isInstalled: Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sudoersPath),
              fileManager.isExecutableFile(atPath: scriptPath),
              let attributes = try? fileManager.attributesOfItem(atPath: scriptPath),
              let owner = attributes[.ownerAccountID] as? NSNumber,
              owner.intValue == 0
        else {
            return false
        }
        return true
    }

    /// Включает или выключает режим «не засыпать при закрытой крышке».
    @discardableResult
    static func setSleepDisabled(_ disabled: Bool) -> ShellResult {
        Shell.run("/usr/bin/sudo", ["-n", scriptPath, disabled ? "enable" : "disable"])
    }

    /// Один раз ставит помощник и правило sudoers (системный диалог с паролем).
    static func install() -> (ok: Bool, message: String) {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("always-active-\(UUID().uuidString)")

        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return (false, error.localizedDescription)
        }
        defer { try? fileManager.removeItem(at: directory) }

        let helperURL = directory.appendingPathComponent("always-active-helper")
        let sudoersURL = directory.appendingPathComponent("always-active-sudoers")

        do {
            try helperScript.write(to: helperURL, atomically: true, encoding: .utf8)
            try sudoersLine.write(to: sudoersURL, atomically: true, encoding: .utf8)
        } catch {
            return (false, error.localizedDescription)
        }

        let steps = [
            "/usr/bin/install -d -o root -g wheel -m 755 /usr/local/libexec",
            "/usr/bin/install -o root -g wheel -m 755 '\(helperURL.path)' '\(scriptPath)'",
            "/usr/sbin/visudo -cf '\(sudoersURL.path)'",
            "/usr/bin/install -o root -g wheel -m 440 '\(sudoersURL.path)' '\(sudoersPath)'"
        ]
        let command = steps.joined(separator: " && ")
        let script = "do shell script \"\(appleScriptStringLiteral(command))\" with administrator privileges"
        let result = Shell.run("/usr/bin/osascript", ["-e", script])

        if result.ok && isInstalled {
            return (true, "")
        }
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, text.isEmpty ? "Не удалось установить помощника." : text)
    }

    /// Снимает режим и удаляет помощника вместе с правилом sudoers.
    static func uninstall() -> (ok: Bool, message: String) {
        let command = "/usr/bin/pmset -a disablesleep 0; /bin/rm -f '\(scriptPath)' '\(sudoersPath)'"
        let script = "do shell script \"\(appleScriptStringLiteral(command))\" with administrator privileges"
        let result = Shell.run("/usr/bin/osascript", ["-e", script])

        if result.ok && !isInstalled {
            return (true, "")
        }
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, text.isEmpty ? "Не удалось удалить помощника." : text)
    }

    private static func appleScriptStringLiteral(_ string: String) -> String {
        var escaped = ""
        for character in string {
            switch character {
            case "\\":
                escaped += "\\\\"
            case "\"":
                escaped += "\\\""
            default:
                escaped.append(character)
            }
        }
        return escaped
    }
}
