import Foundation
import VoiceAudioRT

public final class Feed {
    private let capture: Capture
    private let sink: BlackHoleSink
    public var source: Device { capture.source }
    public var output: Device { sink.output }
    public var chain: Chain { capture.chain }
    public func peaks() -> (Float, Float) { capture.peaks() }
    private var lastFrames: UInt64 = 0
    private var lastActivity = ProcessInfo.processInfo.systemUptime

    public init(uid: String, boost: Float, processing: Processing) throws {
        guard let source = Device.all.first(where: { $0.uid == uid && $0.microphone }) else {
            throw AudioFault("Microphone unavailable. Select a physical mic.")
        }
        sink = try BlackHoleSink(inputRate: source.rate, inputFrames: source.frames)
        capture = try Capture(uid: uid, boost: boost, processing: processing)
        guard source.available && source.rate == capture.source.rate else { throw AudioFault("Mic changed. Try again.") }
        va_capture_connect(capture.context, sink.bridge.handle)
    }

    public func start() throws {
        try sink.start()
        do { try capture.start() }
        catch { sink.stop(); throw error }
        lastActivity = ProcessInfo.processInfo.systemUptime
    }

    public func check() throws -> Bool {
        guard capture.source.available && sink.output.available else { throw AudioFault("Audio route changed. Check devices and start again.") }
        guard capture.error == 0 else { throw AudioFault("Mic failed (\(capture.error)). Check access and try again.") }
        let stats = sink.bridge.stats
        guard stats.underruns == 0 && stats.overruns == 0 else { throw AudioFault("Audio dropped out. Start again.") }
        let now = ProcessInfo.processInfo.systemUptime
        if stats.frames != lastFrames {
            lastFrames = stats.frames
            lastActivity = now
        }
        if now - lastActivity > 2 { throw AudioFault("No audio callbacks. Check microphone access and restart.") }
        return stats.ready
    }

    public func stop() {
        sink.stop()
        capture.stop()
    }

    deinit { stop() }
}
