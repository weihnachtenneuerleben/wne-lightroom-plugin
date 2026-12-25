// Bridge.swift
// Austausch mit dem Plugin über kleine Textdateien (Gegenstück: Panel.lua).
//   stand.txt    Plugin -> Leiste: Zeilen "name=wert", letzte Zeile END
//   befehl.txt   Leiste -> Plugin: Kennung, Befehl, END
//   leiste.txt   Leiste -> Plugin: Lebenszeichen (zählt hoch)
import Foundation

struct PanelState: Equatable {
    var icon = "wait"
    var head = "Verbinde mit Lightroom …"
    var sub = ""
    var change = 0
    /// unbearbeitete Fotos, die „farbe“ bekommen können
    var fresh = 0
    var presetIcon = "wait"
    var presetText = "Prüfe Presets …"
    var busy = false
    var hidden = false

    /// nil, wenn die Datei gerade erst halb geschrieben ist
    init?(text: String) {
        var lines = text.components(separatedBy: "\n")
        while lines.last == "" { lines.removeLast() }
        guard lines.last == "END" else { return nil }
        for line in lines.dropLast() {
            guard let i = line.firstIndex(of: "=") else { continue }
            let value = String(line[line.index(after: i)...])
            switch line[..<i] {
            case "icon": icon = value
            case "head": head = value
            case "sub": sub = value
            case "change": change = Int(value) ?? 0
            case "fresh": fresh = Int(value) ?? 0
            case "presetIcon": presetIcon = value
            case "presetText": presetText = value
            case "busy": busy = value == "1"
            case "hidden": hidden = value == "1"
            default: break
            }
        }
    }
    init() {}
}

enum Command: String { case apply, look, preview, presets, close }

final class Bridge {
    let folder: URL
    private var beat = 0

    init(folder: URL) { self.folder = folder }

    /// Zuletzt geschriebener Stand und sein Alter in Sekunden
    func read() -> (state: PanelState, age: TimeInterval)? {
        let url = folder.appendingPathComponent("stand.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let state = PanelState(text: text),
              let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        else { return nil }
        return (state, Date().timeIntervalSince(date))
    }

    @discardableResult
    func send(_ command: Command) -> Bool {
        write("befehl.txt", "\(UUID().uuidString)\n\(command.rawValue)\nEND\n")
    }

    func alive() {
        beat += 1
        write("leiste.txt", "\(ProcessInfo.processInfo.processIdentifier)-\(beat)\n")
    }

    @discardableResult
    private func write(_ name: String, _ text: String) -> Bool {
        (try? text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil
    }
}
