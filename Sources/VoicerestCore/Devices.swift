import CoreAudio
import Foundation

public struct AudioFault: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

private func read<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector,
                     _ initial: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    let result = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
    }
    return result == noErr ? value : nil
}

private func text(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
    let result = read(id, selector, Optional<Unmanaged<CFString>>.none)
    return result.flatMap { $0?.takeRetainedValue() as String? }
}

private func channels(_ id: AudioDeviceID, _ scope: AudioObjectPropertyScope) -> Int {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                             mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { storage.deallocate() }
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, storage) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(storage.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
}

public struct Device {
    let id: AudioDeviceID
    public let name, uid: String
    public let rate: Double
    public let frames, inputs, outputs: Int
    let transport: UInt32

    public var builtIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    private var physicalAudio: Bool {
        let physical = [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB,
                        kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
                        kAudioDeviceTransportTypeThunderbolt]
        let identity = (name + " " + uid).lowercased()
        let blocked = ["voicerest", "blackhole", "loopback", "soundflower", "virtual"]
        return physical.contains(transport) && !blocked.contains(where: identity.contains)
    }

    public var microphone: Bool { inputs > 0 && physicalAudio }
    public var canPreview: Bool { outputs == 2 && physicalAudio }

    init?(_ id: AudioDeviceID) {
        guard let uid = text(id, kAudioDevicePropertyDeviceUID),
              let name = text(id, kAudioObjectPropertyName),
              let rate = read(id, kAudioDevicePropertyNominalSampleRate, Double(0)), rate > 0,
              let transport = read(id, kAudioDevicePropertyTransportType, UInt32(0)),
              read(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) == 1 else { return nil }
        self.id = id
        self.uid = uid
        self.name = name
        self.rate = rate
        self.transport = transport
        frames = Int(read(id, kAudioDevicePropertyBufferFrameSize, UInt32(0)) ?? 0)
        inputs = channels(id, kAudioDevicePropertyScopeInput)
        outputs = channels(id, kAudioDevicePropertyScopeOutput)
    }

    public static var all: [Device] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap(Device.init)
    }

    public static var builtInMic: Device? { all.first { $0.builtIn && $0.microphone } }

    public static var output: Device? {
        read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0))
            .flatMap(Device.init)
    }

    public var available: Bool {
        guard let now = Device(id) else { return false }
        return uid == now.uid && rate == now.rate && inputs == now.inputs && outputs == now.outputs
    }
}
