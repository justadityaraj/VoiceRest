import VoiceAudioRT

public enum Processing: String, CaseIterable {
    case b = "B"
    case c = "C"
}

public final class Chain {
    let handle: OpaquePointer

    public init?(rate: Double, boost: Float, processing: Processing) {
        guard let handle = va_chain_create(rate, boost, processing == .c) else { return nil }
        self.handle = handle
    }

    deinit { va_chain_destroy(handle) }

    public func set(boost: Float, processing: Processing) {
        va_chain_set(handle, boost, processing == .c)
    }

    public func process(_ input: UnsafePointer<Float>, into output: UnsafeMutablePointer<Float>, count: Int) {
        va_chain_process(handle, input, output, UInt32(count))
    }
}
