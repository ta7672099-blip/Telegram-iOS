import Foundation
import AVFoundation

// simctl can exit successfully after capturing only a still on a busy machine.
let movie = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
guard let track = try await movie.loadTracks(withMediaType: .video).first else {
    fatalError("Missing video track")
}
let reader = try AVAssetReader(asset: movie)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
reader.add(output)
precondition(reader.startReading())
var count = 0
while output.copyNextSampleBuffer() != nil {
    count += 1
}
let duration = try await movie.load(.duration).seconds
print("Simulator recording contains \(count) frames over \(duration) seconds")
let minimum = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 45
guard reader.status == .completed, count >= minimum, duration >= 5 else {
    fatalError("The clip does not cover the falling, scroll and melt sequence")
}
