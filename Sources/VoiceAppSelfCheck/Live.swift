import Foundation
import VoiceAppCore

enum Live {
    static func run(seconds: Int, generatedRate: Double?) throws {
        let reader = try BlackHoleSink.reader()
        let device = reader.source
        print("BlackHole 2ch · \(device.rate) Hz · \(device.frames) frames · \(seconds) seconds")
        try reader.start()
        defer { reader.stop() }
        let tone = try generatedRate.map { try TestTone(rate: $0) }
        if let tone {
            print("Silent clock · \(tone.clock.name) · \(tone.clock.rate) Hz · \(tone.clock.frames) frames")
            try tone.start()
        }
        defer { tone?.stop() }
        let clock = ProcessInfo.processInfo
        let start = clock.systemUptime
        var nextReport = 60.0
        var last: UInt64 = 0
        var maximum: Float = 0
        while clock.systemUptime - start < Double(seconds) {
            Thread.sleep(forTimeInterval: 0.5)
            let elapsed = clock.systemUptime - start
            let frames = reader.frames
            let peak = reader.peaks().0
            maximum = max(maximum, peak)
            guard device.available && frames > last && reader.error == 0 else {
                throw AudioFault("BlackHole reader stopped. Check access and device.")
            }
            last = frames
            guard let tone else { continue }
            let stats = tone.sink.bridge.stats
            guard tone.clock.available && stats.overruns == 0 && stats.underruns == 0 &&
                    tone.maxQueue < 3 * stats.target else {
                throw AudioFault("At \(frames) frames · queue \(stats.queued) · underruns \(stats.underruns) overruns \(stats.overruns) · check clock and route.")
            }
            if elapsed >= 1 && (!stats.ready || !(0.125...0.16).contains(peak)) {
                throw AudioFault("Expected the boosted tone, received peak \(peak).")
            }
            if elapsed >= nextReport {
                print("\(Int(elapsed)) s · queue \(stats.queued) · returned \(frames) frames · peak \(peak)")
                fflush(stdout)
                nextReport += 60
            }
        }
        guard maximum > 0, reader.frames > UInt64(Double(seconds - 1) * device.rate) else {
            throw AudioFault("Silent or missing BlackHole input.")
        }
        if let tone, let rate = generatedRate {
            let stats = tone.sink.bridge.stats
            print("Generated \(rate) Hz · queue after write \(tone.minQueue)...\(tone.maxQueue) · last snapshot \(stats.queued) · target \(stats.target)")
            print("Underruns \(stats.underruns) overruns \(stats.overruns)")
        }
        print("Read \(reader.frames) frames · peak \(maximum)")
    }
}
