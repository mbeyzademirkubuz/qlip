import Carbon
import Foundation

// Carbon RegisterEventHotKey ile sistem genelinde kisayol.
// Erisilebilirlik izni gerektirmez.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private struct Registration {
        let shortcut: Shortcut
        let action: () -> Void
    }

    private var registrations: [UInt32: Registration] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerInstalled = false
    private(set) var isSuspended = false

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            DispatchQueue.main.async { HotKeyCenter.shared.registrations[id]?.action() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Kisayolu kaydeder. Baska bir uygulama ayni kisayolu aldiysa false doner.
    @discardableResult
    func register(id: UInt32, shortcut: Shortcut?, action: @escaping () -> Void) -> Bool {
        unregister(id: id)
        guard let shortcut else { return true }
        installHandler()
        registrations[id] = Registration(shortcut: shortcut, action: action)
        if isSuspended { return true }
        return activate(id: id)
    }

    func unregister(id: UInt32) {
        deactivate(id: id)
        registrations.removeValue(forKey: id)
    }

    /// Kisayol kaydedicisi acikken mevcut kisayollarin tusu yutmamasi icin.
    func suspend() {
        isSuspended = true
        for id in refs.keys { deactivate(id: id) }
    }

    func resume() {
        isSuspended = false
        for id in registrations.keys { _ = activate(id: id) }
    }

    private func activate(id: UInt32) -> Bool {
        guard let reg = registrations[id] else { return false }
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x514C_4950), id: id) // 'QLIP'
        let status = RegisterEventHotKey(reg.shortcut.keyCode, reg.shortcut.modifiers, hkID,
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs[id] = ref
            return true
        }
        return false
    }

    private func deactivate(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
    }
}
