import AppKit
import Carbon

/// Gespeichertes Tastenkürzel (Carbon-Modifier, Tastencode, Anzeige).
struct HotKeySetting: Codable, Equatable {
    var keyCode: Int
    var modifiers: Int
    var label: String

    static let f2 = HotKeySetting(keyCode: kVK_F2, modifiers: 0, label: "F2")
    static let optionA = HotKeySetting(keyCode: kVK_ANSI_A, modifiers: optionKey, label: "⌥A")
    static let shiftF2 = HotKeySetting(keyCode: kVK_F2, modifiers: shiftKey, label: "⇧F2")
    static let controlF2 = HotKeySetting(keyCode: kVK_F2, modifiers: controlKey, label: "⌃F2")

    /// Aus einem Tastendruck; nil, wenn die Kombination als globales Kürzel ungeeignet ist.
    static func from(event: NSEvent) -> HotKeySetting? {
        let code = Int(event.keyCode)
        var mods = 0
        var prefix = ""
        if event.modifierFlags.contains(.control) { mods |= controlKey; prefix += "⌃" }
        if event.modifierFlags.contains(.option) { mods |= optionKey; prefix += "⌥" }
        if event.modifierFlags.contains(.shift) { mods |= shiftKey; prefix += "⇧" }
        if event.modifierFlags.contains(.command) { mods |= cmdKey; prefix += "⌘" }
        guard let name = keyName(code: code, event: event) else { return nil }
        let isFunctionKey = functionKeys[code] != nil
        if !isFunctionKey && mods == 0 { return nil } // Buchstaben/Ziffern nur mit Modifier
        return HotKeySetting(keyCode: code, modifiers: mods, label: prefix + name)
    }

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let specialKeys: [Int: String] = [
        kVK_Space: "Leertaste", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_ForwardDelete: "⌦",
    ]

    private static func keyName(code: Int, event: NSEvent) -> String? {
        if let f = functionKeys[code] { return f }
        if let s = specialKeys[code] { return s }
        let modifierCodes = [kVK_Shift, kVK_RightShift, kVK_Control, kVK_RightControl, kVK_Option, kVK_RightOption, kVK_Command, kVK_RightCommand, kVK_CapsLock, kVK_Function]
        if modifierCodes.contains(code) { return nil }
        guard let chars = event.charactersIgnoringModifiers, let first = chars.unicodeScalars.first, first.value >= 32 else { return nil }
        return String(chars.prefix(1)).uppercased()
    }
}

/// Klickbares Feld: Klick → „Taste drücken…“, nächste Kombination wird gespeichert. Esc = abbrechen, ⌫ = löschen.
final class HotKeyRecorder: NSButton {
    var setting: HotKeySetting? { didSet { updateTitle() } }
    var onChange: ((HotKeySetting?) -> Void)?
    private var recording = false

    init(setting: HotKeySetting?) {
        self.setting = setting
        super.init(frame: CGRect(x: 0, y: 0, width: 150, height: 24))
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(startRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    override var acceptsFirstResponder: Bool { true }

    private func updateTitle() {
        title = recording ? "Taste drücken… (Esc)" : (setting?.label ?? "– aus –")
    }

    @objc private func startRecording() {
        recording = true
        updateTitle()
        window?.makeFirstResponder(self)
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        updateTitle()
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        handle(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        handle(event)
    }

    private func handle(_ event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Escape:
            break
        case kVK_Delete, kVK_ForwardDelete:
            setting = nil
            onChange?(nil)
        default:
            guard let new = HotKeySetting.from(event: event) else { NSSound.beep(); return }
            setting = new
            onChange?(new)
        }
        recording = false
        updateTitle()
        window?.makeFirstResponder(nil)
    }
}
