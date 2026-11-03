import Foundation
import AVFoundation

let args = CommandLine.arguments
guard args.count >= 4 else { fputs("usage: mux <video> <audio> <out.mp4>\n", stderr); exit(2) }
let videoURL = URL(fileURLWithPath: args[1])
let audioURL = URL(fileURLWithPath: args[2])
let outURL = URL(fileURLWithPath: args[3])
try? FileManager.default.removeItem(at: outURL)

let video = AVURLAsset(url: videoURL)
let audio = AVURLAsset(url: audioURL)
guard let vTrack = video.tracks(withMediaType: .video).first,
      let aTrack = audio.tracks(withMediaType: .audio).first else {
    fputs("missing tracks\n", stderr); exit(3)
}
let comp = AVMutableComposition()
let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
let dur = CMTimeMinimum(video.duration, audio.duration)
do {
    try cv.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: vTrack, at: .zero)
    try ca.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: aTrack, at: .zero)
} catch { fputs("insert failed: \(error)\n", stderr); exit(4) }
cv.preferredTransform = vTrack.preferredTransform

guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
    fputs("no export session\n", stderr); exit(5)
}
export.outputURL = outURL
export.outputFileType = .mp4
export.shouldOptimizeForNetworkUse = true
let sem = DispatchSemaphore(value: 0)
export.exportAsynchronously { sem.signal() }
sem.wait()
if export.status == .completed {
    print("mux ok \(outURL.path)")
} else {
    fputs("mux failed status=\(export.status.rawValue) error=\(export.error?.localizedDescription ?? "?")\n", stderr)
    exit(6)
}
