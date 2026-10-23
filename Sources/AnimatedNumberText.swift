import SwiftUI

/// Apple-style numeric transition: the digits roll natively via
/// `contentTransition(.numericText())` when the value changes.
struct AnimatedMoneyText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false

    var body: some View {
        Text(signed
             ? Fmt.money(value, decimals: decimals, signed: true)
             : Fmt.money(value, decimals: decimals))
            .contentTransition(.numericText())
            .animation(Motion.number, value: value)
    }
}

struct AnimatedPercentText: View {
    var value: Double
    var signed: Bool = true
    var decimals: Int = 2

    var body: some View {
        Text(Fmt.pct(value, signed: signed, decimals: decimals))
            .contentTransition(.numericText())
            .animation(Motion.number, value: value)
    }
}

struct AnimatedROEText: View {
    var value: Double

    var body: some View {
        Text(Fmt.roe(value))
            .contentTransition(.numericText())
            .animation(Motion.number, value: value)
    }
}
