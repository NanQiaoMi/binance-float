import Foundation
import CoreGraphics
let pid = Int32(CommandLine.arguments[1]) ?? 0
let opts = CGWindowListOption(arrayLiteral: .optionOnScreenOnly, .excludeDesktopElements)
let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    guard let owner = w[kCGWindowOwnerPID as String] as? Int, owner == Int(pid) else { continue }
    let num = w[kCGWindowNumber as String] as? Int ?? 0
    let layer = w[kCGWindowLayer as String] as? Int ?? 0
    let name = w[kCGWindowName as String] as? String ?? "(no name)"
    if let b = w[kCGWindowBounds as String] as? [String: Any] {
        let x = b["X"] ?? 0, y = b["Y"] ?? 0, ww = b["Width"] ?? 0, hh = b["Height"] ?? 0
        print("id=\(num) layer=\(layer) name=\(name) x=\(x) y=\(y) w=\(ww) h=\(hh)")
    }
}
