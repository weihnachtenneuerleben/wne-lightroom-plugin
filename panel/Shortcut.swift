// Shortcut.swift
// Tastenkürzel zum Ein- und Ausblenden. RegisterEventHotKey braucht keine
// Freigabe für Bedienungshilfen; angemeldet ist es nur, solange Lightroom vorne
// ist, damit es in anderen Programmen nichts wegnimmt.
import AppKit
import Carbon.HIToolbox

struct Shortcut: Equatable {
    var code: UInt16
    var flags: NSEvent.ModifierFlags
    /// Beschriftung der Taste auf dieser Tastatur
    var key: String

    static let standard = Shortcut(code: 13, flags: .control, key: "W")
    static let used: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    var text: String {
        (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }

    /// vergeben: in Lightroom (z. B. Foto zusammenfügen, Punktfarbe) und in macOS (Vollbild, Sperren)
    static let taken: Set<String> = ["⌃H", "⌃⇧H", "⌃M", "⌃⇧M", "⌃⌥P", "⌃⌘G", "⌃⌘M", "⌃⌘R", "⌃⌘V", "⌃⌘F", "⌃⌘Q"]

    enum Input: Equatable { case use(Shortcut), remove, cancel, refuse(String) }

    /// gedrückte Tasten beim Auswählen
    static func input(code: UInt16, flags: NSEvent.ModifierFlags, key: String) -> Input {
        let flags = flags.intersection(used)
        if code == UInt16(kVK_Escape) { return .cancel }
        if flags.isEmpty && (code == UInt16(kVK_Delete) || code == UInt16(kVK_ForwardDelete)) { return .remove }
        let key = key.uppercased()
        guard key.count == 1, let c = key.unicodeScalars.first, CharacterSet.alphanumerics.union(.punctuationCharacters).union(.symbols).contains(c) else {
            return .refuse("Bitte mit Buchstabe, Ziffer oder Zeichen")
        }
        // Lightroom selbst nutzt Control kaum, alles andere ist dort fast überall belegt
        guard flags.contains(.control) else { return .refuse("Bitte mit Control (⌃), sonst stört es Lightroom") }
        let s = Shortcut(code: code, flags: flags, key: key)
        // ⌃⌘ und Ziffer klappt in Lightroom Bedienfelder auf
        if taken.contains(s.text) || flags == [.control, .command] && c.properties.numericType != nil { return .refuse("\(s.text) ist schon vergeben") }
        return .use(s)
    }

    // gespeichert als „Taste|Zusatztasten|Beschriftung“, leer = kein Kürzel
    var stored: String { "\(code)|\(flags.rawValue)|\(key)" }
    static func load(_ text: String?) -> Shortcut? {
        guard let text else { return standard }
        let p = text.split(separator: "|", maxSplits: 2).map(String.init)
        guard p.count == 3, let code = UInt16(p[0]), let raw = UInt(p[1]) else { return nil }
        return Shortcut(code: code, flags: NSEvent.ModifierFlags(rawValue: raw), key: p[2])
    }
}

final class HotKey {
    var action: () -> Void = {}
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private(set) var current: Shortcut?

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<HotKey>.fromOpaque(me!).takeUnretainedValue().action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// anmelden, wechseln oder mit nil abmelden
    func set(_ shortcut: Shortcut?) {
        guard shortcut != current else { return }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        current = shortcut
        guard let s = shortcut else { return }
        var mods = 0
        if s.flags.contains(.control) { mods |= controlKey }
        if s.flags.contains(.option) { mods |= optionKey }
        if s.flags.contains(.shift) { mods |= shiftKey }
        if s.flags.contains(.command) { mods |= cmdKey }
        RegisterEventHotKey(UInt32(s.code), UInt32(mods), EventHotKeyID(signature: 0x574E_4531, id: 1), GetApplicationEventTarget(), 0, &ref)
    }
}
