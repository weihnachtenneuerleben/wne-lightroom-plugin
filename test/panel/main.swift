// Prüft den Austausch (Bridge.swift) und zeichnet die Leiste in Bilder:
//   sh test/panel_test.sh [Ordner für die Bilder]
import AppKit
import Carbon.HIToolbox
import SwiftUI

var count = 0
/// zuletzt bestandene Prüfung, falls der Test hängen bleibt
nonisolated(unsafe) var last = "Start"
Thread.detachNewThread {
    Thread.sleep(forTimeInterval: 90)
    print("FEHLER: hängt nach: \(last)")
    exit(1)
}
func check(_ ok: Bool, _ what: String) {
    count += 1
    last = "\(count) \(what)"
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
bridge.send(.story, "Hinter der Bühne")
check(file("befehl.txt")!.hasSuffix("\nstory\nHinter der Bühne\nEND\n"), "Befehl mit Story")
let withStories = PanelState(text: "total=24\nnoStory=5\nstory=24|Chorprobe\nstory=7|Hinter der Bühne = Team\nstory=0|Plätzchen\nEND")!
check(withStories.stories == [Story(name: "Chorprobe", count: 24), Story(name: "Hinter der Bühne = Team", count: 7), Story(name: "Plätzchen", count: 0)] && withStories.total == 24 && withStories.noStory == 5, "Stories gelesen")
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
let open = PanelModel()
open.state = PanelState(text: "icon=ok\ntotal=1\nnoStory=1\nstory=0|x\nEND")!
check(open.missing == 1 && open.missingText == "Ohne Story", "eingeklappt: Foto ohne Story")
open.state.total = 24
open.state.noStory = 5
check(open.missingText == "5 ohne Story", "eingeklappt: mehrere ohne Story")
open.state.noStory = 0
check(open.missing == 0 && open.short == "Passt", "eingeklappt: passt erst mit Story")
open.state.noStory = 5
open.state.icon = "wait"
check(open.missing == 0, "eingeklappt: während der Prüfung kein Hinweis")
open.state.icon = "ok"
open.state.stories = []
check(open.missing == 0, "ohne Story-Liste kein Hinweis")
let choice = PanelModel()
choice.state = PanelState(text: "exportPreset=A/x = y\npreset=WNE/WNE raw\npreset=A/x = y\npreset=A/z\nEND")!
check(choice.exportName == "x = y" && choice.exportKnown && choice.exportFolders == ["WNE", "A"], "Export-Presets nach Ordnern")
choice.state.exportPreset = "A/weg"
check(!choice.exportKnown, "gelöschtes Export-Preset erkannt")
check(PanelState(text: "examples=1\nEND")!.examples && !withStories.examples, "Beispiele erkannt")
check(PanelState(text: "group=A\nstory=1|x\ngroup=B\nstory=0|y\nEND")!.stories.map(\.group) == ["A", "B"], "Bereiche gelesen")
// Story anklicken: zweite von drei, von unten gemessen (Rand, Presets, Linie, Exportieren)
model.state = withStories
settle()
panel.setContentSize(view.fittingSize)
settle()
var assigned: [String] = []
model.assign = { assigned.append($0) }
let row = at(80, view.fittingSize.height - 14 - 28 - 21 - 37 - 26 * 1.5)
event(.leftMouseDown, row); event(.leftMouseUp, row)
check(assigned == ["Hinter der Bühne = Team"], "Klick auf Story: \(assigned)")
model.state.total = 0
settle()
event(.leftMouseDown, row); event(.leftMouseUp, row)
check(assigned.count == 1, "ohne Auswahl gesperrt")
// Bereich aufklappen, dann die Story darin anklicken
let grouped = PanelState(text: "total=3\ngroup=A\nstory=0|x\ngroup=B\nstory=0|y\nEND")!
model.state = grouped
settle()
panel.setContentSize(view.fittingSize)
settle()
// drei Zeilen hoch: A, B und Platz für eine aufgeklappte Story
let below = view.fittingSize.height - 14 - 28 - 21 - 37
let heading = at(80, below - 26 * 1.5)
event(.leftMouseDown, heading); event(.leftMouseUp, heading)
check(model.group == "B" && assigned.count == 1, "Bereich aufgeklappt: \(model.group ?? "-")")
let inside = at(80, below - 26 * 0.5)
event(.leftMouseDown, inside); event(.leftMouseUp, inside)
check(assigned.last == "y", "Story im Bereich: \(assigned)")
// Export-Knopf unter der Liste: erst, wenn jedes Foto eine Story hat
let share = at(80, view.fittingSize.height - 14 - 28 - 21 - 14)
func pressExport(_ extra: String) -> Bool {
    model.state = PanelState(text: "total=3\n\(extra)\ngroup=A\nstory=3|x\ngroup=B\nstory=0|y\nEND")!
    settle()
    sent = []
    event(.leftMouseDown, share); event(.leftMouseUp, share)
    return sent == [.export]
}
check(pressExport("noStory=0"), "Klick auf Exportieren: \(sent)")
check(!pressExport("noStory=1"), "ohne Story kein Export")
check(!pressExport("export=Exportiert 1 von 3"), "kein zweiter Export gleichzeitig")
event(.leftMouseDown, inside); event(.leftMouseUp, inside)
check(assigned.count == 3, "Zuweisen geht während des Exports: \(assigned)")

// Ansicht „Presets“: Name eintippen, installieren
func fields(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? v.subviews.flatMap(fields) }
var saved: [String] = [], released = 0
model.save = { saved.append($0 + "|" + $1) }
model.release = { released += 1; panel.giveBackKeyboard() }
panel.typing = { model.presets }
panel.becomesKeyOnlyIfNeeded = true
check(!panel.canBecomeKey, "bei den Fotos behält Lightroom die Tastatur")
model.state = PanelState(text: "total=3\npending=2\nnameMissing=1\nstory=3|x\nEND")!
settle()
panel.setContentSize(view.fittingSize)
settle()
sent = []
let send = at(80, view.fittingSize.height - 14 - 28 - 21 - 14)
event(.leftMouseDown, send); event(.leftMouseUp, send)
check(model.presets && sent.isEmpty, "Export ohne Namen führt zum Namensfeld")
panel.setContentSize(view.fittingSize)
settle()
check(panel.canBecomeKey && fields(view).count == 2, "zwei Namensfelder")
check(!model.canInstall, "ohne Namen kein Installieren")
let names = fields(view).sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
for (f, word) in zip(names, ["Erika", "Mustermann"]) {
    let r = f.convert(f.bounds, to: nil)
    let p = NSPoint(x: panel.frame.minX + r.midX, y: panel.frame.minY + r.midY)
    let origin = panel.frame.origin
    // bis macOS 26 wartet das Textfeld im Klick selbst auf das Loslassen
    NSApp.postEvent(NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: r.midX, y: r.midY), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!, atStart: false)
    event(.leftMouseDown, p)
    if NSApp.nextEvent(matching: .leftMouseUp, until: nil, inMode: .default, dequeue: true) != nil { event(.leftMouseUp, p) }
    check(panel.firstResponder is NSText, "Klick ins Namensfeld")
    (panel.firstResponder as! NSText).insertText(word)
    settle()
    check(panel.frame.origin == origin, "Leiste bleibt stehen")
}
check(model.first == "Erika" && model.last == "Mustermann" && model.canInstall, "Name getippt: \(model.first) \(model.last)")
model.last = " Mustermann "
model.install()
check(saved == ["Erika|Mustermann"] && released == 1, "Name übergeben: \(saved)")
model.state.firstName = "Erika"; model.state.lastName = "Mustermann"; model.state.pending = 0
check(!model.canInstall, "nichts zu tun, Knopf aus")
model.closePresets()
check(!model.presets && !panel.canBecomeKey, "zurück zu den Fotos")
// Tastatur zurückgeben, ohne dass die Leiste verschwindet
model.openPresets()
panel.makeKey()
settle()
check(panel.isKeyWindow, "Leiste hat die Tastatur")
var vanished = false
let watch = panel.observe(\.isVisible) { p, _ in if !p.isVisible { vanished = true } }
model.closePresets()
check(!panel.isKeyWindow && NSApp.keyWindow == nil, "Tastatur abgegeben")
settle()
check(panel.isVisible && !vanished && !panel.isKeyWindow, "Leiste blieb dabei sichtbar")
watch.invalidate()
settle()
panel.setContentSize(view.fittingSize)
settle()
let gear = at(290 - 14 - 14, view.fittingSize.height - 14 - 14)
event(.leftMouseDown, gear); event(.leftMouseUp, gear)
check(model.presets, "Zahnrad öffnet Name und Presets")
model.closePresets()
settle()
let chip = at(14 + 54, 20)
event(.leftMouseDown, chip); event(.leftMouseUp, chip)
check(model.presets, "Klick auf den Namen öffnet ihn zum Ändern")
model.closePresets()
var next = model.state
next.page = "1"; next.lastName = "Beispiel"
model.show(next)
check(model.presets && model.last == "Beispiel", "Menü „Einstellungen“ öffnet die Ansicht")
model.closePresets()
next.sub = "anders"
model.show(next)
check(!model.presets, "und nur einmal je Aufruf")

