import Foundation

// Types used by the GenErik DJ spectrum analyser. The adapter exports only chroma.
enum CoreError: Error { case invalidAudio(String) }
struct MusicalKey: Equatable {
    enum Mode: String { case major, minor }
    let tonic: Int
    let mode: Mode
}
struct MusicalHarmonicFrame {
    let seconds: Double
    let chroma: [Double]
}

let spectrum = try MusicalSpectrumAnalyzer(sampleRate: 12_000)
let input = FileHandle.standardInput.readDataToEndOfFile()
input.withUnsafeBytes { bytes in
    for sample in bytes.bindMemory(to: Float.self) { spectrum.consume(Double(sample)) }
}
let output = spectrum.harmonicFrames.flatMap { [Float($0.seconds)] + $0.chroma.map(Float.init) }
try output.withUnsafeBytes { bytes in
    try FileHandle.standardOutput.write(contentsOf: Data(bytes))
}
