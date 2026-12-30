import Foundation
import VoiceAudioRT

public final class Feed {
    private let capture: Capture
    private let sink: BlackHoleSink
    public var source: Device { capture.source }
    public var output: Device { sink.output }
    public var chain: Chain { capture.chain }
    public func peaks() -> (Float, Float) { capture.peaks() }
    private var monitor = FeedMonitor()

    public init(uid: String, boost: Float, processing: Processing, speakers: Bool = false) throws {
        guard let source = Device.all.first(where: { $0.uid == uid && $0.microphone }) else {
            throw AudioFault("Microphone unavailable. Select a physical mic.")
        }
        sink = try BlackHoleSink(inputRate: source.rate, inputFrames: source.frames)
        capture = try Capture(uid: uid, boost: boost, processing: processing, speakers: speakers)
        guard source.available && source.rate == capture.source.rate else { throw AudioFault("Mic changed. Try again.") }
        va_capture_connect(capture.context, sink.bridge.handle)
    }

    public func start() throws {
        try sink.start()
        do { try capture.start() }
        catch { sink.stop(); throw error }
        monitor = FeedMonitor()
    }

    public func check() throws -> Bool {
        guard capture.source.available else { throw AudioFault("Microphone disconnected or changed.") }
        guard sink.output.available else { throw AudioFault("BlackHole disconnected or changed.") }
        guard capture.error == 0 else { throw AudioFault("Mic failed (\(capture.error)). Check access and try again.") }
        return try monitor.check(sink.bridge.stats)
    }

    public func stop() {
        sink.stop()
        capture.stop()
    }

    deinit { stop() }
}
