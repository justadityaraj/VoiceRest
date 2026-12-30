import Foundation
import VoiceAudioRT

package final class TestTone {
    package let clock: Device
    package let sink: BlackHoleSink
    private let chain: Chain
    private let hal: HAL
    private let context: OpaquePointer

    package init(rate: Double) throws {
        guard let clock = Device.all.first(where: { $0.builtIn && $0.outputs == 2 }),
              let chain = Chain(rate: rate, boost: 12, processing: .b) else {
            throw AudioFault("Generated test needs a built-in stereo output clock.")
        }
        self.clock = clock
        self.chain = chain
        let block = Int(ceil(Double(clock.frames) * rate / clock.rate))
        sink = try BlackHoleSink(inputRate: rate, inputFrames: block)
        hal = try HAL(device: clock, input: false, channels: 2)
        guard let context = va_tone_create(chain.handle, sink.bridge.handle, rate, clock.rate) else {
            throw AudioFault("Could not create test tone.")
        }
        self.context = context
    }

    package var minQueue: UInt32 { va_tone_min_queue(context) }
    package var maxQueue: UInt32 { va_tone_max_queue(context) }

    package func starve() { va_tone_starve(context) }

    package func start() throws {
        try sink.start()
        do { try hal.start(input: false, callback: va_tone_callback(), context: context) }
        catch { sink.stop(); throw error }
    }

    package func stop() {
        hal.stop()
        sink.stop()
    }

    deinit {
        stop()
        va_tone_destroy(context)
    }
}
