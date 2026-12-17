import Foundation
import AVFoundation
import ImageIO

// The offline chat wrote one image of its live CALayer hierarchy per simulation
// step. Keep all steps and their exact cadence, including on an overloaded VM.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
func read(_ index: Int) -> CGImage {
    let source = folder.appendingPathComponent(String(format: "chat-%03d.png", index))
    let file = CGImageSourceCreateWithURL(source as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(file, 0, nil)!
}
let first = read(0)
let width = first.width
let height = first.height
let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width, AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000, AVVideoMaxKeyFrameIntervalKey: 30]
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height
])
writer.add(input)
precondition(writer.startWriting())
writer.startSession(atSourceTime: .zero)
for index in 0 ... 270 {
    while !input.isReadyForMoreMediaData {
        precondition(writer.status == .writing)
        Thread.sleep(forTimeInterval: 0.02)
    }
    autoreleasepool {
        let image = read(index)
        var storage: CVPixelBuffer?
        precondition(CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &storage) == kCVReturnSuccess)
        let buffer = storage!
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width,
            height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        precondition(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: 30)))
    }
}
input.markAsFinished()
let finished = DispatchSemaphore(value: 0)
writer.finishWriting { finished.signal() }
precondition(finished.wait(timeout: .now() + 180) == .success && writer.status == .completed)
