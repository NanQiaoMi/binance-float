import AppKit
let path = CommandLine.arguments[1]
guard let img = NSImage(contentsOfFile: path),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let data = cg.dataProvider?.data as Data? else { print("fail"); exit(1) }
let bpp = cg.bitsPerPixel / 8
let bpr = cg.bytesPerRow
func px(_ x: Int, _ y: Int) -> String {
    let i = y * bpr + x * bpp
    let r = Int(data[i]), g = Int(data[i+1]), b = Int(data[i+2])
    return String(format: "#%02X%02X%02X", r, g, b)
}
for y in stride(from: 300, through: 1000, by: 20) {
    print("y=\(y) x40=\(px(40,y)) x820=\(px(820,y))")
}
