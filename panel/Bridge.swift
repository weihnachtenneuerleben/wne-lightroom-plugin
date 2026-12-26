// Bridge.swift
// Austausch mit dem Plugin über kleine Textdateien (Gegenstück: Panel.lua).
//   stand.txt    Plugin -> Leiste: Zeilen "name=wert", letzte Zeile END
//                (story=Anzahl|Name je Story, davor group=Bereich)
//   befehl.txt   Leiste -> Plugin: Kennung, Befehl, evtl. Angabe (Story, Name, Schalter), END
//   leiste.txt   Leiste -> Plugin: Lebenszeichen (zählt hoch)
import Foundation

struct Story: Equatable, Identifiable {
    let name: String
    /// so viele der ausgewählten Fotos gehören dazu
    let count: Int
    var group = ""
    var id: String { name }
}

struct PanelState: Equatable {
    var icon = "wait"
    var head = "Verbinde mit Lightroom …"
    var sub = ""
    var change = 0
    /// unbearbeitete Fotos, die „farbe“ bekommen können
    var fresh = 0
    var presetIcon = "wait"
    var presetText = "Prüfe Presets …"
    var stories: [Story] = []
    var storyNote = ""
    /// keine eigene Liste: die mitgelieferten, erfundenen Stories
    var examples = false
    /// ausgewählte Fotos, und davon ohne Story
    var total = 0
    var noStory = 0
    /// Fortschritt eines laufenden Exports, sonst leer
    var export = ""
    // Ansicht „Presets“
    var presetHead = ""
    var presetSub = ""
    var presetNote = ""
    /// so viele Presets fehlen oder sind veraltet
    var pending = 0
    var nameMissing = false
    var firstName = ""
    var lastName = ""
    var fileName = ""
    var source = ""
    var version = ""
    var pluginNote = ""
    /// Beschriftung des Knopfs zum Plugin-Update, leer = keiner
    var pluginAction = ""
    var startCheck = true
    var panelAtStart = false
    /// Preset hinter dem Export-Knopf und alle wählbaren, als „Ordner/Name“
    var exportPreset = ""
    var exportPresets: [String] = []
    /// ändert sich, wenn im Menü „Einstellungen“ gewählt wurde
    var page = ""
    var busy = false
    var hidden = false

    /// nil, wenn die Datei gerade erst halb geschrieben ist
    init?(text: String) {
        var lines = text.components(separatedBy: "\n")
        while lines.last == "" { lines.removeLast() }
        guard lines.last == "END" else { return nil }
        var group = ""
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
            case "total": total = Int(value) ?? 0
            case "noStory": noStory = Int(value) ?? 0
            case "storyNote": storyNote = value
            case "examples": examples = value == "1"
            case "export": export = value
            case "presetHead": presetHead = value
            case "presetSub": presetSub = value
            case "presetNote": presetNote = value
            case "pending": pending = Int(value) ?? 0
            case "nameMissing": nameMissing = value == "1"
            case "firstName": firstName = value
            case "lastName": lastName = value
            case "fileName": fileName = value
            case "source": source = value
            case "version": version = value
            case "pluginNote": pluginNote = value
            case "pluginAction": pluginAction = value
            case "startCheck": startCheck = value == "1"
            case "panelAtStart": panelAtStart = value == "1"
            case "exportPreset": exportPreset = value
            case "preset": exportPresets.append(value)
            case "page": page = value
            case "group": group = value
            case "story":
                guard let bar = value.firstIndex(of: "|"), let n = Int(value[..<bar]) else { continue }
                stories.append(Story(name: String(value[value.index(after: bar)...]), count: n, group: group))
            case "busy": busy = value == "1"
            case "hidden": hidden = value == "1"
            default: break
            }
        }
    }
    init() {}
}

enum Command: String { case apply, look, story, export, preview, install, refresh, update, set, close }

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
    func send(_ command: Command, _ argument: String? = nil) -> Bool {
        write("befehl.txt", "\(UUID().uuidString)\n\(command.rawValue)\n\(argument.map { $0 + "\n" } ?? "")END\n")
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
