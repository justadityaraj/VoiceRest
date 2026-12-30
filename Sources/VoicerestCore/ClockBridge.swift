import VoiceAudioRT

public final class ClockBridge {
    let handle: OpaquePointer

    public init?(inputRate: Double, outputRate: Double, inputFrames: Int, outputFrames: Int) {
        guard (1...4096).contains(inputFrames), (1...4096).contains(outputFrames),
              let handle = va_bridge_create(inputRate, outputRate, UInt32(inputFrames), UInt32(outputFrames)) else { return nil }
        self.handle = handle
    }

    public var stats: VAStats { va_bridge_stats(handle) }
    public func mute() { va_bridge_mute(handle) }

    public func write(_ samples: UnsafePointer<Float>, frames: Int) {
        va_bridge_write(handle, samples, UInt32(frames))
    }

    public func read(into stereo: UnsafeMutablePointer<Float>, frames: Int) {
        va_bridge_read(handle, stereo, UInt32(frames))
    }

    deinit { va_bridge_destroy(handle) }
}
