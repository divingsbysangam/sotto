import AppKit
import Carbon.HIToolbox
import HotKey

/// Carbon retains the physical event time even if microphone setup holds the main run loop.
/// HotKey's no-argument callbacks lose that time, which can turn a quick first tap into a hold.
final class TimedRecordingHotKey {
    private static let signature: OSType = 0x53545243 // STRC
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let onDown: (Date) -> Void
    private let onUp: (Date) -> Void

    init?(key: Key, modifiers: NSEvent.ModifierFlags, onDown: @escaping (Date) -> Void, onUp: @escaping (Date) -> Void) {
        self.onDown = onDown
        self.onUp = onUp
        let combo = KeyCombo(key: key, modifiers: modifiers)
        var registered: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: Self.signature, id: 1)
        guard RegisterEventHotKey(combo.carbonKeyCode, combo.carbonModifiers, identifier,
                                  GetEventDispatcherTarget(), 0, &registered) == noErr,
              let registered else { return nil }
        hotKey = registered

        var installed: EventHandlerRef?
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let status = InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            return Unmanaged<TimedRecordingHotKey>.fromOpaque(userData).takeUnretainedValue().handle(event)
        }, specs.count, &specs, Unmanaged.passUnretained(self).toOpaque(), &installed)
        guard status == noErr, let installed else {
            UnregisterEventHotKey(registered)
            hotKey = nil
            return nil
        }
        handler = installed
    }

    deinit {
        if let handler { RemoveEventHandler(handler) }
        if let hotKey { UnregisterEventHotKey(hotKey) }
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var identifier = EventHotKeyID()
        let result = GetEventParameter(event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
        guard result == noErr, identifier.signature == Self.signature, identifier.id == 1 else {
            return OSStatus(eventNotHandledErr)
        }
        let occurredAt = InputEventTime.date(eventUptime: GetEventTime(event),
                                             currentUptime: GetCurrentEventTime())
        switch GetEventKind(event) {
        case UInt32(kEventHotKeyPressed): onDown(occurredAt)
        case UInt32(kEventHotKeyReleased): onUp(occurredAt)
        default: return OSStatus(eventNotHandledErr)
        }
        return noErr
    }
}

enum InputEventTime {
    /// Convert the system's monotonic input timestamp before dispatching work on the main thread.
    static func date(eventUptime: TimeInterval,
                     now: Date = Date(), currentUptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Date {
        now.addingTimeInterval(eventUptime - currentUptime)
    }
}
