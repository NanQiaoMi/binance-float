import Foundation
import AVFoundation
let args = CommandLine.arguments
guard args.count >= 2 else { exit(2) }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let dur = CMTimeGetSeconds(asset.duration)
if let track = asset.tracks(withMediaType: .video).first {
    let size = track.naturalSize
    print(String(format: "duration=%.3fs size=%.0fx%.0f fps=%.3f", dur, size.width, size.height, track.nominalFrameRate))
} else { print("no video track") }