// Tastenkürzel wählen: Klick aufs Feld, dann Tasten
var kept: [String] = []
model.keep = { kept.append($0?.text ?? "keins") }
model.grabKeys = { panel.makeKey() }
panel.record = { e in model.press(Shortcut.input(code: e.keyCode, flags: e.modifierFlags, key: e.charactersIgnoringModifiers ?? "")) }
func press(_ key: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
    let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                             characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
    if !panel.performKeyEquivalent(with: e) { panel.sendEvent(e) }
}
model.openPresets()
model.record()
settle()
check(model.recording && panel.isKeyWindow, "Auswahl des Kürzels hat die Tastatur")
press("l", 37)
check(model.recording && model.refused.contains("Control"), "ohne Control abgelehnt")
press("h", 4, .control)
check(model.recording && model.refused == "⌃H ist schon vergeben", "Kürzel von Lightroom abgelehnt: \(model.refused)")
press("l", 37, [.control, .option])
settle()
check(!model.recording && model.shortcut?.text == "⌃⌥L" && kept == ["⌃⌥L"], "Kürzel gewählt: \(kept)")
check(!panel.isKeyWindow && panel.isVisible, "danach hat Lightroom die Tastatur wieder")
model.record(); press("\u{1b}", 53)
check(!model.recording && model.shortcut?.text == "⌃⌥L", "esc lässt es, wie es ist")
model.record(); press("\u{7f}", 51)
check(!model.recording && model.shortcut == nil && kept.last == "keins", "Löschtaste entfernt es")
check(!model.press(.cancel), "sonst gehören Tasten nicht hierher")
model.shortcut = .standard
model.closePresets()
check(Shortcut.load(nil) == .standard && Shortcut.load("") == nil, "Vorgabe und kein Kürzel")
check(Shortcut.input(code: 15, flags: [.command, .control, .capsLock], key: "r") == .refuse("⌃⌘R ist schon vergeben"), "weitere Kürzel von Lightroom")
let odd = Shortcut(code: 10, flags: [.control, .shift], key: "|")
check(Shortcut.load(odd.stored) == odd, "Kürzel gespeichert und gelesen")
check(Shortcut.input(code: 18, flags: [.control, .command], key: "1") == .refuse("⌃⌘1 ist schon vergeben"), "Bedienfelder von Lightroom")
check(Shortcut.input(code: 126, flags: .control, key: "\u{F700}") != .use(Shortcut(code: 126, flags: .control, key: "\u{F700}")), "Pfeiltasten gehen nicht")

