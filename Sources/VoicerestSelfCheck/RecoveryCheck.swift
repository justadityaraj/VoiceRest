import Foundation
import VoicerestCore

enum RecoveryCheck {
    private final class Probe: AudioStream {
        let bridge: ClockBridge
        var monitor = FeedMonitor(now: 0)
        var now = 0.0
        var stopped = false
        let input = [Float](repeating: 0.1, count: 1024)
        var output = [Float](repeating: 1, count: 256)

        init(rate: Double) {
            bridge = ClockBridge(inputRate: rate, outputRate: 48000, inputFrames: 128, outputFrames: 128)!
        }

        func check() throws -> Bool { try monitor.check(bridge.stats, now: now) }

        func stop() {
            stopped = true
            bridge.mute()
        }

        func read() { bridge.read(into: &output, frames: 128) }

        func starve() -> Bool {
            let before = bridge.stats.underruns
            for _ in 0..<10 where bridge.stats.ready { read() }
            return bridge.stats.underruns == before + 1 && !bridge.stats.ready && output.allSatisfy { $0 == 0 }
        }

        func prime() -> Bool {
            bridge.write(input, frames: Int(bridge.stats.target - bridge.stats.queued) - 1)
            read()
            guard !bridge.stats.ready && output.allSatisfy({ $0 == 0 }) else { return false }
            bridge.write(input, frames: 1)
            read()
            return bridge.stats.ready && output.dropFirst(32).allSatisfy { abs($0 - 0.1) < 0.001 }
        }
    }

    static func resume(rate: Double, inject: Bool) -> Bool {
        let probe = Probe(rate: rate)
        guard probe.prime(), probe.starve(), (try? probe.check()) == true else { return false }
        if inject { probe.bridge.mute() }
        guard probe.prime() else { return false }
        for _ in 0..<40 { probe.bridge.write(probe.input, frames: 1024) }
        probe.read()
        guard probe.output.allSatisfy({ $0 == 0 }), !probe.bridge.stats.ready,
              probe.bridge.stats.overruns == 1, probe.prime() else { return false }
        probe.stop()
        probe.read()
        return !probe.bridge.stats.ready && probe.output.allSatisfy { $0 == 0 }
    }

    static func sustained(rate: Double, inject: Bool) -> Bool {
        let probe = Probe(rate: rate)
        var starts = 0
        var alerts = [String]()
        let run = Sending(start: {
            starts += 1
            guard starts == 1 else { throw AudioFault("Microphone disconnected.") }
            return probe
        }, notify: { if !inject { alerts.append($0) } })
        guard probe.prime(), run.poll(now: 0) == .live else { return false }
        for second in 1...4 {
            probe.now = Double(second)
            guard probe.starve() else { return false }
            let state = run.poll(now: probe.now)
            if second == 4 {
                guard state == .retrying && probe.stopped else { return false }
            } else if state != .live || !probe.prime() { return false }
        }
        for (time, expected) in [(4.9, 1), (5.0, 2), (6.9, 2), (7.0, 3), (10.9, 3)] {
            guard run.poll(now: time) == .retrying, starts == expected, alerts.isEmpty else { return false }
        }
        let message = "Voicerest stopped sending: Microphone disconnected."
        return run.poll(now: 11) == .stopped(message) && run.poll(now: 30) == .stopped(message) &&
            starts == 4 && alerts == [message]
    }

    static func rebuild(rate: Double) -> Bool {
        var starts = 0
        var alerts = 0
        let run = Sending(start: { () throws -> Probe in
            starts += 1
            if starts == 1 { throw AudioFault("Device missing.") }
            return Probe(rate: rate)
        }, notify: { _ in alerts += 1 })
        guard run.poll(now: 0) == .retrying, run.poll(now: 1) == .starting, let probe = run.stream,
              probe.prime(), run.poll(now: 1.1) == .live else { return false }
        for i in [1, 2, 3, 12] {
            probe.now = Double(i)
            guard probe.starve(), run.poll(now: probe.now) == .live, probe.prime() else { return false }
        }
        probe.now = 13
        guard run.poll(now: 13) == .live else { return false }
        probe.now = 16
        guard run.poll(now: 16) == .retrying else { return false }
        run.stop()
        _ = run.poll(now: 30)
        return probe.stopped && starts == 2 && alerts == 0
    }
}
