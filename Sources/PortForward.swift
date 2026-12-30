import Foundation
import Security

/// Одно правило проброса порта: локальный порт → порт на сервере.
struct PortForward: Codable, Identifiable, Equatable {
    var id: UUID
    /// Название правила, введённое пользователем. Может быть пустым.
    var name: String
    /// Цвет правила в виде `#RRGGBB`.
    var color: String
    var host: String
    var remotePort: Int
    var localPort: Int

    /// Цвет правила по умолчанию (голубой).
    static let defaultColor = "#4DABF7"

    /// Палитра для новых правил: цвета раздаются по кругу.
    static let palette = [
        "#FF6B6B", "#FFA94D", "#FFD43B", "#51CF66",
        "#38D9A9", "#4DABF7", "#9775FA", "#F783AC"
    ]

    init(
        id: UUID = UUID(),
        name: String = "",
        color: String = PortForward.defaultColor,
        host: String = "",
        remotePort: Int = 0,
        localPort: Int = 0
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.host = host
        self.remotePort = remotePort
        self.localPort = localPort
    }

    /// Название для интерфейса: введённое имя либо адрес проброса.
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? title : trimmed
    }

    var title: String {
        "\(host):\(remotePort) → localhost:\(localPort)"
    }

    var isValid: Bool {
        !host.trimmingCharacters(in: .whitespaces).isEmpty
            && (1...65535).contains(remotePort)
            && (1...65535).contains(localPort)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, color, host, remotePort, localPort
    }

    /// Правила, сохранённые прошлыми версиями, не содержат `name` и `color` —
    /// подставляем значения по умолчанию вместо ошибки декодирования.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        color = try container.decodeIfPresent(String.self, forKey: .color) ?? Self.defaultColor
        host = try container.decode(String.self, forKey: .host)
        remotePort = try container.decode(Int.self, forKey: .remotePort)
        localPort = try container.decode(Int.self, forKey: .localPort)
    }
}

/// Список правил в UserDefaults.
enum PortForwardStore {
    private static let key = "portProxy.rules"

    static func load() -> [PortForward] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let rules = try? JSONDecoder().decode([PortForward].self, from: data)
        else {
            return []
        }
        return rules
    }

    static func save(_ rules: [PortForward]) {
        guard let data = try? JSONEncoder().encode(rules) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

/// Пароли серверов — в Keychain, по одному на правило.
enum PortForwardPasswords {
    private static let service = "ru.ozon.alwaysactive.portproxy"

    private static func query(for id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
    }

    static func password(for id: UUID) -> String? {
        var query = query(for: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ password: String, for id: UUID) {
        let data = Data(password.utf8)
        let attributes = [kSecValueData as String: data]

        let status = SecItemUpdate(query(for: id) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(for: id)
            item[kSecValueData as String] = data
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func remove(for id: UUID) {
        SecItemDelete(query(for: id) as CFDictionary)
    }
}
