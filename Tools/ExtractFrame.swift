import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 4 else { fputs("usage: extract <video> <seconds> <out.png>\n", stderr); exit(2) }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let gen = AVAssetImageGenerator(asset: asset)
gen.appliesPreferredTrackTransform = true
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = .zero
let time = CMTime(seconds: Double(args[2]) ?? 0, preferredTimescale: 600)
guard let cg = try? gen.copyCGImage(at: time, actualTime: nil) else { fputs("extract failed\n", stderr); exit(3) }
let url = URL(fileURLWithPath: args[3]) as CFURL
guard let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else { exit(4) }
CGImageDestinationAddImage(dest, cg, nil)
CGImageDestinationFinalize(dest)
print("ok")
