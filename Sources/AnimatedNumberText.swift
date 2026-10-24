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

/// Primary number motion: only changed digits move. Each changed digit slides
/// out/in vertically, fades, gets a tiny blur, and starts slightly after the
/// digit to its right (ones digit first) for an Apple-like cascade.
struct MorphNumberText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false
    var lift: CGFloat = 2.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var text: String {
        signed ? Fmt.money(value, decimals: decimals, signed: true)
               : Fmt.money(value, decimals: decimals)
    }

    var body: some View {
        if reduceMotion {
            Text(text)
                .contentTransition(.opacity)
                .animation(Motion.quietNumber, value: value)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
        } else {
            let chars = Array(text)
            HStack(spacing: 0) {
                ForEach(Array(chars.enumerated()), id: \.offset) { index, char in
                    if char.isNumber {
                        FlipDigit(digit: String(char),
                                  lift: lift,
                                  delay: Double(chars.count - index) * 0.012)
                    } else {
                        Text(String(char))
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        }
    }
}

private struct FlipDigit: View {
    let digit: String
    let lift: CGFloat
    let delay: Double

    @State private var last: String
    @State private var previous: String
    @State private var direction: CGFloat = 1
    @State private var progress: CGFloat = 1

    init(digit: String, lift: CGFloat, delay: Double) {
        self.digit = digit
        self.lift = lift
        self.delay = delay
        _last = State(initialValue: digit)
        _previous = State(initialValue: digit)
    }

    var body: some View {
        ZStack {
            Text("0").opacity(0)
            if progress < 1 {
                Text(previous)
                    .offset(y: -direction * lift * progress)
                    .opacity(1 - progress)
                    .blur(radius: 0.4 * progress)
            }
            Text(digit)
                .offset(y: direction * lift * (1 - progress))
                .opacity(progress)
                .blur(radius: 0.4 * (1 - progress))
        }
        .onAppear {
            last = digit
            previous = digit
        }
        .onChange(of: digit) { newDigit in
            guard newDigit != last else { return }
            previous = last
            direction = newDigit > last ? 1 : -1
            last = newDigit
            progress = 0
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82).delay(delay)) {
                progress = 1
            }
        }
    }
}
