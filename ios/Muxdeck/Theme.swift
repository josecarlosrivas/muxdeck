import SwiftUI

enum Theme {
    static let bg = Color(red: 0x0b / 255, green: 0x0e / 255, blue: 0x11 / 255)
    static let panel = Color(red: 0x12 / 255, green: 0x16 / 255, blue: 0x1b / 255)
    static let hover = Color(red: 0x1a / 255, green: 0x20 / 255, blue: 0x27 / 255)
    static let border = Color(red: 0x23 / 255, green: 0x2b / 255, blue: 0x33 / 255)
    static let fg = Color(red: 0xd7 / 255, green: 0xdd / 255, blue: 0xe3 / 255)
    static let dim = Color(red: 0x6b / 255, green: 0x76 / 255, blue: 0x81 / 255)
    static let accent = Color(red: 0x2d / 255, green: 0xd4 / 255, blue: 0xbf / 255)
    static let danger = Color(red: 0xf8 / 255, green: 0x71 / 255, blue: 0x71 / 255)
    static let uiBackground = UIColor(red: 0x0b / 255, green: 0x0e / 255, blue: 0x11 / 255, alpha: 1)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct Wordmark: View {
    var size: CGFloat = 22

    var body: some View {
        (Text("❯ ").foregroundColor(Theme.dim) + Text("muxdeck ").foregroundColor(Theme.accent) + Text("cloud").foregroundColor(.white))
            .font(Theme.mono(size, .semibold))
            .accessibilityLabel("muxdeck cloud")
    }
}
