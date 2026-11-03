import AppKit
import SwiftUI

@MainActor
private struct Preview: View {
    let batch: AnomalyBatch
    let eth: Position
    let series: [Double]
    let expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AnomalyToast(batch: batch, privacy: false, onClose: {}, initiallyExpanded: expanded)
            PositionRow(position: eth, series: series, seriesLoading: false,
                        anomaly: batch.items.first, rangeLabel: "1H", privacy: false,
                        isTestnet: false, hovered: false, onHover: { _ in })
            .background(Color.white.opacity(0.98))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(14)
        .frame(width: 424)
        .background(Color(red: 0.965, green: 0.965, blue: 0.977))
    }
}

@main
struct AnomalyPreviewMain {
    static func main() async {
        var values: [Double] = []
        for i in 0..<40 { values.append(0.5 + 0.2 * sin(Double(i) * 0.35) + Double(i) * 0.012) }
        let eth = Position(symbol: "ETHUSDT", side: .short, quantity: 0.249, entryPrice: 2402,
                           markPrice: 2301.73, unrealizedPnL: 24.97, liquidationPrice: 5189.24,
                           leverage: 150, isolated: false)
        let now = Date()
        let items = [
            AnomalyItem(symbol: "ETH", side: .short, priceChangePct: 1.74, pnlDelta: 24.97,
                        interval: 3, liquidationDistancePct: nil, kind: .priceAndPnl, at: now),
            AnomalyItem(symbol: "SOL", side: .short, priceChangePct: 0.92, pnlDelta: 12.40,
                        interval: 3, liquidationDistancePct: nil, kind: .priceAndPnl, at: now),
            AnomalyItem(symbol: "BCH", side: .short, priceChangePct: 0.81, pnlDelta: 8.20,
                        interval: 3, liquidationDistancePct: 6.2, kind: .liquidation, at: now),
        ]
        let batch = AnomalyBatch(items: items, at: now)
        for expanded in [false, true] {
            let renderer = ImageRenderer(content: Preview(batch: batch, eth: eth, series: values, expanded: expanded))
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { continue }
            let path = expanded ? "/tmp/anomaly-preview-expanded.png" : "/tmp/anomaly-preview.png"
            try? png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }
}
