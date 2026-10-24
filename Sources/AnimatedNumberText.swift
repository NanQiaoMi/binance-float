import SwiftUI

/// Quiet-crossfade number for secondary metrics (stats, rows, chart delta).
struct AnimatedMoneyText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false

    var body: some View {
        Text(signed
             ? Fmt.money(value, decimals: decimals, signed: true)
             : Fmt.money(value, decimals: decimals))
            .contentTransition(.opacity)
            .animation(Motion.quietNumber, value: value)
    }
}

struct AnimatedPercentText: View {
    var value: Double
    var signed: Bool = true
    var decimals: Int = 2

    var body: some View {
        Text(Fmt.pct(value, signed: signed, decimals: decimals))
            .contentTransition(.opacity)
            .animation(Motion.quietNumber, value: value)
    }
}

struct AnimatedROEText: View {
    var value: Double

    var body: some View {
        Text(Fmt.roe(value))
            .contentTransition(.opacity)
            .animation(Motion.quietNumber, value: value)
    }
}

// MARK: - Airport-style split-flap cards

enum FlipCardStyle {
    case hero
    case pnl
    case compact

    var width: CGFloat {
        switch self {
        case .hero: return 17.5
        case .pnl: return 12
        case .compact: return 9.5
        }
    }

    var height: CGFloat {
        switch self {
        case .hero: return 32
        case .pnl: return 22
        case .compact: return 17
        }
    }

    var corner: CGFloat {
        switch self {
        case .hero: return 3.5
        case .pnl: return 2.5
        case .compact: return 2
        }
    }

    var gap: CGFloat {
        switch self {
        case .hero: return 1.3
        case .pnl: return 1.0
        case .compact: return 0.8
        }
    }

    var punctuationDrop: CGFloat {
        switch self {
        case .hero: return 5
        case .pnl: return 4
        case .compact: return 3
        }
    }
}

struct FlipNumberText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false
    var style: FlipCardStyle

    private var text: String {
        signed ? Fmt.money(value, decimals: decimals, signed: true)
               : Fmt.money(value, decimals: decimals)
    }

    var body: some View {
        let chars = Array(text)
        HStack(spacing: style.gap) {
            ForEach(Array(chars.enumerated()), id: \.offset) { index, char in
                if char.isNumber {
                    FlipCardDigit(digit: String(char), style: style,
                                  delay: Double(chars.count - index) * 0.02)
                } else if char == "." || char == "," {
                    Text(String(char))
                        .offset(y: style.punctuationDrop)
                } else {
                    Text(String(char))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

private struct FlipCardDigit: View {
    let digit: String
    let style: FlipCardStyle
    let delay: Double

    @State private var last: String
    @State private var from: String
    @State private var to: String
    @State private var progress: CGFloat = 1

    init(digit: String, style: FlipCardStyle, delay: Double) {
        self.digit = digit
        self.style = style
        self.delay = delay
        _last = State(initialValue: digit)
        _from = State(initialValue: digit)
        _to = State(initialValue: digit)
    }

    var body: some View {
        let h = style.height
        let topAngle = -90 * min(1, progress * 2)
        let bottomAngle = 90 * (1 - max(0, (progress - 0.5) * 2))

        ZStack {
            VStack(spacing: 0) {
                FlipHalf(digit: to, isTop: true, style: style)
                FlipHalf(digit: from, isTop: false, style: style)
            }
            .frame(width: style.width, height: h)

            if progress < 0.5 {
                FlipHalf(digit: from, isTop: true, style: style)
                    .offset(y: -h / 4)
                    .rotation3DEffect(.degrees(topAngle),
                                      axis: (x: 1, y: 0, z: 0),
                                      anchor: .bottom,
                                      perspective: 0.55)
                    .overlay(
                        LinearGradient(colors: [.clear, .black.opacity(0.22)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .zIndex(2)
            }

            if progress >= 0.5 {
                FlipHalf(digit: to, isTop: false, style: style)
                    .offset(y: h / 4)
                    .rotation3DEffect(.degrees(bottomAngle),
                                      axis: (x: 1, y: 0, z: 0),
                                      anchor: .top,
                                      perspective: 0.55)
                    .overlay(
                        LinearGradient(colors: [.black.opacity(0.22), .clear],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .zIndex(2)
            }

            Rectangle()
                .fill(Color.black.opacity(0.38))
                .frame(width: style.width, height: 0.6)
                .zIndex(3)
        }
        .frame(width: style.width, height: h)
        .onAppear {
            last = digit
            from = digit
            to = digit
        }
        .onChange(of: digit) { newDigit in
            guard newDigit != last else { return }
            from = last
            to = newDigit
            last = newDigit
            progress = 0
            withAnimation(.easeInOut(duration: 0.52).delay(delay)) {
                progress = 1
            }
        }
    }
}

private struct FlipHalf: View {
    let digit: String
    let isTop: Bool
    let style: FlipCardStyle

    var body: some View {
        let h = style.height
        ZStack {
            // Opaque card base: a semi-transparent flap would let the old digit
            // behind it show through and produce a double image.
            RoundedRectangle(cornerRadius: style.corner, style: .continuous)
                .fill(Color(hex: 0x141518))
            RoundedRectangle(cornerRadius: style.corner, style: .continuous)
                .fill(Color.white.opacity(0.035))
            RoundedRectangle(cornerRadius: style.corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.6)
            Text(digit)
                .frame(width: style.width, height: h)
        }
        .frame(width: style.width, height: h)
        .offset(y: isTop ? 0 : -h / 2)
        .frame(width: style.width, height: h / 2, alignment: .top)
        .clipped()
    }
}
