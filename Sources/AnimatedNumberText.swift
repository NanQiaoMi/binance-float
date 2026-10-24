import SwiftUI

/// Number motion hierarchy:
/// - `roll`: one short, non-bouncy numeric roll for the primary number.
/// - default: a quiet crossfade for secondary numbers, so the 3s refresh
///   doesn't turn the whole widget into a slot machine.
struct AnimatedMoneyText: View {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false
    var roll: Bool = false

    var body: some View {
        Text(signed
             ? Fmt.money(value, decimals: decimals, signed: true)
             : Fmt.money(value, decimals: decimals))
            .contentTransition(roll ? .numericText() : .opacity)
            .animation(roll ? Motion.heroNumber : Motion.quietNumber, value: value)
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
