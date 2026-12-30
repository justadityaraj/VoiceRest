import Foundation
import VoiceAudioRT

public final class PreviewSession {
    private let capture: Capture
    private let output: Device
    private let clip: OpaquePointer
    private var player: HAL?
    private var drainUntil: TimeInterval?
    private var deadline: TimeInterval = 0

    public init(uid: String, boost: Float, processing: Processing, speakers: Bool = false, output: Device) throws {
        guard output.canPreview else { throw AudioFault("Preview needs physical stereo speakers or headphones.") }
        self.output = output
        capture = try Capture(uid: uid, boost: boost, processing: processing, speakers: speakers)
        guard let clip = va_clip_create(capture.source.rate, output.rate) else {
            throw AudioFault("Could not allocate the preview.")
        }
        self.clip = clip
        va_capture_preview(capture.context, clip)
    }

    public func start() throws {
        try capture.start()
        deadline = ProcessInfo.processInfo.systemUptime + 7
    }

    public enum Phase {
        case recording(Int)
        case original(Int)
        case gap
        case processed(Int)
        case done
    }

    public func step() throws -> Phase {
        guard output.available, Device.output?.uid == output.uid, capture.source.available else {
            throw AudioFault("Audio route changed. Preview discarded.")
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now < deadline, capture.error == 0 else { throw AudioFault("Preview interrupted. Check devices and access.") }
        let recorded = Int(va_clip_recorded(clip))
        let rate = capture.source.rate
        if recorded < Int(rate * 5) { return .recording(5 - Int(Double(recorded) / rate)) }
        if player == nil {
            capture.stop()
            guard va_clip_prepare(clip, capture.chain.handle) else { throw AudioFault("Incomplete preview.") }
            let playback = try HAL(device: output, input: false, channels: 2)
            try playback.start(input: false, callback: va_preview_callback(), context: clip)
            player = playback
            deadline = now + 13
        }
        let played = Int(va_clip_played(clip))
        let length = Int(5 * output.rate)
        let second = length + Int(0.5 * output.rate)
        if played < length { return .original(5 - Int(Double(played) / output.rate)) }
        if played < second { return .gap }
        if played < second + length { return .processed(5 - Int(Double(played - second) / output.rate)) }
        if let drainUntil, now >= drainUntil { return .done }
        if drainUntil == nil { drainUntil = now + 2 * Double(output.frames) / output.rate }
        return .processed(0)
    }

    deinit {
        capture.stop()
        player?.stop()
        va_clip_destroy(clip)
    }
}
