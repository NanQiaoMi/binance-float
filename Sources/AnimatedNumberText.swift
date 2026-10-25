import SwiftUI
import Foundation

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
    @State private var previousValue: Double

    init(value: Double, decimals: Int = 2, signed: Bool = false, lift: CGFloat = 2.5) {
        self.value = value
        self.decimals = decimals
        self.signed = signed
        self.lift = lift
        _previousValue = State(initialValue: value)
    }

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
            let direction: CGFloat = value >= previousValue ? 1 : -1
            let chars = Array(text)
            HStack(spacing: 0) {
                ForEach(Array(chars.enumerated()), id: \.offset) { index, char in
                    if char.isNumber {
                        FlipDigit(digit: String(char),
                                  lift: lift,
                                  direction: direction,
                                  delay: Double(chars.count - index) * 0.010)
                    } else {
                        Text(String(char))
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .onChange(of: value) { newValue in
                // Keep the previous value long enough for the whole cascade to
                // finish; updating it immediately would flip direction mid-flight.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    previousValue = newValue
                }
            }
        }
    }
}

private struct FlipDigit: View {
    let digit: String
    let lift: CGFloat
    let direction: CGFloat
    let delay: Double

    @State private var last: String
    @State private var previous: String
    @State private var animationDirection: CGFloat = 1
    @State private var progress: CGFloat = 1

    init(digit: String, lift: CGFloat, direction: CGFloat, delay: Double) {
        self.digit = digit
        self.lift = lift
        self.direction = direction
        self.delay = delay
        _last = State(initialValue: digit)
        _previous = State(initialValue: digit)
    }

    var body: some View {
        ZStack {
            Text("0").opacity(0)
            if progress < 1 {
                Text(previous)
                    .offset(y: -animationDirection * lift * progress)
                    .opacity(1 - progress)
            }
            Text(digit)
                .offset(y: animationDirection * lift * (1 - progress))
                .opacity(progress)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0.00),
                .init(color: .white, location: 0.10),
                .init(color: .white, location: 0.90),
                .init(color: .clear, location: 1.00)
            ], startPoint: .top, endPoint: .bottom)
        )
        .onChange(of: digit) { newDigit in
            guard newDigit != last else { return }
            previous = last
            animationDirection = direction
            last = newDigit
            progress = 0
            withAnimation(.easeOut(duration: 0.28).delay(delay)) {
                progress = 1
            }
        }
    }
}
