import AudioToolbox

func requireAudio(_ status: OSStatus, _ operation: String) throws {
    if status != noErr { throw AudioFault("\(operation) failed (\(status)).") }
}

final class HAL {
    static let capacity: UInt32 = 4096
    let unit: AudioUnit
    private var running = false
    private var initialized = false

    init(device: Device, input: Bool, channels: UInt32 = 1) throws {
        var spec = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var instance: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &spec) else { throw AudioFault("AUHAL is unavailable.") }
        try requireAudio(AudioComponentInstanceNew(component, &instance), "Create AUHAL")
        guard let instance else { throw AudioFault("No audio unit.") }
        unit = instance
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(input ? 1 : 0))
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(input ? 0 : 1))
        try set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device.id)
        try set(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, Self.capacity)
        let format = AudioStreamBasicDescription(mSampleRate: device.rate, mFormatID: kAudioFormatLinearPCM,
                 mFormatFlags: kAudioFormatFlagsNativeFloatPacked, mBytesPerPacket: channels * 4, mFramesPerPacket: 1,
                 mBytesPerFrame: channels * 4, mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        try set(kAudioUnitProperty_StreamFormat, input ? kAudioUnitScope_Output : kAudioUnitScope_Input, input ? 1 : 0, format)
        if input && device.inputs > 1 && channels == 1 {
            try set(kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Output, 1, Int32(0))
        }
    }

    private func set<T>(_ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: UInt32, _ value: T) throws {
        try withUnsafePointer(to: value) {
            try requireAudio(AudioUnitSetProperty(unit, property, scope, element, $0, UInt32(MemoryLayout<T>.size)),
                             "Set audio property \(property) on bus \(element)")
        }
    }

    func start(input: Bool, callback: AURenderCallback, context: OpaquePointer) throws {
        let handler = AURenderCallbackStruct(inputProc: callback, inputProcRefCon: UnsafeMutableRawPointer(context))
        try set(input ? kAudioOutputUnitProperty_SetInputCallback : kAudioUnitProperty_SetRenderCallback,
                input ? kAudioUnitScope_Global : kAudioUnitScope_Input, 0, handler)
        try requireAudio(AudioUnitInitialize(unit), "Initialize audio")
        initialized = true
        try requireAudio(AudioOutputUnitStart(unit), "Start audio")
        running = true
    }

    func stop() {
        if running { AudioOutputUnitStop(unit); running = false }
        if initialized { AudioUnitUninitialize(unit); initialized = false }
    }

    deinit {
        stop()
        AudioComponentInstanceDispose(unit)
    }
}
