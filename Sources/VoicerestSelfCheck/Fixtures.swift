import Foundation
import VoicerestCore

enum Fixtures {
    static let blocks = [128, 256, 13, 512, 1, 37, 64, 1024, 251]
    static func tone(_ count: Int, amplitude: Float = 0.03548134, frequency: Double = 1000) -> [Float] {
        (0..<count).map { amplitude * Float(sin(Double($0) * (2 * .pi * frequency / 48000))) }
    }

    static func render(_ samples: [Float], _ mode: Processing, boost: Float = 12, speakers: Bool = false) -> [Float] {
        let chain = Chain(rate: 48000, boost: boost, processing: mode, speakers: speakers)!
        var output = [Float](repeating: 0, count: samples.count)
        samples.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { result in
                var offset = 0
                var block = 0
                while offset < samples.count {
                    let count = min(blocks[block % blocks.count], samples.count - offset)
                    chain.process(input.baseAddress! + offset, into: result.baseAddress! + offset, count: count)
                    offset += count
                    block += 1
                }
            }
        }
        return output
    }

    static func switching(_ mode: Processing, _ inject: Bool) -> Double {
        let chain = Chain(rate: 48000, boost: 0, processing: mode)!
        let input = tone(48000, amplitude: 0.06, frequency: 140)
        var output = [Float](repeating: 0, count: input.count)
        input.withUnsafeBufferPointer { samples in
            output.withUnsafeMutableBufferPointer { result in
                for i in 0..<20 {
                    chain.set(boost: i % 2 == 0 ? 0 : 18, processing: i % 3 == 0 ? mode : (mode == .b ? .c : .b))
                    chain.process(samples.baseAddress! + i*2400, into: result.baseAddress! + i*2400, count: 2400)
                }
            }
        }
        if inject { output[2400] += 0.25 }
        return Double(zip(output, output.dropFirst()).map { abs($1 - $0) }.max() ?? .nan)
    }

    static func cpu(_ mode: Processing, _ inject: Bool) -> Double {
        let input = tone(1024, amplitude: 0.3)
        let chain = Chain(rate: 48000, boost: 12, processing: mode)!
        var result = [Float](repeating: 0, count: input.count)
        let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        input.withUnsafeBufferPointer { samples in
            result.withUnsafeMutableBufferPointer { output in
                var remaining = 120 * 48000
                var block = 0
                while remaining > 0 {
                    let count = min(blocks[block % blocks.count], remaining)
                    chain.process(samples.baseAddress!, into: output.baseAddress!, count: count)
                    if inject {
                        for _ in 0..<180 {
                            chain.process(samples.baseAddress!, into: output.baseAddress!, count: count)
                        }
                    }
                    remaining -= count
                    block += 1
                }
            }
        }
        let end = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        return 100 * Double(end - start) / 1e9 / 120
    }
}
