import AppKit
import Carbon

/// Globale Tastenkürzel über Carbon RegisterEventHotKey. Braucht keine Bedienungshilfen-Berechtigung.
final class HotKeyManager {
    enum Action { case region, fullScreen, record }

    struct HotKey {
        let keyCode: UInt32
        let modifiers: UInt32
        let label: String
        let action: Action

        init(_ setting: HotKeySetting, action: Action) {
            keyCode = UInt32(setting.keyCode)
            modifiers = UInt32(setting.modifiers)
            label = setting.label
            self.action = action
        }
    }

    private let onPress: @MainActor (HotKey) -> Void
    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    fileprivate(set) var registered: [HotKey] = []

    init(onPress: @escaping @MainActor (HotKey) -> Void) {
        self.onPress = onPress
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let index = Int(hotKeyID.id) - 1
            MainActor.assumeIsolated {
                if manager.registered.indices.contains(index) { manager.onPress(manager.registered[index]) }
            }
            return noErr
        }, 1, &spec, userData, &handlerRef)
    }

    func unregisterAll() {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        hotKeyRefs.removeAll()
        registered.removeAll()
    }

    /// true = registriert. false = Kürzel ist belegt oder Registrierung fehlgeschlagen.
    @discardableResult
    func register(_ hotKey: HotKey) -> Bool {
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4853_4854), id: UInt32(registered.count + 1)) // "HSHT"
        let status = RegisterEventHotKey(hotKey.keyCode, hotKey.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            NSLog("HasiShot: Hotkey %@ nicht registriert (Status %d)", hotKey.label, status)
            return false
        }
        hotKeyRefs.append(ref)
        registered.append(hotKey)
        NSLog("HasiShot: Hotkey %@ aktiv", hotKey.label)
        return true
    }

    deinit {
        for ref in hotKeyRefs { UnregisterEventHotKey(ref) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
