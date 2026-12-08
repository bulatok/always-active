import Foundation

/// Автозапуск при входе в систему через пользовательский LaunchAgent.
enum LoginItem {
    private static let label = "ru.ozon.alwaysactive"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fileManager = FileManager.default
        let uid = getuid()

        // Снимаем предыдущую регистрацию, чтобы не получить EEXIST.
        _ = Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"])

        if enabled {
            let executable = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>\(label)</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(xmlEscape(executable))</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
                <key>ProcessType</key>
                <string>Interactive</string>
            </dict>
            </plist>

            """
            do {
                try fileManager.createDirectory(
                    at: plistURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try plist.write(to: plistURL, atomically: true, encoding: .utf8)
            } catch {
                return
            }
            _ = Shell.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", plistURL.path])
        } else {
            try? fileManager.removeItem(at: plistURL)
        }
    }

    private static func xmlEscape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
