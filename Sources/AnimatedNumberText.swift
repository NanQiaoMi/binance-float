import SwiftUI
import Foundation

/// Subtle flash glow modifier for active numerical updates.
struct TickFlashModifier: ViewModifier {
    let text: String
    let value: Double
    let enabled: Bool

    @State private var previousValue: Double? = nil
    @State private var previousText: String? = nil
    @State private var flashOpacity: Double = 0
    @State private var flashColor: Color = .clear
    @State private var resetTask: Task<Void, Never>? = nil

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(flashColor.opacity(flashOpacity))
                    .padding(.horizontal, -3)
                    .padding(.vertical, -1)
            )
            .onChange(of: text) { newText in
                guard enabled, let prevText = previousText, prevText != newText, let prevVal = previousValue else {
                    previousText = newText
                    previousValue = value
                    return
                }
                flashColor = value >= prevVal ? Theme.green : Theme.red
                flashOpacity = 0.22
                previousText = newText
                previousValue = value
                resetTask?.cancel()
                resetTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    if !Task.isCancelled {
                        withAnimation(.easeOut(duration: 0.35)) {
                            flashOpacity = 0
                        }
                    }
                }
            }
            .onAppear {
                if previousText == nil { previousText = text }
                if previousValue == nil { previousValue = value }
            }
    }
}

/// Native numeric rolling text for monetary amounts with Apple system transition.
struct AnimatedMoneyText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false
    var enableTickFlash: Bool = false
    var hero: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previousValue: Double? = nil

    private var text: String {
        signed ? Fmt.money(value, decimals: decimals, signed: true)
               : Fmt.money(value, decimals: decimals)
    }

    private var countsDown: Bool {
        guard let prev = previousValue else { return false }
        return value < prev
    }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: countsDown))
            .animation(reduceMotion ? Motion.quietNumber : (hero ? Motion.heroNumber : Motion.number), value: value)
            .modifier(TickFlashModifier(text: text, value: value, enabled: enableTickFlash && !reduceMotion))
            .onChange(of: value) { newValue in
                previousValue = newValue
            }
            .onAppear {
                if previousValue == nil {
                    previousValue = value
                }
            }
    }
}

/// Native numeric rolling text for percentages.
struct AnimatedPercentText: View {
    var value: Double
    var signed: Bool = true
    var decimals: Int = 2
    var enableTickFlash: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previousValue: Double? = nil

    private var text: String {
        Fmt.pct(value, signed: signed, decimals: decimals)
    }

    private var countsDown: Bool {
        guard let prev = previousValue else { return false }
        return value < prev
    }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: countsDown))
            .animation(reduceMotion ? Motion.quietNumber : Motion.number, value: value)
            .modifier(TickFlashModifier(text: text, value: value, enabled: enableTickFlash && !reduceMotion))
            .onChange(of: value) { newValue in
                previousValue = newValue
            }
            .onAppear {
                if previousValue == nil {
                    previousValue = value
                }
            }
    }
}

/// Native numeric rolling text for ROE.
struct AnimatedROEText: View {
    var value: Double
    var enableTickFlash: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previousValue: Double? = nil

    private var text: String {
        Fmt.roe(value)
    }

    private var countsDown: Bool {
        guard let prev = previousValue else { return false }
        return value < prev
    }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: countsDown))
            .animation(reduceMotion ? Motion.quietNumber : Motion.number, value: value)
            .modifier(TickFlashModifier(text: text, value: value, enabled: enableTickFlash && !reduceMotion))
            .onChange(of: value) { newValue in
                previousValue = newValue
            }
            .onAppear {
                if previousValue == nil {
                    previousValue = value
                }
            }
    }
}

/// Native numeric rolling text for crypto price and liquidation levels.
struct AnimatedPriceText: View {
    var value: Double
    var enableTickFlash: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previousValue: Double? = nil

    private var text: String {
        Fmt.price(value)
    }

    private var countsDown: Bool {
        guard let prev = previousValue else { return false }
        return value < prev
    }

    var body: some View {
        Text(text)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: countsDown))
            .animation(reduceMotion ? Motion.quietNumber : Motion.number, value: value)
            .modifier(TickFlashModifier(text: text, value: value, enabled: enableTickFlash && !reduceMotion))
            .onChange(of: value) { newValue in
                previousValue = newValue
            }
            .onAppear {
                if previousValue == nil {
                    previousValue = value
                }
            }
    }
}

/// Backward-compatible primary number text with native hardware-accelerated numeric transitions.
struct MorphNumberText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false
    var lift: CGFloat = 2.5
    var enableTickFlash: Bool = false

    var body: some View {
        AnimatedMoneyText(value: value,
                          decimals: decimals,
                          signed: signed,
                          enableTickFlash: enableTickFlash,
                          hero: true)
    }
}
