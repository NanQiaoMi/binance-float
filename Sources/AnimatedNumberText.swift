import SwiftUI

/// A numeric label whose value interpolates when placed inside an animated
/// transaction. Apply `.animation(.easeOut(duration: 0.55), value: value)` at
/// the call site to get the rolling-number effect.
struct AnimatedMoneyText: View, Animatable {
    var value: Double
    var decimals: Int = 2
    var signed: Bool = false

    var body: some View {
        Text(signed
             ? Fmt.money(value, decimals: decimals, signed: true)
             : Fmt.money(value, decimals: decimals))
    }

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
}

struct AnimatedPercentText: View, Animatable {
    var value: Double
    var signed: Bool = true
    var decimals: Int = 2

    var body: some View {
        Text(Fmt.pct(value, signed: signed, decimals: decimals))
    }

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
}

struct AnimatedROEText: View, Animatable {
    var value: Double

    var body: some View {
        Text(Fmt.roe(value))
    }

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
}
