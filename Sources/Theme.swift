import SwiftUI

enum Theme {
    // Apple's dark-mode system palette, tuned for a dark glass surface.
    static let bg = Color(hex: 0x17181C)
    static let bgDeep = Color(hex: 0x121317)
    static let surface = Color(hex: 0x1B1C21)
    static let surfaceHi = Color(hex: 0x23242A)
    static let stroke = Color.white.opacity(0.085)
    static let text = Color(hex: 0xF4F4F7)
    static let sub = Color(hex: 0xA8A8AF)
    static let dim = Color(hex: 0x8C8C94)
    static let green = Color(hex: 0x30D158)
    static let red = Color(hex: 0xFF453A)
    static let amber = Color(hex: 0xFFD60A)
    static let blue = Color(hex: 0x0A84FF)
    static let glass = Color(hex: 0x17181C)
    static let tooltip = Color(hex: 0x23242A)
    static let settingsBackground = Color(hex: 0x15161A)

    static let cardFill = LinearGradient(
        colors: [Color.white.opacity(0.048), Color.white.opacity(0.018)],
        startPoint: .top, endPoint: .bottom
    )
    static let cardBorder = LinearGradient(
        colors: [Color.white.opacity(0.095), Color.white.opacity(0.032)],
        startPoint: .top, endPoint: .bottom
    )
}

enum Motion {
    static let number = Animation.easeOut(duration: 0.32)
    static let heroNumber = Animation.easeOut(duration: 0.32)
    static let quietNumber = Animation.easeOut(duration: 0.16)
    static let chip = Animation.spring(response: 0.32, dampingFraction: 0.88)
    static let chart = Animation.easeInOut(duration: 0.5)
    static let hover = Animation.easeOut(duration: 0.14)
    static let panel = Animation.easeInOut(duration: 0.24)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

enum Fmt {
    private static func formatter(_ decimals: Int, grouping: Bool = true) -> NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = grouping
        f.groupingSeparator = ","
        f.minimumFractionDigits = decimals
        f.maximumFractionDigits = decimals
        return f
    }

    static func money(_ value: Double, decimals: Int = 2, signed: Bool = false) -> String {
        guard value.isFinite else { return "--" }
        let text = formatter(decimals).string(from: NSNumber(value: abs(value))) ?? String(format: "%.2f", abs(value))
        if value < 0 { return "-" + text }
        if signed && value > 0 { return "+" + text }
        return text
    }

    static func grouped(_ value: Double, maxDecimals: Int) -> String {
        guard value.isFinite else { return "--" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = maxDecimals
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func price(_ value: Double) -> String {
        guard value.isFinite, value != 0 else { return "--" }
        let a = abs(value)
        let decimals: Int
        if a >= 1000 { decimals = 2 }
        else if a >= 100 { decimals = 2 }
        else if a >= 1 { decimals = 4 }
        else if a >= 0.01 { decimals = 5 }
        else { decimals = 7 }
        return formatter(decimals).string(from: NSNumber(value: value)) ?? String(format: "%.\(decimals)f", value)
    }

    static func qty(_ value: Double) -> String {
        guard value.isFinite else { return "--" }
        return grouped(value, maxDecimals: 6)
    }

    static func pct(_ value: Double, signed: Bool = true, decimals: Int = 2) -> String {
        guard value.isFinite else { return "--" }
        let s = formatter(decimals, grouping: false).string(from: NSNumber(value: abs(value))) ?? "0"
        if value < 0 { return "-" + s + "%" }
        if signed && value > 0 { return "+" + s + "%" }
        return s + "%"
    }

    static func roe(_ value: Double) -> String {
        guard value.isFinite else { return "--" }
        let decimals = abs(value) >= 100 ? 1 : 2
        return pct(value, signed: true, decimals: decimals)
    }

    static func compactMoney(_ value: Double) -> String {
        let a = abs(value)
        if a >= 1_000_000 { return String(format: "%.2fM", value / 1_000_000) }
        if a >= 10_000 { return String(format: "%.2fK", value / 1_000) }
        return money(value)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "刚刚" }
        if seconds < 60 { return "\(Int(seconds.rounded())) 秒" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟" }
        if seconds < 86400 {
            let hours = Int(seconds / 3600)
            let minutes = Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60)
            return minutes > 0 ? "\(hours) 小时 \(minutes) 分" : "\(hours) 小时"
        }
        let days = Int(seconds / 86400)
        let hours = Int((seconds.truncatingRemainder(dividingBy: 86400)) / 3600)
        return hours > 0 ? "\(days) 天 \(hours) 小时" : "\(days) 天"
    }

    static func age(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "刚刚" }
        if seconds < 60 { return "\(Int(seconds)) 秒前" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        return "\(Int(seconds / 3600)) 小时前"
    }
}


enum Radius {
    /// Outer floating panel.
    static let shell: CGFloat = 22
    /// Chart / positions / settings section cards.
    static let card: CGFloat = 14
    /// Nested controls, retry panel, privacy overlay, tooltip.
    static let control: CGFloat = 8
    /// Small inline tags (side badge, retry chip).
    static let tag: CGFloat = 4
    static let tooltip: CGFloat = 8
    static let icon: CGFloat = 12
}
