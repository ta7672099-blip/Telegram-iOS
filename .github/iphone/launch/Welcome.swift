import Foundation
import Vision

// Look for the actual welcome action in a screenshot. Merely launching a process,
// seeing the status bar or an error alert must not pass a white-screen regression test.
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["en-US"]
request.usesLanguageCorrection = true
let handler = VNImageRequestHandler(url: URL(fileURLWithPath: CommandLine.arguments[1]), options: [:])
try handler.perform([request])
let button = (request.results ?? []).contains { observation in
    observation.boundingBox.midY < 0.6 && observation.topCandidates(3).contains { text in
        text.string.lowercased().filter { $0.isLetter }.contains("startmessaging")
    }
}
if !button { exit(1) }
print("PASS: Start Messaging is visible in the iPhone screenshot.")
