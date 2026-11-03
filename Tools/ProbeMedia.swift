import Foundation
import AVFoundation
let args = CommandLine.arguments
guard args.count >= 2 else { exit(2) }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let dur = CMTimeGetSeconds(asset.duration)
let v = asset.tracks(withMediaType: .video).first
let a = asset.tracks(withMediaType: .audio)
if let v = v {
    print(String(format: "duration=%.3fs size=%.0fx%.0f fps=%.3f", dur, v.naturalSize.width, v.naturalSize.height, v.nominalFrameRate))
}
print("audio_tracks=\(a.count)")
if let a = a.first {
    print(String(format: "audio_duration=%.3fs channels=%d", CMTimeGetSeconds(a.timeRange.duration), a.naturalTimeScale == 0 ? 0 : 2))
}