// Kürzel gedrückt: das System meldet es, ohne dass die Leiste vorne ist
let hot = HotKey()
var hits = 0
hot.action = { hits += 1 }
hot.set(.standard)
var pressed: EventRef?
CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &pressed)
SendEventToEventTarget(pressed, GetApplicationEventTarget())
check(hits == 1 && hot.current == .standard, "Kürzel löst aus")
hot.set(nil)
check(hot.current == nil, "Kürzel abgemeldet")
model.away = true
next.sub = "wieder anders"
model.show(next)
check(model.away, "ausgeblendet bleibt ausgeblendet")
next.page = "2"
model.show(next)
check(!model.away && model.presets, "Menü „Einstellungen“ holt sie zurück")
model.closePresets()
let arrow = at(290 - 14 - 20 - 4 - 20 - 4 - 11, 20)
sent = []
event(.leftMouseDown, arrow); event(.leftMouseUp, arrow)
check(sent.isEmpty, "ohne Update kein Pfeil")
next.pluginNote = "Plugin 9.9.9 verfügbar"; next.pluginAction = "Installieren"
model.show(next)
settle()
event(.leftMouseDown, arrow); event(.leftMouseUp, arrow)
check(sent == [.update], "Pfeil installiert das Update: \(sent)")
panel.orderOut(nil)

