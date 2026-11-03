import Foundation
import AVFoundation
import ImageIO
import CoreGraphics
import CoreVideo

let args = CommandLine.arguments
guard args.count >= 6 else {
    fputs("usage: encode-frames <framesDir> <out.mp4> <width> <height> <fps>\n", stderr); exit(2)
}
let framesDir = args[1]
let outPath = args[2]
let width = Int(args[3]) ?? 960
let height = Int(args[4]) ?? 540
let fps = Int32(args[5]) ?? 24

let fm = FileManager.default
let names = (try? fm.contentsOfDirectory(atPath: framesDir))?.filter { $0.hasSuffix(".png") }.sorted() ?? []
guard !names.isEmpty else { fputs("no frames\n", stderr); exit(3) }

try? fm.removeItem(atPath: outPath)
let outURL = URL(fileURLWithPath: outPath)
let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)
let compression: [String: Any] = [
    AVVideoAverageBitRateKey: 9_000_000,
    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
    AVVideoMaxKeyFrameIntervalKey: 48,
    AVVideoAllowFrameReorderingKey: false,
]
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: compression,
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let attrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
]
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
guard writer.canAdd(input) else { fputs("cannot add input\n", stderr); exit(4) }
writer.add(input)
guard writer.startWriting() else { fputs("startWriting failed: \(writer.error?.localizedDescription ?? "?")\n", stderr); exit(5) }
writer.startSession(atSourceTime: .zero)

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

var appended = 0
for (index, name) in names.enumerated() {
    while !input.isReadyForMoreMediaData { usleep(500) }
    let url = URL(fileURLWithPath: framesDir).appendingPathComponent(name)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
    var pb: CVPixelBuffer?
    if let pool = adaptor.pixelBufferPool {
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
    }
    if pb == nil {
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
    }
    guard let buf = pb else { fputs("pixel buffer failed\n", stderr); exit(6) }
    CVPixelBufferLockBaseAddress(buf, [])
    if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf),
                           width: width, height: height,
                           bitsPerComponent: 8,
                           bytesPerRow: CVPixelBufferGetBytesPerRow(buf),
                           space: colorSpace,
                           bitmapInfo: bitmapInfo) {
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    CVPixelBufferUnlockBaseAddress(buf, [])
    let time = CMTime(value: Int64(index), timescale: fps)
    if adaptor.append(buf, withPresentationTime: time) {
        appended += 1
    } else {
        fputs("append failed at \(index): \(writer.error?.localizedDescription ?? "?")\n", stderr); break
    }
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
print("status=\(writer.status.rawValue) appended=\(appended) error=\(writer.error?.localizedDescription ?? "none")")
