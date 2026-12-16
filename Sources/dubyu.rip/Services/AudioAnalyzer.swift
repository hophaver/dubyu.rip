import Accelerate
import Foundation

struct TrackAnalysis: Codable, Equatable, Sendable {
    let bpm: Double
    let key: String
    let camelot: String

    /// "128" when within 0.05 of an integer, otherwise "127.5".
    var bpmText: String {
        let r = (bpm * 10).rounded() / 10
        return abs(r - r.rounded()) < 0.05 ? String(Int(r.rounded())) : String(format: "%.1f", r)
    }
}

/// Offline, deterministic tempo + key estimation.
/// BPM: spectral-flux onset envelope → autocorrelation → comb-scored tempo candidates in 70–180 BPM.
/// Key: chroma from an STFT correlated against Krumhansl–Schmuckler major/minor profiles.
enum AudioAnalyzer {
    static let sampleRate: Double = 22050
    static let analysisSeconds: Double = 150

    enum AnalyzerError: Error { case decodeFailed, tooShort }

    // MARK: Decoding

    /// Decodes up to `seconds` of audio to mono Float PCM at 22050 Hz using ffmpeg.
    static func decode(file: URL, ffmpeg: URL, seconds: Double = analysisSeconds) async throws -> [Float] {
        let out = try await ProcessRunner.run(ffmpeg, [
            "-nostdin", "-v", "error",
            "-i", file.path,
            "-t", String(Int(seconds)),
            "-vn", "-ac", "1", "-ar", String(Int(sampleRate)),
            "-f", "f32le", "-",
        ], timeout: 120)
        guard out.status == 0, out.stdout.count >= 4 else { throw AnalyzerError.decodeFailed }
        let count = out.stdout.count / 4
        var samples = [Float](repeating: 0, count: count)
        _ = samples.withUnsafeMutableBytes { out.stdout.copyBytes(to: $0, count: count * 4) }
        return samples
    }

    static func analyze(file: URL, ffmpeg: URL) async throws -> TrackAnalysis? {
        let samples = try await decode(file: file, ffmpeg: ffmpeg)
        try Task.checkCancellation()
        return analyze(samples: samples, sampleRate: sampleRate)
    }

    static func analyze(samples: [Float], sampleRate: Double) -> TrackAnalysis? {
        guard Double(samples.count) / sampleRate >= 8 else { return nil }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        guard rms > 1e-4 else { return nil }
        guard let bpm = estimateBPM(samples: samples, sampleRate: sampleRate),
              let key = estimateKey(samples: samples, sampleRate: sampleRate) else { return nil }
        return TrackAnalysis(bpm: bpm, key: key.name, camelot: key.camelot)
    }

    // MARK: Tempo

    static func onsetEnvelope(samples: [Float], sampleRate: Double, frameSize: Int = 1024, hop: Int = 256) -> (env: [Float], fps: Double) {
        let fft = SpectrumFFT(size: frameSize)
        let bins = frameSize / 2
        let frames = max(0, (samples.count - frameSize) / hop + 1)
        guard frames > 2 else { return ([], 0) }

        var prev = [Float](repeating: 0, count: bins)
        var cur = [Float](repeating: 0, count: bins)
        var diff = [Float](repeating: 0, count: bins)
        var env = [Float](repeating: 0, count: frames)
        var one: Float = 1
        samples.withUnsafeBufferPointer { buf in
            for f in 0..<frames {
                fft.magnitudes(buf.baseAddress! + f * hop, into: &cur)
                // log compression: log(1 + 10·|X|)
                var ten: Float = 10
                vDSP_vsmul(cur, 1, &ten, &cur, 1, vDSP_Length(bins))
                vDSP_vsadd(cur, 1, &one, &cur, 1, vDSP_Length(bins))
                var n = Int32(bins)
                vvlogf(&cur, cur, &n)
                if f > 0 {
                    vDSP_vsub(prev, 1, cur, 1, &diff, 1, vDSP_Length(bins))
                    var zero: Float = 0
                    vDSP_vthres(diff, 1, &zero, &diff, 1, vDSP_Length(bins))
                    var s: Float = 0
                    vDSP_sve(diff, 1, &s, vDSP_Length(bins))
                    env[f] = s
                }
                swap(&prev, &cur)
            }
        }
        let fps = sampleRate / Double(hop)
        // Subtract a local mean (~0.4 s) and half-wave rectify.
        let w = max(1, Int(0.2 * fps))
        var prefix = [Float](repeating: 0, count: frames + 1)
        for i in 0..<frames { prefix[i + 1] = prefix[i] + env[i] }
        var out = [Float](repeating: 0, count: frames)
        for i in 0..<frames {
            let lo = max(0, i - w), hi = min(frames, i + w + 1)
            let mean = (prefix[hi] - prefix[lo]) / Float(hi - lo)
            out[i] = max(0, env[i] - mean)
        }
        return (out, fps)
    }

