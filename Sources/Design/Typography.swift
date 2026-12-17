import SwiftUI

enum Typography {

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }

    static func title(_ size: CGFloat = 26) -> Font {
        .system(size: size, weight: .bold, design: .rounded)
    }

    static func body(_ size: CGFloat = 16) -> Font {
        .system(size: size, weight: .medium, design: .rounded)
    }

    static func label(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }

    /// Tabular figures so the scoreboard digits never dance.
    static func score(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black, design: .rounded)
            .monospacedDigit()
    }

    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .monospaced)
    }
}

extension View {
    /// Running text that follows the text size set in the system. Only for
    /// screens that scroll: the boards and the table have nowhere to grow.
    func readable(_ size: CGFloat, _ font: @escaping (CGFloat) -> Font = Typography.body) -> some View {
        modifier(ReadableText(size: size, font: font))
    }
}

private struct ReadableText: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let font: (CGFloat) -> Font

    init(size: CGFloat, font: @escaping (CGFloat) -> Font) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        self.font = font
    }

    func body(content: Content) -> some View { content.font(font(size)) }
}
