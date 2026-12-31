import Accelerate
import Foundation

/// Ethan's “Match gong pitch” moves the sustained note, leaving the strike and
/// length intact. Measure the packs once with scripts/gong_pitch.py, never at
/// recording or send time. Each recording (including V2) has its own recipe.
struct GongPitch: Decodable, Sendable {
    struct Recipe: Decodable, Sendable {
        let frames: Int
        let sourceHz, widthHz, balance, originalDb, tunedDb: Double
    }
    let version: Int
    let targetHz: Double
    let strikes: [String: Recipe]

    static let bundled: GongPitch? = {
        guard let url = Bundle.main.url(forResource: "GongRoomPitch", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let pitch = try? JSONDecoder().decode(Self.self, from: data),
              pitch.version == 1, (60...300).contains(pitch.targetHz) else { return nil }
        return pitch
    }()

    /// One cache format shared with the optional Codex send hook. Bump the
    /// suffix together with the recipe version when changing the render.
    static let suffix = ".pitch-v1.wav"
    static func isMatched(_ url: URL) -> Bool { url.lastPathComponent.hasSuffix(suffix) }

    static func readSetting(_ url: URL) -> Bool {
        var info = stat()
        if lstat(url.path, &info) != 0 { return errno == ENOENT }
        guard (info.st_mode & S_IFMT) == S_IFREG, (1...64).contains(info.st_size) else { return false }
        return (try? JSONDecoder().decode(Bool.self, from: Data(contentsOf: url))) ?? false
    }

    static func writeSetting(_ enabled: Bool, to url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFREG {
            throw CocoaError(.fileWriteNoPermission)
        }
        try JSONEncoder().encode(enabled).write(to: url, options: .atomic)
    }

    private static func cache(for original: URL) -> URL {
        original.deletingLastPathComponent().appending(path: original.deletingPathExtension().lastPathComponent + suffix)
    }

    /// A loudness edit replaces the source WAV. Never play the old level
    /// while the replacement is being prepared. Unknown packs still play dry.
    func playback(_ original: URL) -> URL {
        guard let recipe = strikes[original.deletingPathExtension().lastPathComponent] else { return original }
        let copy = Self.cache(for: original)
        var source = stat(), result = stat()
        guard lstat(original.path, &source) == 0, (source.st_mode & S_IFMT) == S_IFREG,
              lstat(copy.path, &result) == 0, (result.st_mode & S_IFMT) == S_IFREG,
              source.st_size == result.st_size, source.st_size == 44 + 4 * recipe.frames,
              (result.st_mtimespec.tv_sec, result.st_mtimespec.tv_nsec) >=
                (source.st_mtimespec.tv_sec, source.st_mtimespec.tv_nsec) else { return original }
        return copy
    }

    /// Serialise against Gong Room's existing loudness writer. Use a utility
    /// task and atomic files so previews and sends never wait on this lock.
    func prepare(_ originals: [URL], in directory: URL) -> Bool {
        let lock = open(directory.appending(path: ".match.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { return false }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { return false }
        let amountFile = directory.appending(path: ".match.json")
        let amount = (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: amountFile)))?["amount"]
        var complete = true
        for url in originals {
            if Task.isCancelled { return false }
            guard playback(url) == url else { continue }
            let copy = Self.cache(for: url)
            var source = stat(), existing = stat()
            guard let recipe = strikes[url.deletingPathExtension().lastPathComponent],
                  lstat(url.path, &source) == 0, (source.st_mode & S_IFMT) == S_IFREG,
                  source.st_size == 44 + 4 * recipe.frames,
                  lstat(copy.path, &existing) != 0 || (existing.st_mode & S_IFMT) == S_IFREG,
                  let wav = try? Data(contentsOf: url),
                  let data = render(wav, recipe: recipe, matchedAmount: amount),
                  (try? data.write(to: copy, options: .atomic)) != nil else {
                complete = false
                continue
            }
        }
        return complete
    }

    /// Translate the resonant band by a whole number of FFT bins. Treat L + iR
    /// as one complex signal and mirror the operation at negative frequencies.
    /// That keeps both channels in phase without mixing them into mono.
    func render(_ wav: Data, recipe: Recipe, matchedAmount: Int?) -> Data? {
        let frames = recipe.frames
        guard (4800...480000).contains(frames), (0...100).contains(matchedAmount ?? 100),
              wav.count == 44 + 4 * frames, wav.prefix(4).elementsEqual("RIFF".utf8),
              wav[8..<16].elementsEqual("WAVEfmt ".utf8),
              wav[16..<36].elementsEqual([16,0,0,0,1,0,2,0,128,187,0,0,0,238,2,0,4,0,16,0]),
              wav[36..<40].elementsEqual("data".utf8),
              wav.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 40, as: UInt32.self) }) == 4 * frames,
              (40...2400).contains(recipe.sourceHz), (1...150).contains(recipe.widthHz),
              (0...1).contains(recipe.balance), abs(recipe.originalDb) <= 60, abs(recipe.tunedDb) <= 60
        else { return nil }
        // A take already at the median needs no filtering. The linked
        // bank has its gain applied, while offline packs still need it.
        let correction = matchedAmount.map { (recipe.tunedDb - recipe.originalDb) * Double($0) / 100 } ?? recipe.tunedDb
        let scale = Float(pow(10, correction / 20))
        if recipe.sourceHz == targetHz {
            guard scale != 1 else { return wav }
            var leveled = wav
            leveled.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                let samples = bytes.bindMemory(to: Int16.self)
                for i in 22..<samples.count {
                    samples[i] = Int16(clamping: Int((Float(samples[i]) * scale).rounded()))
                }
            }
            return leveled
        }
        let power = vDSP_Length(ceil(log2(Double(frames + 24000))))
        let count = 1 << power
        guard let setup = vDSP_create_fftsetup(power, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }
        var left = [Float](repeating: 0, count: count), right = left
        wav.withUnsafeBytes { bytes in
            for i in 0..<frames {
                left[i] = Float(bytes.loadUnaligned(fromByteOffset: 44 + 4*i, as: Int16.self))
                right[i] = Float(bytes.loadUnaligned(fromByteOffset: 46 + 4*i, as: Int16.self))
            }
        }
        func transform(_ direction: FFTDirection) {
            left.withUnsafeMutableBufferPointer { real in
                right.withUnsafeMutableBufferPointer { imaginary in
                    var signal = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                    vDSP_fft_zip(setup, &signal, 1, power, direction)
                }
            }
        }
        transform(FFTDirection(FFT_FORWARD))
        let target = targetHz, hz = 48000.0 / Double(count)
        let shift = Int(((target - recipe.sourceHz) / hz).rounded())
        let end = Int(ceil((max(target, recipe.sourceHz) + max(90, 3 * recipe.widthHz)) / hz))
        func band(_ f: Double, _ centre: Double, _ width: Double) -> Double {
            let d = (f - centre) / width
            return exp(-0.5 * d * d * d * d)
        }
        // Read the original bins before changing either side. Only the low
        // spectrum needs a mask. The rest gets one constant gain.
        let real = left, imag = right
        vDSP.multiply(Float(recipe.balance), real, result: &left)
        vDSP.multiply(Float(recipe.balance), imag, result: &right)
        for k in 0...end {
            let f = Double(k) * hz, j = k - shift
            let trim = (0.45 + 0.55 * min(1, max(0, (f - 32) / 32))) * (1 - 0.42 * band(f, target, 17))
            let keep = Float(recipe.balance * trim * (1 - band(f, recipe.sourceHz, recipe.widthHz)))
            let move = j > 0 && k > 0 ? Float(band(Double(j) * hz, recipe.sourceHz, recipe.widthHz)) : 0
            left[k] = real[k] * keep + real[max(j, 0)] * move
            right[k] = imag[k] * keep + imag[max(j, 0)] * move
            if k > 0 {
                left[count-k] = real[count-k] * keep + real[count-max(j, 1)] * move
                right[count-k] = imag[count-k] * keep + imag[count-max(j, 1)] * move
            }
        }
        transform(FFTDirection(FFT_INVERSE))
        let inverse = 1 / Float(count)
        var output = wav
        output.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            let samples = bytes.bindMemory(to: Int16.self)
            for i in 0..<frames {
                let t = min(1, max(0, Float(i - 288) / 2304))
                let fade = t == 1 ? 1 : sin(t * .pi / 2)
                let wet = fade * fade
                let index = 22 + 2 * i
                func sample(_ dry: Int16, _ processed: Float) -> Int16 {
                    let mixed = Float(dry) * (1 - wet) + processed * inverse * wet
                    return Int16(clamping: Int((mixed * scale).rounded()))
                }
                samples[index] = sample(samples[index], left[i])
                samples[index+1] = sample(samples[index+1], right[i])
            }
        }
        return output
    }
}