    static func autocorrelation(_ x: [Float], maxLag: Int) -> [Float] {
        let n = x.count
        guard n > maxLag + 1 else { return [] }
        var acf = [Float](repeating: 0, count: maxLag + 1)
        x.withUnsafeBufferPointer { p in
            for lag in 0...maxLag {
                var s: Float = 0
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &s, vDSP_Length(n - lag))
                acf[lag] = s / Float(n - lag)
            }
        }
        return acf
    }

    static func estimateBPM(samples: [Float], sampleRate: Double) -> Double? {
        let (env, fps) = onsetEnvelope(samples: samples, sampleRate: sampleRate)
        guard env.count > Int(fps * 6) else { return nil }
        let minBPM = 70.0, maxBPM = 180.0
        let maxLag = Int((60 * fps / minBPM) * 8) + 2
        guard env.count > maxLag * 2 else { return estimateBPMShort(env: env, fps: fps) }
        let acf = autocorrelation(env, maxLag: maxLag)
        guard let a0 = acf.first, a0 > 0 else { return nil }

        func at(_ lag: Double) -> Double {
            let i = Int(lag)
            guard i + 1 < acf.count else { return 0 }
            let f = lag - Double(i)
            return Double(acf[i]) * (1 - f) + Double(acf[i + 1]) * f
        }
        func score(_ bpm: Double, multiples: Int) -> Double {
            let lag = 60 * fps / bpm
            var s = 0.0
            for k in 1...multiples { s += at(lag * Double(k)) }
            return s / Double(multiples)
        }
        // Mild log-normal prior around 125 BPM breaks exact half/double ties.
        func prior(_ bpm: Double) -> Double { exp(-0.5 * pow(log2(bpm / 125), 2)) }

        // The half-beat term favours the true metrical level over 3:2 aliases
        // (e.g. 116 vs 174 when off-beat hats are as strong as kicks).
        func halfBeat(_ bpm: Double) -> Double { at(30 * fps / bpm) }

        var best = minBPM, bestScore = -Double.infinity
        var bpm = minBPM
        while bpm <= maxBPM {
            let s = (score(bpm, multiples: 4) + 0.5 * halfBeat(bpm)) * prior(bpm)
            if s > bestScore { bestScore = s; best = bpm }
            bpm += 0.05
        }
        guard bestScore > 0 else { return nil }
        // Refine with more multiples (finer lag resolution).
        var refined = best, refinedScore = -Double.infinity
        bpm = best - 1.5
        while bpm <= best + 1.5 {
            let s = score(bpm, multiples: 8)
            if s > refinedScore { refinedScore = s; refined = bpm }
            bpm += 0.01
        }
        let rounded = refined.rounded()
        return abs(refined - rounded) < 0.25 ? rounded : (refined * 10).rounded() / 10
    }

    private static func estimateBPMShort(env: [Float], fps: Double) -> Double? {
        let maxLag = Int(60 * fps / 70) + 2
        let acf = autocorrelation(env, maxLag: maxLag)
        let minLag = Int(60 * fps / 180)
        guard acf.count > minLag else { return nil }
        var bestLag = minLag
        for l in minLag..<acf.count where acf[l] > acf[bestLag] { bestLag = l }
        return (60 * fps / Double(bestLag) * 10).rounded() / 10
    }

    // MARK: Key

    static let majorNames = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    static let minorNames = ["Cm", "C#m", "Dm", "Ebm", "Em", "Fm", "F#m", "Gm", "G#m", "Am", "Bbm", "Bm"]
    static let majorCamelot = ["8B", "3B", "10B", "5B", "12B", "7B", "2B", "9B", "4B", "11B", "6B", "1B"]
    static let minorCamelot = ["5A", "12A", "7A", "2A", "9A", "4A", "11A", "6A", "1A", "8A", "3A", "10A"]
    static let majorProfile: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minorProfile: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]

    static func chroma(samples: [Float], sampleRate: Double, frameSize: Int = 8192, hop: Int = 4096) -> [Double] {
        let fft = SpectrumFFT(size: frameSize)
        let bins = frameSize / 2
        // Bin → (pitch class, weight); only 65 Hz … 2.1 kHz.
        var map: [(bin: Int, pc: Int, w: Float)] = []
        for k in 1..<bins {
            let f = Double(k) * sampleRate / Double(frameSize)
            guard f >= 65, f <= 2100 else { continue }
            let midi = 69 + 12 * log2(f / 440)
            let nearest = midi.rounded()
            let dev = midi - nearest
            let w = Float(pow(cos(Double.pi * dev), 2))
            guard w > 0.05 else { continue }
            map.append((k, ((Int(nearest) % 12) + 12) % 12, w))
        }
        var chroma = [Double](repeating: 0, count: 12)
        var mags = [Float](repeating: 0, count: bins)
        let frames = max(0, (samples.count - frameSize) / hop + 1)
        samples.withUnsafeBufferPointer { buf in
            for f in 0..<frames {
                fft.magnitudes(buf.baseAddress! + f * hop, into: &mags)
                var frame = [Float](repeating: 0, count: 12)
                for m in map { frame[m.pc] += mags[m.bin] * m.w }
                for i in 0..<12 { chroma[i] += Double(frame[i]) }
            }
        }
        return chroma
    }

    static func pearson(_ a: [Double], _ b: [Double]) -> Double {
        let n = Double(a.count)
        let ma = a.reduce(0, +) / n, mb = b.reduce(0, +) / n
        var num = 0.0, da = 0.0, db = 0.0
        for i in 0..<a.count {
            let x = a[i] - ma, y = b[i] - mb
            num += x * y; da += x * x; db += y * y
        }
        let den = (da * db).squareRoot()
        return den > 0 ? num / den : 0
    }

    /// Best of 24 keys for a chroma vector (index 0 = C).
    static func key(fromChroma chroma: [Double]) -> (name: String, camelot: String, score: Double)? {
        guard chroma.reduce(0, +) > 0 else { return nil }
        var best: (String, String, Double) = ("", "", -2)
        for tonic in 0..<12 {
            let rotated = (0..<12).map { chroma[(tonic + $0) % 12] }
            let maj = pearson(rotated, majorProfile)
            let min = pearson(rotated, minorProfile)
            if maj > best.2 { best = (majorNames[tonic], majorCamelot[tonic], maj) }
            if min > best.2 { best = (minorNames[tonic], minorCamelot[tonic], min) }
        }
        return best.2 > -2 ? best : nil
    }

    static func estimateKey(samples: [Float], sampleRate: Double) -> (name: String, camelot: String)? {
        guard let k = key(fromChroma: chroma(samples: samples, sampleRate: sampleRate)) else { return nil }
        return (k.name, k.camelot)
    }
}

/// Real-input magnitude spectrum via vDSP (Hann window). Not thread-safe: one per analysis.
final class SpectrumFFT {
    let size: Int
    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]

    init(size: Int) {
        self.size = size
        log2n = vDSP_Length(log2(Double(size)).rounded())
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        windowed = [Float](repeating: 0, count: size)
        real = [Float](repeating: 0, count: size / 2)
        imag = [Float](repeating: 0, count: size / 2)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func magnitudes(_ frame: UnsafePointer<Float>, into out: inout [Float]) {
        let half = size / 2
        vDSP_vmul(frame, 1, window, 1, &windowed, 1, vDSP_Length(size))
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half))
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                split.imagp[0] = 0 // packed Nyquist
                vDSP_zvabs(&split, 1, &out, 1, vDSP_Length(half))
            }
        }
    }
}
