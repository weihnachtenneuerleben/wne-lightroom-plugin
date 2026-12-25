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

let text = "icon=warn\nhead=9 Fotos brauchen Rauschreduzierung\nsub=24 Fotos ausgewählt, a=b\nchange=9\nfresh=12\npresetIcon=ok\npresetText=Presets aktuell\nbusy=\nhidden=1\nEND\n"
let state = PanelState(text: text)!
check(state.change == 9 && state.fresh == 12 && state.sub == "24 Fotos ausgewählt, a=b" && !state.busy && state.hidden, "Stand gelesen")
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

// Verschieben und Klicken, mit nachgestellten Mausereignissen
_ = NSApplication.shared
model.stale = false
var sent: [Command] = [], toggled = 0, moved = 0
model.send = { sent.append($0) }
model.toggle = { toggled += 1 }
let view = ClickThroughView(rootView: PanelView(model: model))
let panel = FloatingPanel(contentRect: NSRect(origin: NSPoint(x: 300, y: 300), size: view.fittingSize),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.contentView = view
panel.alphaValue = 0
panel.orderFrontRegardless()
func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
settle()
var pointer = NSPoint.zero
panel.mouse = { pointer }
panel.moved = { moved += 1 }
func event(_ type: NSEvent.EventType, _ screen: NSPoint) {
    pointer = screen
    let local = NSPoint(x: screen.x - panel.frame.minX, y: screen.y - panel.frame.minY)
    panel.sendEvent(NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    settle()
}
/// Punkt in der Leiste, von links oben gemessen
func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: panel.frame.minX + x, y: panel.frame.maxY - y) }
func drag(_ from: NSPoint, _ dx: CGFloat, _ dy: CGFloat) {
    event(.leftMouseDown, from)
    event(.leftMouseDragged, NSPoint(x: from.x + dx / 2, y: from.y + dy / 2))
    event(.leftMouseDragged, NSPoint(x: from.x + dx, y: from.y + dy))
    event(.leftMouseUp, NSPoint(x: from.x + dx, y: from.y + dy))
}
let apply = NSPoint(x: 80, y: view.fittingSize.height - 14 - 28 - 21 - 27 - 10 - 14)
event(.leftMouseDown, at(apply.x, apply.y)); event(.leftMouseUp, at(apply.x, apply.y))
check(sent == [.apply], "Klick auf Anpassen: \(sent)")
event(.leftMouseDown, at(80, apply.y + 37)); event(.leftMouseUp, at(80, apply.y + 37))
check(sent == [.apply, .look], "Klick auf farbe: \(sent)")
sent = [.apply]
var origin = panel.frame.origin
drag(at(80, 20), 120, -60)
check(panel.frame.origin == NSPoint(x: origin.x + 120, y: origin.y - 60) && moved == 1, "oben angefasst und verschoben")
origin = panel.frame.origin
drag(at(apply.x, apply.y), -40, 30)
check(panel.frame.origin == NSPoint(x: origin.x - 40, y: origin.y + 30) && moved == 2, "am Knopf verschoben")
check(sent == [.apply], "Verschieben am Knopf löst ihn nicht aus")
event(.leftMouseDown, at(apply.x, apply.y)); event(.leftMouseDragged, at(apply.x + 2, apply.y)); event(.leftMouseUp, at(apply.x + 2, apply.y))
check(sent == [.apply, .apply] && moved == 2, "leichtes Zittern bleibt ein Klick")
event(.leftMouseDown, at(290 - 14 - 34, 20)); event(.leftMouseUp, at(290 - 14 - 34, 20))
check(toggled == 1, "Einklappen")
// feste Höhe: nichts springt oder wird abgeschnitten, egal wie lang die Texte sind
let heights = [("Kurz", ""), ("9 Fotos brauchen Rauschreduzierung", "24 Fotos ausgewählt"),
               ("12845 Fotos brauchen Rauschreduzierung", String(repeating: "viele Fotos übersprungen ", count: 8))].map { head, sub -> CGFloat in
    let m = PanelModel()
    m.state.head = head
    m.state.sub = sub
    m.state.presetText = sub
    return ClickThroughView(rootView: PanelView(model: m)).fittingSize.height
}
check(Set(heights).count == 1, "feste Höhe: \(heights)")
let quiet = PanelModel()
check(quiet.short == "Moment …", "eingeklappt, solange geprüft wird")
quiet.state.icon = "none"
quiet.state.head = "Nichts anzupassen"
check(quiet.short == "Nichts anzupassen", "eingeklappt ohne Arbeit")
panel.orderOut(nil)

// Größe ändern: die Kante am Bildschirmrand bleibt stehen
let area = NSRect(x: 0, y: 0, width: 1500, height: 900)
let little = NSSize(width: 130, height: 40), large = NSSize(width: 290, height: 230)
for (x, y) in [(10.0, 850.0), (1360, 850), (1360, 10), (10, 10), (685, 850)] {
    let small = NSRect(origin: NSPoint(x: x, y: y), size: little)
    let a = Anchor(frame: small, in: area)
    let big = a.resize(small, to: large)
    check(area.contains(big), "ausgeklappt im Bild bei \(x), \(y)")
    check(a.resize(big, to: little) == small, "eingeklappt wieder an derselben Stelle bei \(x), \(y)")
}

if CommandLine.arguments.count > 1 {
    func draw(_ name: String, _ t: String, stale: Bool = false, compact: Bool = false) {
        let m = PanelModel()
        m.state = PanelState(text: t)!
        m.stale = stale
        m.compact = compact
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
    draw("5-klein-anpassen", text, compact: true)
    draw("6-klein-passt", "icon=ok\nhead=Rauschreduzierung passt\nchange=0\npresetIcon=warn\npresetText=2 Presets veraltet\nEND", compact: true)
    draw("8-nichts", "icon=none\nhead=Nichts anzupassen\nsub=1 Foto ausgewählt: kein Raw\nchange=0\npresetIcon=ok\npresetText=Presets aktuell\nEND")
    draw("9-prueft", "icon=wait\nhead=Prüfe 1305 Fotos …\nchange=0\npresetIcon=ok\nEND", compact: true)
    draw("7-klein-nichts", "icon=none\nhead=Nichts anzupassen\nchange=0\npresetIcon=ok\nEND", compact: true)
}
print("OK, \(count) Tests")
