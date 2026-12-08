import Carbon.HIToolbox
import Foundation

/// A system-wide keyboard shortcut. Uses the Carbon hot-key API, which needs no special permissions.
final class GlobalHotKey {

    var onPress: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    /// Registers the shortcut. Returns false if it could not be registered (for example, it is taken).
    @discardableResult
    func register(keyCode: Int, modifiers: Int) -> Bool {
        unregister()

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData = userData else { return noErr }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { hotKey.onPress?() }
                return noErr
            },
            1,
            &eventType,
            context,
            &handlerRef)
        guard installStatus == noErr else {
            Log.app.error("InstallEventHandler failed with status \(installStatus)")
            return false
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x43444B31), id: 1)   // 'CDK1'
        let registerStatus = RegisterEventHotKey(UInt32(keyCode),
                                                 UInt32(modifiers),
                                                 hotKeyID,
                                                 GetApplicationEventTarget(),
                                                 0,
                                                 &hotKeyRef)
        guard registerStatus == noErr else {
            Log.app.error("RegisterEventHotKey failed with status \(registerStatus)")
            unregister()
            return false
        }
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = handlerRef {
            RemoveEventHandler(ref)
            handlerRef = nil
        }
    }

    deinit {
        unregister()
    }
}
