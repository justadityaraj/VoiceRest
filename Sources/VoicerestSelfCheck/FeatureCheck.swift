import Foundation
import VoicerestCore
import VoiceAudioRT

enum FeatureCheck {
    static func preview(outputRate: Int, inject: Bool) -> Bool {
        guard let clip = va_clip_create(48000, Double(outputRate)) else { return false }
        defer { va_clip_destroy(clip) }
        let frames = 512
        let samples = [Float](repeating: 0.125, count: frames)
        var stereo = [Float](repeating: 1, count: frames * 2)
        va_clip_append(clip, samples, UInt32(frames))
        va_clip_play(clip, &stereo, UInt32(frames))
        guard stereo.allSatisfy({ $0 == 0 }) && va_clip_played(clip) == 0 else { return false }
        for _ in 0...240000 / frames { va_clip_append(clip, samples, UInt32(frames)) }
        guard va_clip_recorded(clip) == 240000 else { return false }
        for base in stride(from: 0, to: 5 * outputRate, by: frames) {
            va_clip_play(clip, &stereo, UInt32(frames))
            for i in 0..<frames {
                let expected: Float = base + i < 5 * outputRate ? 0.125 : 0
                guard stereo[2*i] == expected && stereo[2*i+1] == expected else { return false }
            }
        }
        va_clip_play(clip, &stereo, UInt32(frames))
        if inject { stereo[0] = 0.125 }
        return va_clip_played(clip) == 5 * outputRate && stereo.allSatisfy { $0 == 0 }
    }

    static func settings(_ mode: Processing, inject: Bool) -> Bool {
        let name = "VoicerestSelfCheck." + UUID().uuidString
        guard let store = UserDefaults(suiteName: name) else { return false }
        defer { store.removePersistentDomain(forName: name) }
        let laptop = Settings(mic: "one", output: "built-in", builtIn: true, defaults: store)
        let second = Settings(mic: "two", output: "built-in", builtIn: true, defaults: store)
        let headphones = Settings(mic: "one", output: "wired", builtIn: false, defaults: store)
        guard laptop.boost == 12 && laptop.processing == .b && laptop.speakers && !headphones.speakers else { return false }
        headphones.boost = 20
        laptop.processing = mode
        second.boost = 3
        let legacy = name + ".legacy"
        defer { store.removePersistentDomain(forName: legacy) }
        store.setPersistentDomain(["microphone": "two", "boost.two": 9, "chain.two": "C",
                                   "speakers.wired": true, "unrelated": "skip"], forName: legacy)
        Settings.migrate(defaults: store, from: legacy)
        guard store.string(forKey: "microphone") == "two", store.object(forKey: "unrelated") == nil,
              headphones.speakers, second.processing == .c, second.boost == 3 else { return false }
        headphones.speakers = false
        Settings.migrate(defaults: store, from: legacy)
        if inject { laptop.boost = 6 }
        return laptop.boost == 18 && headphones.boost == 18 && second.boost == 3 &&
            headphones.processing == mode && !headphones.speakers
    }
}
