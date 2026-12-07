import SwiftUI

enum MemoriaTheme {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(26, 20, 16) : rgb(232, 210, 184)
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(246, 236, 223) : rgb(42, 27, 18)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(215, 196, 178) : rgb(92, 69, 54)
    }

    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(42, 33, 28) : rgb(255, 250, 244)
    }

    static func field(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(35, 27, 22) : rgb(255, 250, 244)
    }

    static func line(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.16) : Color(red: 90 / 255, green: 52 / 255, blue: 28 / 255).opacity(0.16)
    }

    static func lineStrong(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.38) : Color(red: 90 / 255, green: 52 / 255, blue: 28 / 255).opacity(0.38)
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(196, 138, 88) : rgb(139, 84, 45)
    }

    static func accentText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(231, 196, 164) : rgb(110, 65, 34)
    }

    static func accentInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(26, 20, 16) : rgb(255, 250, 244)
    }

    static func soft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(58, 44, 36) : rgb(243, 230, 212)
    }

    static func danger(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(255, 180, 170) : rgb(141, 59, 50)
    }

    static func dangerSoft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? rgb(74, 42, 38) : rgb(248, 228, 223)
    }

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }
}

struct WarmBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            MemoriaTheme.background(scheme)
            Circle()
                .fill(scheme == .dark ? MemoriaTheme.accent(scheme).opacity(0.16) : Color.white.opacity(0.45))
                .frame(width: 420, height: 420)
                .blur(radius: 40)
                .offset(x: -180, y: -320)
            Circle()
                .fill(MemoriaTheme.accent(scheme).opacity(scheme == .dark ? 0.08 : 0.14))
                .frame(width: 340, height: 340)
                .blur(radius: 30)
                .offset(x: 200, y: -260)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
