import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("context")
}
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255
    let g = CGFloat((hex >> 8) & 0xFF) / 255
    let b = CGFloat(hex & 0xFF) / 255
    return CGColor(colorSpace: cs, components: [r, g, b, alpha])!
}

func roundedPath(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ path: CGPath, _ cgColor: CGColor) {
    ctx.addPath(path)
    ctx.setFillColor(cgColor)
    ctx.fillPath()
}

func stroke(_ path: CGPath, _ cgColor: CGColor, _ width: CGFloat) {
    ctx.addPath(path)
    ctx.setStrokeColor(cgColor)
    ctx.setLineWidth(width)
    ctx.strokePath()
}

func verticalGradient(_ path: CGPath, top: CGColor, bottom: CGColor) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: cs, colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 950), end: CGPoint(x: 512, y: 70), options: [])
    ctx.restoreGState()
}

let outerRect = CGRect(x: 72, y: 72, width: 880, height: 880)
let outer = roundedPath(outerRect, 200)

// Drop shadow behind the rounded square.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 46, color: color(0x000000, 0.55))
fill(outer, color(0x0B0F14))
ctx.restoreGState()

// Background gradient with a green glow.
ctx.saveGState()
ctx.addPath(outer)
ctx.clip()
let bg = CGGradient(colorsSpace: cs,
                    colors: [color(0x1A2532), color(0x06090D)] as CFArray,
                    locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 160, y: 920), end: CGPoint(x: 900, y: 90), options: [])
if let glow = CGGradient(colorsSpace: cs,
                         colors: [color(0x2EBD85, 0.34), color(0x2EBD85, 0.0)] as CFArray,
                         locations: [0, 1]) {
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 780, y: 800), startRadius: 0,
                           endCenter: CGPoint(x: 780, y: 800), endRadius: 460, options: [])
}
// Faint grid texture.
ctx.setStrokeColor(color(0xFFFFFF, 0.028))
ctx.setLineWidth(1.2)
for i in stride(from: 120, through: 920, by: 64) {
    ctx.move(to: CGPoint(x: CGFloat(i), y: 90))
    ctx.addLine(to: CGPoint(x: CGFloat(i), y: 936))
}
for i in stride(from: 120, through: 920, by: 64) {
    ctx.move(to: CGPoint(x: 90, y: CGFloat(i)))
    ctx.addLine(to: CGPoint(x: 936, y: CGFloat(i)))
}
ctx.strokePath()
ctx.restoreGState()

stroke(outer, color(0xFFFFFF, 0.09), 3)

// Floating card.
let cardRect = CGRect(x: 148, y: 238, width: 728, height: 508)
let card = roundedPath(cardRect, 58)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -24), blur: 54, color: color(0x000000, 0.55))
verticalGradient(card, top: color(0x1C2733, 1.0), bottom: color(0x0D131A, 1.0))
ctx.restoreGState()
stroke(card, color(0xFFFFFF, 0.10), 2.5)

// Card header dots.
let dotY: CGFloat = 695
fill(CGPath(ellipseIn: CGRect(x: 196, y: dotY - 9, width: 18, height: 18), transform: nil), color(0x2EBD85))
fill(CGPath(ellipseIn: CGRect(x: 226, y: dotY - 9, width: 18, height: 18), transform: nil), color(0x394655))
fill(CGPath(ellipseIn: CGRect(x: 256, y: dotY - 9, width: 18, height: 18), transform: nil), color(0x394655))
// Header divider.
ctx.setStrokeColor(color(0xFFFFFF, 0.06))
ctx.setLineWidth(2)
ctx.move(to: CGPoint(x: 190, y: 664))
ctx.addLine(to: CGPoint(x: 834, y: 664))
ctx.strokePath()

// Chart grid.
ctx.setStrokeColor(color(0xFFFFFF, 0.045))
ctx.setLineWidth(2)
for y: CGFloat in [340, 430, 520] {
    ctx.move(to: CGPoint(x: 196, y: y))
    ctx.addLine(to: CGPoint(x: 830, y: y))
}
ctx.strokePath()

// Candles.
func candle(x: CGFloat, wickTop: CGFloat, wickBottom: CGFloat, bodyTop: CGFloat, bodyBottom: CGFloat, up: Bool) {
    let c = up ? color(0x2EBD85, 0.9) : color(0xF6465D, 0.9)
    ctx.setFillColor(c)
    ctx.fill(CGRect(x: x - 4, y: wickBottom, width: 8, height: wickTop - wickBottom))
    let body = CGPath(roundedRect: CGRect(x: x - 24, y: bodyBottom, width: 48, height: bodyTop - bodyBottom),
                      cornerWidth: 7, cornerHeight: 7, transform: nil)
    fill(body, c)
}
candle(x: 280, wickTop: 440, wickBottom: 330, bodyTop: 412, bodyBottom: 356, up: true)
candle(x: 392, wickTop: 468, wickBottom: 352, bodyTop: 442, bodyBottom: 382, up: false)
candle(x: 504, wickTop: 518, wickBottom: 394, bodyTop: 496, bodyBottom: 432, up: true)
candle(x: 616, wickTop: 558, wickBottom: 438, bodyTop: 532, bodyBottom: 474, up: true)
candle(x: 728, wickTop: 594, wickBottom: 470, bodyTop: 570, bodyBottom: 510, up: false)

// Rising performance line.
let points = [CGPoint(x: 196, y: 352), CGPoint(x: 300, y: 402), CGPoint(x: 398, y: 376),
              CGPoint(x: 492, y: 470), CGPoint(x: 586, y: 508), CGPoint(x: 680, y: 590),
              CGPoint(x: 776, y: 618)]
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 26, color: color(0x2EBD85, 0.75))
ctx.setStrokeColor(color(0x2EBD85))
ctx.setLineWidth(17)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.beginPath()
ctx.move(to: points[0])
for p in points.dropFirst() { ctx.addLine(to: p) }
ctx.strokePath()
ctx.restoreGState()

// Inner highlight on the line.
ctx.setStrokeColor(color(0xB8FFE0, 0.45))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.beginPath()
ctx.move(to: points[0])
for p in points.dropFirst() { ctx.addLine(to: p) }
ctx.strokePath()

// Arrow head.
let tip = CGPoint(x: 806, y: 632)
let arrow = CGMutablePath()
arrow.move(to: tip)
arrow.addLine(to: CGPoint(x: 756, y: 636))
arrow.addLine(to: CGPoint(x: 782, y: 592))
arrow.closeSubpath()
fill(arrow, color(0x2EBD85))

// Soft top highlight inside the card.
ctx.saveGState()
ctx.addPath(card)
ctx.clip()
let sheen = CGGradient(colorsSpace: cs,
                       colors: [color(0xFFFFFF, 0.07), color(0xFFFFFF, 0.0)] as CFArray,
                       locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 746), end: CGPoint(x: 512, y: 600), options: [])
ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("image") }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon_1024.png"
let url = URL(fileURLWithPath: out)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("dest")
}
CGImageDestinationAddImage(dest, image, nil)
if !CGImageDestinationFinalize(dest) { fatalError("write") }
print(out)
