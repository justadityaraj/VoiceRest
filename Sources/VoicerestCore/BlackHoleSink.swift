import CoreAudio
import VoiceAudioRT

public final class BlackHoleSink {
    public static var device: Device? {
        Device.all.first {
            $0.transport == kAudioDeviceTransportTypeVirtual && $0.name == "BlackHole 2ch" &&
                $0.outputs == 2 && $0.inputs == 2
        }
    }

    public static func reader() throws -> Capture {
        guard let device else { throw AudioFault("BlackHole 2ch input is unavailable.") }
        return try Capture(device: device, boost: 0, processing: .b)
    }

    public let output: Device
    public let bridge: ClockBridge
    private let hal: HAL

    public init(inputRate: Double, inputFrames: Int) throws {
        guard let device = Self.device else {
            throw AudioFault("BlackHole 2ch unavailable. Check installation and restart your Mac.")
        }
        guard let bridge = ClockBridge(inputRate: inputRate, outputRate: device.rate,
                                       inputFrames: inputFrames, outputFrames: device.frames) else {
            throw AudioFault("Unsupported audio rate or buffer size.")
        }
        output = device
        self.bridge = bridge
        hal = try HAL(device: device, input: false, channels: 2)
    }

    public func start() throws {
        try hal.start(input: false, callback: va_output_callback(), context: bridge.handle)
    }

    public func stop() {
        bridge.mute()
        hal.stop()
    }

    deinit { stop() }
}
