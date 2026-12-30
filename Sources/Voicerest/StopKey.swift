import Carbon

final class StopKey {
    private var handler: EventHandlerRef?
    private var key: EventHotKeyRef?
    let stop: () -> Void
    var registered: Bool { key != nil }

    init(stop: @escaping () -> Void) {
        self.stop = stop
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        guard InstallEventHandler(target, { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var identity = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &identity)
            guard status == noErr, identity.signature == 0x56415050, identity.id == 1 else {
                return OSStatus(eventNotHandledErr)
            }
            Unmanaged<StopKey>.fromOpaque(context).takeUnretainedValue().stop()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr else { return }
        let id = EventHotKeyID(signature: 0x56415050, id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(cmdKey | optionKey | shiftKey), id, target, 0, &key)
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
