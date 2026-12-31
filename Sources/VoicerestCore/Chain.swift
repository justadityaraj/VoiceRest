import VoiceAudioRT

public enum Processing: String, CaseIterable {
    case b = "B"
    case c = "C"
    case d = "D"

    package var mode: VAProcessing {
        switch self {
        case .b: VAChainB
        case .c: VAChainC
        case .d: VAChainD
        }
    }
}

public final class Chain {
    let handle: OpaquePointer

    public init?(rate: Double, boost: Float, processing: Processing, speakers: Bool = false) {
        guard let handle = va_chain_create(rate, boost, processing.mode, speakers) else { return nil }
        self.handle = handle
    }

    deinit { va_chain_destroy(handle) }

    public func set(boost: Float, processing: Processing, speakers: Bool = false) {
        va_chain_set(handle, boost, processing.mode, speakers)
    }

    public func process(_ input: UnsafePointer<Float>, into output: UnsafeMutablePointer<Float>, count: Int) {
        va_chain_process(handle, input, output, UInt32(count))
    }
}
