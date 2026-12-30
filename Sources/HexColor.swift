import AppKit

extension NSColor {
    /// Цвет из строки вида `#RRGGBB` (допускаются `#RGB` и отсутствие `#`).
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") {
            text.removeFirst()
        }
        if text.count == 3 {
            text = text.map { "\($0)\($0)" }.joined()
        }
        guard text.count == 6, let value = UInt32(text, radix: 16) else {
            return nil
        }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    /// Строка `#RRGGBB` в пространстве sRGB — для хранения в настройках.
    var hexString: String {
        let color = usingColorSpace(.sRGB) ?? self
        let red = Int((color.redComponent * 255).rounded())
        let green = Int((color.greenComponent * 255).rounded())
        let blue = Int((color.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

extension PortForward {
    /// Цвет правила для интерфейса.
    var uiColor: NSColor {
        NSColor(hex: color) ?? NSColor(hex: PortForward.defaultColor) ?? .systemBlue
    }
}
