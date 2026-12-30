import Foundation

enum Levels {
    static func db(_ amplitude: Double) -> Double { 20 * log10(amplitude) }

    static func loudness(_ signal: [Float]) -> Double {
        var shelf = Biquad(1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585)
        var highpass = Biquad(1, -2, 1, -1.99004745483398, 0.99007225036621)
        var energies = [Double]()
        var sum = 0.0
        for (i, sample) in signal.enumerated() {
            let y = highpass.next(shelf.next(Double(sample)))
            sum += y*y
            if (i + 1) % 4800 == 0 {
                energies.append(sum / 4800)
                sum = 0
            }
        }
        guard energies.count >= 4 else { return .nan }
        let blocks = (3..<energies.count).map { energies[($0-3)...$0].reduce(0, +) / 4 }
        func integrated(_ blocks: [Double]) -> Double {
            -0.691 + 10 * log10(blocks.reduce(0, +) / Double(blocks.count))
        }
        let absolute = blocks.filter { -0.691 + 10 * log10($0) > -70 }
        let relative = integrated(absolute) - 10
        return integrated(absolute.filter { -0.691 + 10 * log10($0) > relative })
    }

    static func truePeak(_ signal: [Float]) -> Double {
        let padded = [Float](repeating: 0, count: 32) + signal + [Float](repeating: 0, count: 32)
        var peak = Double(signal.map(abs).max() ?? 0)
        for fraction in [0.25, 0.5, 0.75] {
            var taps = (-15...16).map { i -> Double in
                let x = (Double(i) - fraction) * .pi
                return sin(x) / x * (0.42 + 0.5 * cos(x / 16) + 0.08 * cos(x / 8))
            }
            let scale = taps.reduce(0, +)
            taps = taps.map { $0 / scale }
            for i in 0...(padded.count - 32) {
                var sample = 0.0
                for j in 0..<32 { sample += Double(padded[i+j]) * taps[j] }
                peak = max(peak, abs(sample))
            }
        }
        return db(peak)
    }

    static func delay(_ pulse: [Float], _ response: [Float]) -> Int? {
        var best = 0.0
        var lag: Int?
        for offset in 0...512 {
            var score = 0.0
            for i in 0..<256 { score += Double(response[i + offset] * pulse[i]) }
            if score > best { best = score; lag = offset }
        }
        return lag
    }
}

private struct Biquad {
    let b0, b1, b2, a1, a2: Double
    var x1 = 0.0, x2 = 0.0
    init(_ b0: Double, _ b1: Double, _ b2: Double, _ a1: Double, _ a2: Double) {
        (self.b0, self.b1, self.b2, self.a1, self.a2) = (b0, b1, b2, a1, a2)
    }
    mutating func next(_ x: Double) -> Double {
        let y = b0*x + x1
        x1 = b1*x - a1*y + x2
        x2 = b2*x - a2*y
        return y
    }
}
