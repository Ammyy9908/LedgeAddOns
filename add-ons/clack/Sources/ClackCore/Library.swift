import AVFoundation
import Foundation

/// The sounds on this Mac: the ones Clack comes with, and those installed from kbsim, kept in Clack's own folder.
public struct Library: Sendable {
    private let folder: URL

    public init(folder: URL) { self.folder = folder.appendingPathComponent("Sounds") }

    private func file(_ sound: Sound) -> URL { folder.appendingPathComponent(sound.rawValue + ".clack") }

    public func installed() -> Set<Sound> {
        Set(Sound.allCases.filter { $0.source == nil || FileManager.default.fileExists(atPath: file($0).path) })
    }

    public func clips(_ sound: Sound) -> [String: [Int16]] {
        if sound.source == nil { return sound.clips() }
        return (try? Data(contentsOf: file(sound))).map(Clip.unpack) ?? [:]
    }

    public func remove(_ sound: Sound) throws {
        guard sound.source != nil else { return }
        try FileManager.default.removeItem(at: file(sound))
    }

    public struct Unavailable: Error { public init() {} }

    /// Downloads a sound's twelve recordings and saves them the way Clack plays them. Nothing is kept unless all arrive.
    public func install(_ sound: Sound) async throws {
        guard let source = sound.source else { return }
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 60
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("clack-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let recordings = try await withThrowingTaskGroup(of: (String, [Int16]).self) { group in
            for name in Recording.names {
                group.addTask {
                    let (data, response) = try await session.data(from: Recording.base.appendingPathComponent("\(source.folder)/\(name).mp3"))
                    // Each is about 2 KB; anything far bigger isn't one.
                    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 100_000 else { throw Unavailable() }
                    let file = work.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-") + ".mp3")
                    try data.write(to: file)
                    return (name, Recording.trimmed(try Recording.samples(file), gain: source.gain))
                }
            }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        guard let packed = Clip.pack(Recording.clips(recordings)) else { throw Unavailable() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try packed.write(to: file(sound), options: .atomic)
    }
}

/// kbsim's recordings: five letters, Space, Return and Delete going down, and one of each kind coming up.
enum Recording {
    /// One fixed version, so what's downloaded never changes.
    static let base = URL(string: "https://raw.githubusercontent.com/tplai/kbsim/ba103f3b0afa9dab80447aa2e7e2ed80b6bd80e4/src/assets/audio")!
    private static let special = ["space": "SPACE", "return": "ENTER", "delete": "BACKSPACE"]
    static let names = (0..<5).map { "press/GENERIC_R\($0)" } + ["release/GENERIC"]
        + special.values.sorted().flatMap { ["press/" + $0, "release/" + $0] }

    /// Which recording each of Clack's clips plays.
    static func clips(_ recordings: [String: [Int16]]) -> [String: [Int16]] {
        Dictionary(uniqueKeysWithValues: Clip.names.compactMap { name in
            let parts = name.split(separator: "."), key = String(parts[0]), down = parts[1] == "down"
            let file = special[key] ?? (down ? "GENERIC_R\(Int(key)! % 5)" : "GENERIC")
            return recordings[(down ? "press/" : "release/") + file].map { (name, $0) }
        })
    }

    /// Mono, at the rate Clack plays.
    static func samples(_ file: URL) throws -> [Float] {
        let audio = try AVAudioFile(forReading: file)
        guard audio.length > 0, audio.length < 480_000,
              let input = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)),
              let format = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1),
              let converter = AVAudioConverter(from: audio.processingFormat, to: format) else { throw Library.Unavailable() }
        try audio.read(into: input)
        let room = AVAudioFrameCount(Double(input.frameLength) * Sound.rate / audio.processingFormat.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { throw Library.Unavailable() }
        nonisolated(unsafe) var given = false
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            defer { given = true }
            return given ? nil : input
        }
        guard failure == nil, output.frameLength > 0 else { throw Library.Unavailable() }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// Starts a millisecond before the hit, so it sounds as the key goes down, and ends within a fifth of a second.
    static func trimmed(_ samples: [Float], gain: Double) -> [Int16] {
        let peak = samples.map(abs).max() ?? 0
        guard peak > 0, let hit = samples.firstIndex(where: { abs($0) >= peak * 0.3 }) else { return [0] }
        let start = max(0, hit - 48), kept = Array(samples[start..<min(samples.count, start + 9_000)])
        // Some Space bars are recorded far louder than the letters.
        let level = min(Float(gain), 0.65 / peak), fade = min(720, kept.count / 2)
        return kept.enumerated().map { index, sample in
            let edge = min(1, Float(index) / 24, Float(kept.count - 1 - index) / Float(max(fade, 1)))
            return Int16(max(-1, min(1, sample * level * edge)) * 32767)
        }
    }
}
