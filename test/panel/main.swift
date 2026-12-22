// Prüft den Austausch (Bridge.swift) und zeichnet die Leiste in Bilder:
//   sh test/panel_test.sh [Ordner für die Bilder]
import AppKit
import SwiftUI

var count = 0
func check(_ ok: Bool, _ what: String) {
    count += 1
    if !ok { print("FEHLER: \(what)"); exit(1) }
}

let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func file(_ n: String) -> String? { try? String(contentsOf: dir.appendingPathComponent(n), encoding: .utf8) }

let text = "icon=warn\nhead=9 Fotos brauchen Rauschreduzierung\nsub=24 Fotos ausgewählt, a=b\nchange=9\npresetIcon=ok\npresetText=Presets aktuell\nbusy=\nhidden=1\nEND\n"
let state = PanelState(text: text)!
check(state.change == 9 && state.sub == "24 Fotos ausgewählt, a=b" && !state.busy && state.hidden, "Stand gelesen")
check(PanelState(text: String(text.dropLast(5))) == nil, "halber Stand wird verworfen")
let bridge = Bridge(folder: dir)
check(bridge.read() == nil, "ohne Datei kein Stand")
bridge.send(.apply)
let parts = file("befehl.txt")!.components(separatedBy: "\n")
check(parts.count == 4 && parts[0].count == 36 && parts[1] == "apply" && parts[2] == "END" && parts[3] == "", "Befehl")
bridge.alive()
let first = file("leiste.txt")
bridge.alive()
check(first != nil && first != file("leiste.txt"), "Lebenszeichen ändert sich")
let model = PanelModel()
model.state = state
check(model.canApply, "Anpassen möglich")
model.stale = true
check(!model.canApply, "ohne Verbindung gesperrt")
try? FileManager.default.removeItem(at: dir)

if CommandLine.arguments.count > 1 {
    func draw(_ name: String, _ t: String, stale: Bool = false) {
        let m = PanelModel()
        m.state = PanelState(text: t)!
        m.stale = stale
        let v = NSHostingView(rootView: PanelView(model: m))
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = v
        v.layoutSubtreeIfNeeded()
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
    }
    draw("1-anpassen", text)
    draw("2-passt", "icon=ok\nhead=Rauschreduzierung passt\nsub=24 Fotos ausgewählt\nchange=0\npresetIcon=warn\npresetText=2 Presets veraltet oder fehlen\nEND")
    draw("3-lang", "icon=warn\nhead=1284 Fotos brauchen Rauschreduzierung\nsub=2855 Fotos ausgewählt, 812 übersprungen (700 kein Raw, 112 ohne passende Regel)\nchange=1284\npresetIcon=error\npresetText=Kein Preset-Paket\nEND")
    draw("4-stumm", text, stale: true)
}
print("OK, \(count) Tests")
