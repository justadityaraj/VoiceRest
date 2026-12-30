import Foundation
import VoiceAudioRT

enum DetectorCheck {
    static func run() -> Bool {
        var detector = VADetector()
        va_detector_reset(&detector)
        var seed: UInt32 = 91
        for frame in 0..<60 {
            let expected = frame < 10 || frame >= 50 ? VAQuiet : (20..<35).contains(frame) ? VAWhispered : VAVoiced
            let input = (0..<480).map { index -> Float in
                if expected == VAQuiet { return 0 }
                if expected == VAVoiced {
                    return 0.03 * sin(2 * .pi * 125 * Float(frame * 480 + index) / 48000)
                }
                seed = seed &* 1664525 &+ 1013904223
                return 0.02 * (Float(seed) / Float(UInt32.max) - 0.5)
            }
            let decision = va_detect_48k(&detector, input)
            if [10, 20, 35].contains(frame) { continue }
            if decision.activity != expected { return false }
            if !(0...1).contains(decision.confidence) { return false }
            if abs(decision.pitchHz - (expected == VAVoiced ? 125 : 0)) > 2 { return false }
        }
        va_detector_reset(&detector)
        let bad = [Float](repeating: .nan, count: 480)
        return va_detect_48k(&detector, bad).activity == VAQuiet
    }
}
