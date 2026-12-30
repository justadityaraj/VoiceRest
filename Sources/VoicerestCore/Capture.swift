import VoiceAudioRT

public final class Capture {
    public let source: Device
    public let chain: Chain
    private let hal: HAL
    let context: OpaquePointer

    public convenience init(uid: String, boost: Float, processing: Processing, speakers: Bool = false) throws {
        guard let device = Device.all.first(where: { $0.uid == uid && $0.microphone }) else {
            throw AudioFault("Microphone missing. Select a physical mic.")
        }
        try self.init(device: device, boost: boost, processing: processing, speakers: speakers)
    }

    init(device: Device, boost: Float, processing: Processing, speakers: Bool = false) throws {
        guard let chain = Chain(rate: device.rate, boost: boost, processing: processing, speakers: speakers) else {
            throw AudioFault("Unsupported microphone rate.")
        }
        source = device
        self.chain = chain
        hal = try HAL(device: device, input: true)
        guard let pointer = va_capture_create(hal.unit, chain.handle, HAL.capacity) else {
            throw AudioFault("Could not allocate microphone buffers.")
        }
        context = pointer
    }

    public var frames: UInt64 { va_capture_frames(context) }
    public var error: Int32 { va_capture_error(context) }
    public func peaks() -> (Float, Float) {
        (va_capture_peak(context, false), va_capture_peak(context, true))
    }
    public func start() throws { try hal.start(input: true, callback: va_input_callback(), context: context) }
    public func stop() { hal.stop() }

    deinit {
        stop()
        va_capture_destroy(context)
    }
}