// Anderes Programm vorne: über Lightroom, aber hinter dem anderen
func screen(_ n: Int, _ pid: pid_t, _ x: CGFloat = 0, _ w: CGFloat = 1500) -> ScreenWindow {
    ScreenWindow(number: n, pid: pid, frame: CGRect(x: x, y: 0, width: w, height: w == 1500 ? 900 : 100))
}
let spot = CGRect(x: 100, y: 100, width: 290, height: 400)
func place(_ w: [ScreenWindow]) -> String {
    Stacking.target(w, host: 7, panel: 99, frame: spot).map { "\($0.number) \($0.inPlace)" } ?? "keins"
}
check(place([screen(1, 5), screen(2, 7)]) == "2 false", "über Lightroom einsortieren")
check(place([screen(1, 5), screen(99, 8), screen(2, 7)]) == "2 true", "liegt schon richtig")
check(place([screen(99, 8), screen(1, 5), screen(2, 7)]) == "2 false", "liegt noch über dem anderen Programm")
check(place([screen(1, 5)]) == "keins", "Lightroom nicht zu sehen")
check(place([screen(3, 7, 0, 200)]) == "keins", "Meldungen von Lightroom zählen nicht")
check(place([screen(4, 7, 1500), screen(2, 7)]) == "2 false", "zweites Fenster von Lightroom auf dem anderen Bildschirm")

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
    func draw(_ name: String, _ t: String, stale: Bool = false, compact: Bool = false, group: String? = nil, presets: Bool = false, recording: Bool = false) {
        let m = PanelModel()
        m.state = PanelState(text: t)!
        m.stale = stale
        m.compact = compact
        m.group = group
        if presets { m.openPresets() }
        m.recording = recording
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
    let s = "icon=ok\nhead=Rauschreduzierung passt\nsub=24 Fotos ausgewählt\nchange=0\npresetIcon=ok\npresetText=Presets aktuell\n"
    draw("10-stories", s + "total=24\nnoStory=5\nstory=12|Lichterfahrt\nstory=0|Plätzchen\nstory=24|Baumschmücken\nstory=7|Hinter der Bühne\nEND")
    draw("11-viele", s + "total=0\n" + (1...12).map { "story=0|Story Nummer \($0)\n" }.joined() + "END")
    draw("13-bereiche", s + "total=24\nnoStory=5\n" + (1...8).map { "Bereich \($0)" }.map { "group=\($0)\nstory=\($0 == "Bereich 5" ? 19 : 0)|\($0) 1\nstory=0|\($0) 2\n" }.joined() + "END", group: "Bereich 5")
    let pkg = "source=Paket 2026.12.6 von GitHub\nversion=0.18.0\n"
    draw("20-presets-ok", "presetIcon=ok\npresetHead=Alles aktuell\npresetSub=Dieser Rechner hat den Stand des Pakets 2026.12.6.\nfirstName=Erika\nlastName=Mustermann\nfileName=ErikaMustermann\nexportPreset=WNE/WNE Social Media\npreset=WNE/WNE Social Media\npreset=WNE/WNE raw\nstartCheck=1\n" + pkg + "END", presets: true)
    draw("28-kuerzel", "presetIcon=ok\npresetHead=Alles aktuell\npresetSub=Dieser Rechner hat den Stand des Pakets 2026.12.6.\nfirstName=Erika\nlastName=Mustermann\nfileName=ErikaMustermann\nexportPreset=WNE/WNE Social Media\npreset=WNE/WNE Social Media\npreset=WNE/WNE raw\nstartCheck=1\n" + pkg + "END", presets: true, recording: true)
    draw("21-presets-neu", "presetIcon=warn\npresetHead=Bitte deinen Namen eintragen\npresetSub=Er kommt in jeden exportierten Dateinamen.\npending=5\nnameMissing=1\n" + pkg + "END", presets: true)
    draw("22-presets-alles", "presetIcon=warn\npresetHead=2 Presets fehlen oder sind veraltet\npresetSub=Mit „Installieren“ bringst du alles auf den Stand des Pakets.\npending=2\npresetNote=WNE raw: Fehler – Sicherung fehlgeschlagen: kein Platz\nfirstName=Erika\nlastName=Mustermann\nfileName=ErikaMustermann\nexportPreset=WNE/WNE Social Media\npreset=WNE/WNE Social Media\npreset=WNE/WNE raw\npluginNote=Plugin 0.19.0 verfügbar\npluginAction=Installieren\n" + pkg + "END", presets: true)
    draw("26-preset-fehlt", "presetIcon=ok\npresetHead=Alles aktuell\nfirstName=Erika\nlastName=Mustermann\nfileName=ErikaMustermann\nexportPreset=User Presets/Mein Web\npreset=WNE/WNE raw\n" + pkg + "END", presets: true)
    draw("27-anderes-preset", s + "firstName=Erika\nlastName=Mustermann\ntotal=8\nexportPreset=WNE/WNE raw\npreset=WNE/WNE raw\nstory=8|Chorprobe\nEND")
    draw("23-neustart", "icon=ok\nhead=Rauschreduzierung passt\nsub=8 Fotos ausgewählt\npresetIcon=warn\npresetText=Bitte Lightroom neu starten\nnameMissing=1\nEND")
    draw("24-update", "firstName=Maximiliane\nlastName=Mustermann-Beispiel\npluginNote=Plugin 0.20.0 verfügbar\npluginAction=Installieren\nicon=ok\nhead=Rauschreduzierung passt\nsub=8 Fotos ausgewählt\npresetIcon=ok\npresetText=Presets aktuell\nEND")
    draw("19-bereit", "firstName=Erika\nlastName=Mustermann\nicon=ok\nhead=Rauschreduzierung passt\nsub=8 Fotos ausgewählt\npresetIcon=ok\npresetText=Presets aktuell\ntotal=8\ngroup=Vorbereitung\nstory=0|Baumschmücken\ngroup=Bühne\nstory=8|Chorprobe\nstory=3|Abschlusskonzert\nEND", group: "Bühne")
    draw("18-export", "icon=ok\nhead=Rauschreduzierung passt\nsub=8 Fotos ausgewählt\npresetIcon=ok\npresetText=Presets aktuell\ntotal=8\nexport=Exportiert 3 von 8\ngroup=Vorbereitung\nstory=0|Baumschmücken\ngroup=Bühne\nstory=8|Chorprobe\nstory=3|Abschlusskonzert\nEND", group: "Bühne")
    draw("14-klein-ohne", "icon=ok\ntotal=1\nnoStory=1\npresetIcon=ok\nstory=0|x\nEND", compact: true)
    draw("15-klein-teils", "icon=ok\ntotal=24\nnoStory=5\nfresh=3\npresetIcon=ok\nstory=19|x\nEND", compact: true)
    draw("16-klein-beides", "icon=warn\nchange=9\ntotal=24\nnoStory=5\nfresh=3\npresetIcon=ok\nstory=19|x\nEND", compact: true)
    draw("17-klein-fertig", "icon=ok\ntotal=24\nnoStory=0\npresetIcon=ok\nstory=24|x\nEND", compact: true)
    draw("25-beispiele", s + "firstName=Erika\nlastName=Mustermann\ntotal=8\nnoStory=3\nexamples=1\ngroup=Vorbereitung\nstory=0|Lichterfahrt\nstory=0|Plätzchen\ngroup=Bühne\nstory=5|Chorprobe\nstory=0|Abschlusskonzert\nEND", group: "Bühne")
    draw("12-fehler", s + "storyNote=stories.txt Zeile 9 unlesbar\nEND")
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
