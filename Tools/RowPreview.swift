import AppKit
import SwiftUI

@MainActor
private struct Preview: View {
    let positions: [Position]
    let privacy: Bool
    var series: [Double] {
        var values: [Double] = []
        for i in 0..<40 {
            let v = 0.5 + 0.2 * sin(Double(i) * 0.35) + Double(i) * 0.012
            values.append(v)
        }
        return values
    }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(positions) { p in
                PositionRow(position: p, series: series, seriesLoading: false,
                            rangeLabel: "1H", privacy: privacy, isTestnet: false,
                            hovered: false, onHover: { _ in })
                Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5)
            }
        }
        .padding(10)
        .frame(width: 424)
        .background(Color(red: 0.965, green: 0.965, blue: 0.977))
    }
}

@main
struct RowPreviewMain {
    static func main() async {
        let positions: [Position] = [
            Position(symbol: "BCHUSDT", side: .short, quantity: 2.117, entryPrice: 283.25, markPrice: 280.39,
                     unrealizedPnL: 6.05, liquidationPrice: 618.33, leverage: 75, isolated: false),
            Position(symbol: "ETHUSDT", side: .short, quantity: 0.249, entryPrice: 2402.00, markPrice: 2301.73,
                     unrealizedPnL: 24.97, liquidationPrice: 5189.24, leverage: 150, isolated: false),
            Position(symbol: "SOLUSDT", side: .short, quantity: 5.73, entryPrice: 104.57, markPrice: 99.3614,
                     unrealizedPnL: 29.85, liquidationPrice: 270.69, leverage: 100, isolated: false),
            Position(symbol: "GOOGLUSDT", side: .long, quantity: 0.93, entryPrice: 321.36, markPrice: 318.51,
                     unrealizedPnL: -2.65, liquidationPrice: 0, leverage: 50, isolated: false),
            Position(symbol: "1000BONKUSDT", side: .long, quantity: 81.6, entryPrice: 0.919, markPrice: 0.90266,
                     unrealizedPnL: -1.33, liquidationPrice: 0, leverage: 75, isolated: true),
        ]
        for privacy in [false, true] {
            let renderer = ImageRenderer(content: Preview(positions: positions, privacy: privacy))
            renderer.scale = 2
            guard let image = renderer.nsImage,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                fputs("render failed\n", stderr); continue
            }
            let path = privacy ? "/tmp/row-preview-privacy.png" : "/tmp/row-preview.png"
            try? png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }
}
