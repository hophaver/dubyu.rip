import XCTest
@testable import dubyu_rip

final class AudioAnalyzerTests: XCTestCase {
    let sr = 22050.0

    /// Short decaying 1 kHz "clicks" with a softer off-beat hat, like a 4/4 kick + hat.
    func clickTrack(bpm: Double, seconds: Double, offbeat: Bool = true) -> [Float] {
        var out = [Float](repeating: 0, count: Int(seconds * sr))
        let period = 60.0 / bpm
        var t = 0.0
        var beat = 0
        while t < seconds {
            add(&out, at: t, freq: 900, amp: 0.9, length: 0.03)
            if offbeat { add(&out, at: t + period / 2, freq: 6000, amp: 0.25, length: 0.015) }
            t += period
            beat += 1
        }
        return out
    }

    private func add(_ buf: inout [Float], at t: Double, freq: Double, amp: Double, length: Double) {
        let start = Int(t * sr)
        let n = Int(length * sr)
        for i in 0..<n where start + i < buf.count {
            let env = exp(-Double(i) / (Double(n) / 4))
            buf[start + i] += Float(amp * env * sin(2 * .pi * freq * Double(i) / sr))
        }
    }

    func chord(_ midiNotes: [Int], seconds: Double) -> [Float] {
        let count = Int(seconds * sr)
        var out = [Float](repeating: 0, count: count)
        for note in midiNotes {
            let f = 440 * pow(2, Double(note - 69) / 12)
            for i in 0..<count {
                // fundamental + a weaker 2nd harmonic, like a real instrument
                let x = 2 * Double.pi * f * Double(i) / sr
                out[i] += Float(0.2 * sin(x) + 0.06 * sin(2 * x))
            }
        }
        return out
    }

    func testBPMClickTracks() {
        for bpm in [100.0, 124.0, 128.0, 140.0, 174.0] {
            let est = AudioAnalyzer.estimateBPM(samples: clickTrack(bpm: bpm, seconds: 60), sampleRate: sr)
            XCTAssertNotNil(est)
            XCTAssertEqual(est ?? 0, bpm, accuracy: 0.6, "expected \(bpm), got \(est ?? -1)")
        }
    }

    func testBPMPrefersWindowForSlowTempo() {
        // 64 BPM kicks (no hats) should fold into 70–180 → 128.
        let est = AudioAnalyzer.estimateBPM(samples: clickTrack(bpm: 64, seconds: 60, offbeat: false), sampleRate: sr)
        XCTAssertEqual(est ?? 0, 128, accuracy: 0.6)
    }

    func testKeyFromChords() {
        // A minor: A3 C4 E4
        XCTAssertEqual(AudioAnalyzer.estimateKey(samples: chord([57, 60, 64], seconds: 12), sampleRate: sr)?.name, "Am")
        // C major: C4 E4 G4
        XCTAssertEqual(AudioAnalyzer.estimateKey(samples: chord([60, 64, 67], seconds: 12), sampleRate: sr)?.name, "C")
        // F# minor: F#3 A3 C#4
        XCTAssertEqual(AudioAnalyzer.estimateKey(samples: chord([54, 57, 61], seconds: 12), sampleRate: sr)?.name, "F#m")
        // Bb major: Bb3 D4 F4
        XCTAssertEqual(AudioAnalyzer.estimateKey(samples: chord([58, 62, 65], seconds: 12), sampleRate: sr)?.name, "Bb")
    }

    func testKeyProgression() {
        // i–iv–v in D minor: Dm, Gm, Am
        let prog = chord([62, 65, 69], seconds: 6) + chord([55, 58, 62], seconds: 4) + chord([57, 60, 64], seconds: 3) + chord([62, 65, 69], seconds: 6)
        let k = AudioAnalyzer.estimateKey(samples: prog, sampleRate: sr)
        XCTAssertEqual(k?.name, "Dm")
        XCTAssertEqual(k?.camelot, "7A")
    }

    func testCamelotTables() {
        XCTAssertEqual(AudioAnalyzer.minorNames[9], "Am")
        XCTAssertEqual(AudioAnalyzer.minorCamelot[9], "8A")
        XCTAssertEqual(AudioAnalyzer.majorNames[0], "C")
        XCTAssertEqual(AudioAnalyzer.majorCamelot[0], "8B")
    }

    func testFullAnalysisAndSilence() {
        let mix = zip(clickTrack(bpm: 126, seconds: 30), chord([57, 60, 64], seconds: 30)).map { $0 + $1 }
        let result = AudioAnalyzer.analyze(samples: mix, sampleRate: sr)
        XCTAssertEqual(result?.bpm ?? 0, 126, accuracy: 0.6)
        XCTAssertEqual(result?.key, "Am")
        XCTAssertEqual(result?.bpmText, "126")

        XCTAssertNil(AudioAnalyzer.analyze(samples: [Float](repeating: 0, count: Int(sr * 20)), sampleRate: sr))
        XCTAssertNil(AudioAnalyzer.analyze(samples: [Float](repeating: 0.1, count: 100), sampleRate: sr))
    }

    func testBPMText() {
        XCTAssertEqual(TrackAnalysis(bpm: 128, key: "Am", camelot: "8A").bpmText, "128")
        XCTAssertEqual(TrackAnalysis(bpm: 127.5, key: "Am", camelot: "8A").bpmText, "127.5")
    }

    /// End-to-end through the bundled ffmpeg: write a WAV, decode, analyze.
    func testDecodeWithFFmpeg() async throws {
        guard let ffmpeg = ToolLocator.ffmpegExecutableURL() else { throw XCTSkip("ffmpeg not available") }
        let samples = zip(clickTrack(bpm: 120, seconds: 30), chord([60, 64, 67], seconds: 30)).map { ($0 + $1) * 0.5 }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wav = dir.appendingPathComponent("test.wav")
        try writeWAV(samples, sampleRate: Int(sr), to: wav)

        let result = try await AudioAnalyzer.analyze(file: wav, ffmpeg: ffmpeg)
        XCTAssertEqual(result?.bpm ?? 0, 120, accuracy: 0.6)
        XCTAssertEqual(result?.key, "C")

        // Cache round-trip keyed by path + mtime + size.
        let cache = AnalysisCache(fileURL: dir.appendingPathComponent("cache.json"))
        let missing = await cache.lookup(wav)
        XCTAssertNil(missing)
        await cache.store(result, for: wav)
        let hit = await cache.lookup(wav)
        XCTAssertEqual(hit, .some(result))
        await cache.flush()
        let reloaded = AnalysisCache(fileURL: dir.appendingPathComponent("cache.json"))
        let hit2 = await reloaded.lookup(wav)
        XCTAssertEqual(hit2, .some(result))

        // Touching the file invalidates.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: wav.path)
        let stale = await reloaded.lookup(wav)
        XCTAssertNil(stale)

        // Undecodable file → nil result, no throw from the service.
        let junk = dir.appendingPathComponent("junk.mp3")
        try Data("not audio".utf8).write(to: junk)
        let service = AnalysisService(cache: AnalysisCache(fileURL: dir.appendingPathComponent("c2.json")))
        let none = await service.analyze(junk)
        XCTAssertNil(none)
    }

    private func writeWAV(_ samples: [Float], sampleRate: Int, to url: URL) throws {
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * 32767) }
        data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + pcm.count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(pcm.count * 2))
        pcm.forEach { withUnsafeBytes(of: $0.littleEndian) { data.append(contentsOf: $0) } }
        try data.write(to: url)
    }
}
