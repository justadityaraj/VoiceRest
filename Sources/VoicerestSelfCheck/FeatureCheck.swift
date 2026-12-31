import Foundation
import VoicerestCore
import VoiceAudioRT

enum FeatureCheck {
    static func preview(_ mode: Processing, outputRate: Int, fault: String?) -> (audio: Bool, isolated: Bool) {
        let block = 512
        let frames = UInt32(block)
        guard let clip = va_clip_create(48000, Double(outputRate)) else { return (false, false) }
        defer { va_clip_destroy(clip) }
        guard let chain = va_chain_create(48000, fault == "preview" ? 0 : 12, mode.mode, true) else { return (false, false) }
        defer { va_chain_destroy(chain) }
        guard let capture = va_capture_create(nil, chain, frames) else { return (false, false) }
        defer { va_capture_destroy(capture) }
        guard let bridge = va_bridge_create(48000, 48000, frames, frames) else { return (false, false) }
        defer { va_bridge_destroy(bridge) }
        va_capture_connect(capture, bridge)
        va_capture_preview(capture, clip)
        let initialQueue = va_bridge_stats(bridge).queued
        var loopback = [Float](repeating: 1, count: block * 2)
        var isolated = true
        func checkSink() {
            va_bridge_read(bridge, &loopback, frames)
            if va_bridge_stats(bridge).queued != initialQueue || loopback.contains(where: { $0 != 0 }) {
                isolated = false
            }
        }

        var input = Fixtures.tone(240000, frequency: 937)
        input[0] = 0.075
        input[239999] = -0.08
        var stereo = [Float](repeating: 1, count: block * 2)
        for base in stride(from: 0, to: input.count, by: block) {
            var samples = Array(input[base..<min(input.count, base + block)])
            va_capture_process(capture, &samples, UInt32(samples.count))
            if fault == "isolation" { va_bridge_write(bridge, samples, UInt32(samples.count)) }
            checkSink()
        }
        va_clip_play(clip, &stereo, frames)
        guard stereo.allSatisfy({ $0 == 0 }), va_clip_played(clip) == 0,
              va_clip_recorded(clip) == input.count, va_clip_prepare(clip, chain) else { return (false, isolated) }

        let length = 5 * outputRate
        let second = length + outputRate / 2
        let delay = 96
        let padded = input + [Float](repeating: 0, count: delay + 1)
        let wet = mode == .b ? (input + [0]).map { $0 * powf(10, 12.0 / 20) } :
            Array(Fixtures.render(padded, mode, speakers: true).dropFirst(delay))
        let step = Double(input.count) / Double(length)
        input.append(0)
        var aligned = true
        for base in stride(from: 0, to: second + length + block, by: block) {
            va_clip_play(clip, &stereo, frames)
            checkSink()
            for i in 0..<block {
                let position = base + i
                let processed = position >= second
                let frame = processed ? position - second : position
                var expected: Float = 0
                if frame < length {
                    let index = Double(frame) * step
                    let a = Int(index)
                    let take = processed ? wet : input
                    expected = take[a] + Float(index - Double(a)) * (take[a + 1] - take[a])
                }
                if abs(stereo[2*i] - expected) > 1e-6 || stereo[2*i] != stereo[2*i+1] { aligned = false }
            }
        }
        return (aligned && va_clip_played(clip) == second + length, isolated)
    }

    static func settings(_ mode: Processing, inject: Bool) -> Bool {
        let name = "VoicerestSelfCheck." + UUID().uuidString
        guard let store = UserDefaults(suiteName: name) else { return false }
        defer { store.removePersistentDomain(forName: name) }
        let laptop = Settings(mic: "one", output: "built-in", builtIn: true, defaults: store)
        let second = Settings(mic: "two", output: "built-in", builtIn: true, defaults: store)
        let headphones = Settings(mic: "one", output: "wired", builtIn: false, defaults: store)
        guard laptop.boost == 12 && laptop.processing == .d && laptop.speakers && !headphones.speakers else { return false }
        headphones.boost = 20
        laptop.processing = mode
        second.boost = 3
        guard second.processing == .d else { return false }
        let legacy = name + ".legacy"
        defer { store.removePersistentDomain(forName: legacy) }
        store.setPersistentDomain(["microphone": "two", "boost.two": 9, "chain.two": "C", "chain.three": "B",
                                   "speakers.wired": true, "unrelated": "skip"], forName: legacy)
        Settings.migrate(defaults: store, from: legacy)
        let third = Settings(mic: "three", output: "wired", builtIn: false, defaults: store)
        guard third.processing == .b, store.string(forKey: "microphone") == "two", store.object(forKey: "unrelated") == nil,
              headphones.speakers, second.processing == .c, second.boost == 3 else { return false }
        headphones.speakers = false
        Settings.migrate(defaults: store, from: legacy)
        if inject { laptop.boost = 6 }
        return laptop.boost == 18 && headphones.boost == 18 && second.boost == 3 &&
            headphones.processing == mode && !headphones.speakers
    }
}
