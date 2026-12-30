import Foundation
import VoiceAppCore

enum BridgeCheck {
    static func simulate(rate: Double, drift: Double, seconds: Int, block: Int = 512, fault: String? = nil) -> Bool {
        let outputFrames = 512
        let bridge = ClockBridge(inputRate: 48000, outputRate: rate, inputFrames: block, outputFrames: outputFrames)!
        let processor = Chain(rate: 48000, boost: 12, processing: .b)!
        let cycle = Fixtures.tone(48000)
        var input = [Float](repeating: 0, count: block)
        var stereo = [Float](repeating: 0, count: outputFrames * 2)
        var inputFrames = 0
        var minDepth = UInt32.max, maxDepth: UInt32 = 0
        var last: Float = 0
        var jump: Float = 0
        var invalid = false
        var errors: UInt32 = 0
        for frame in stride(from: 0, to: Int(rate) * seconds, by: outputFrames) {
            let time = Double(frame) / rate
            while Double(inputFrames) / (48000 * (1 + drift / 1e6)) <= time {
                for i in 0..<block { input[i] = cycle[(inputFrames + i) % cycle.count] }
                input.withUnsafeMutableBufferPointer { data in
                    processor.process(data.baseAddress!, into: data.baseAddress!, count: block)
                }
                if fault != "bridge" || time < 1 { bridge.write(input, frames: block) }
                inputFrames += block
            }
            bridge.read(into: &stereo, frames: outputFrames)
            let stats = bridge.stats
            if !stats.ready { continue }
            minDepth = min(minDepth, stats.queued)
            maxDepth = max(maxDepth, stats.queued)
            var peak: Float = 0
            for i in 0..<outputFrames {
                let x = stereo[2*i]
                if !x.isFinite || x != stereo[2*i+1] { invalid = true }
                jump = max(jump, abs(x - last))
                peak = max(peak, abs(x))
                last = x
            }
            if !(0.13...0.15).contains(peak) { errors += 1 }
        }
        let stats = bridge.stats
        bridge.mute()
        bridge.read(into: &stereo, frames: outputFrames)
        let passed = stats.ready && stats.frames >= UInt64(rate * Double(seconds - 1)) &&
            stats.underruns == 0 && stats.overruns == 0 && maxDepth < 2 * stats.target &&
            !invalid && errors == 0 && jump < 0.025 && stereo.allSatisfy { $0 == 0 }
        print("Simulated \(seconds)s · 48000→\(Int(rate)) Hz · \(block)/\(outputFrames) frames · \(drift) ppm · queue after read \(minDepth)...\(maxDepth) · final \(stats.queued) · underruns \(stats.underruns) overruns \(stats.overruns) · invalid blocks \(errors) · max step \(jump)")
        return passed
    }

    static func toleratesLateBlock(inputRate: Double) -> Bool {
        let block = 512
        let bridge = ClockBridge(inputRate: inputRate, outputRate: 48000, inputFrames: block, outputFrames: block)!
        let samples = [Float](repeating: 0.1, count: block)
        var stereo = [Float](repeating: 0, count: 2 * block)
        var written = 0
        for tick in 0..<1500 {
            let late = tick >= 700 && tick.isMultiple(of: 47)
            let due = Double(late ? tick - 1 : tick) * inputRate / 48000
            while Double(written) <= due {
                bridge.write(samples, frames: block)
                written += 1
            }
            bridge.read(into: &stereo, frames: block)
            if tick >= 700 && (!bridge.stats.ready || abs(stereo[0] - 0.1) > 0.001) { return false }
        }
        return bridge.stats.underruns == 0 && bridge.stats.overruns == 0
    }

    static func overrunMutes() -> Bool {
        let bridge = ClockBridge(inputRate: 48000, outputRate: 48000, inputFrames: 128, outputFrames: 128)!
        let input = [Float](repeating: 0.1, count: 512)
        for _ in 0..<70 { bridge.write(input, frames: 512) }
        var output = [Float](repeating: 1, count: 256)
        bridge.read(into: &output, frames: 128)
        return bridge.stats.overruns == 1 && !bridge.stats.ready && output.allSatisfy { $0 == 0 }
    }
}
