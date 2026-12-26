// main.swift
// Schwebende Leiste über Lightroom. Wird vom Plugin gestartet:
//   WNE Leiste <Austauschordner> [Bundle-ID, für Tests]
// Bleibt über Lightroom, nimmt ihm die Tastatur nur weg, solange jemand seinen
// Namen eintippt, rutscht hinter andere Fenster, solange ein anderes Programm
// vorne ist, und beendet sich mit Lightroom.
// Braucht keine Freigabe für Bedienungshilfen oder Bildschirmaufnahme.
import AppKit
import Combine
import SwiftUI

final class App: NSObject, NSApplicationDelegate {
    let bridge: Bridge
    let host: String
    let model = PanelModel()
    static let place = "Leiste"
    var panel: FloatingPanel!
    var view: ClickThroughView!
    var anchor = Anchor()
    var ticks = 0
    var waitingSince: Date?
    var activity: NSObjectProtocol?
    let hotKey = HotKey()
    var changes: Set<AnyCancellable> = []

    init(folder: URL, host: String) {
        bridge = Bridge(folder: folder)
        self.host = host
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Leiste über Lightroom")
        model.send = { [weak self] command in
            guard let self, self.bridge.send(command) else { return }
            self.model.waiting = true
            self.waitingSince = Date()
        }
        model.assign = { [weak self] story in
            guard let self, self.bridge.send(.story, story) else { return }
            self.model.waiting = true
            self.waitingSince = Date()
        }
        model.save = { [weak self] first, last in
            guard let self, self.bridge.send(.install, first + "\t" + last) else { return }
            self.model.waiting = true
            self.waitingSince = Date()
        }
        model.set = { [weak self] what in
            guard let self, self.bridge.send(.set, what) else { return }
            self.model.waiting = true
            self.waitingSince = Date()
        }
        model.release = { [weak self] in self?.panel.giveBackKeyboard() }
        model.close = { [weak self] in
            self?.bridge.send(.close)
            NSApp.terminate(nil)
        }

        // Tastenkürzel: hier gespeichert, bleibt bei Updates des Plugins erhalten
        model.shortcut = Shortcut.load(UserDefaults.standard.string(forKey: "kuerzel"))
        model.keep = { UserDefaults.standard.set($0?.stored ?? "", forKey: "kuerzel") }
        model.grabKeys = { [weak self] in
            self?.updateVisibility() // meldet das bisherige Kürzel ab
            self?.panel.makeKey()
        }
        hotKey.action = { [weak self] in
            guard let self else { return }
            self.model.away.toggle()
            self.updateVisibility()
        }

        model.compact = UserDefaults.standard.bool(forKey: "eingeklappt")
        model.toggle = { [weak self] in
            guard let self else { return }
            self.model.compact.toggle()
            UserDefaults.standard.set(self.model.compact, forKey: "eingeklappt")
        }
        // Größe sofort mitziehen, nicht erst bei der nächsten Runde; erst nach dem
        // Neuzeichnen stimmt sie
        model.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.fit() }
        }.store(in: &changes)

        view = ClickThroughView(rootView: PanelView(model: model))
        panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "WNE Leiste"
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.typing = { [weak self] in self?.model.presets ?? false }
        panel.record = { [weak self] event in
            self?.model.press(Shortcut.input(code: event.keyCode, flags: event.modifierFlags, key: event.characters(byApplyingModifiers: []) ?? "")) ?? false
        }
        // ein Klick in Lightroom bricht die Auswahl ab
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.model.recording = false
        }
        panel.moved = { [weak self] in self?.remember() }
        if !panel.setFrameUsingName(App.place) || !onScreen() { placeDefault() }
        setAnchor()

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateVisibility()
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tick()
    }

    /// erneut eingeblendet: falls sie außerhalb des Bildschirms liegt, zurückholen
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model.away = false
        if !onScreen() { placeDefault(); remember() }
        updateVisibility()
        return false
    }

    func onScreen() -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersection(panel.frame).width > 60 && $0.visibleFrame.intersection(panel.frame).height > 30 }
    }

    /// oben in der Mitte: dort liegen in keinem Modul Bedienfelder
    func placeDefault() {
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: (area.midX - panel.frame.width / 2).rounded(), y: area.maxY - 80))
    }

    func setAnchor() {
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        anchor = Anchor(frame: panel.frame, in: area)
    }

    func remember() {
        setAnchor()
        panel.saveFrame(usingName: App.place)
    }

    func tick() {
        // endet mit Lightroom
        if NSRunningApplication.runningApplications(withBundleIdentifier: host).isEmpty {
            NSApp.terminate(nil)
            return
        }
        if ticks % 8 == 0 { bridge.alive() }
        ticks += 1
        if let (state, age) = bridge.read() {
            if state != model.state {
                model.show(state)
                if !state.busy { model.waiting = false }
            }
            let stale = age > 20
            if stale != model.stale { model.stale = stale }
        }
        // das Plugin hat nichts zu ändern gehabt: Knöpfe wieder freigeben
        if model.waiting, let since = waitingSince, Date().timeIntervalSince(since) > 3 { model.waiting = false }
        fit()
        updateVisibility()
    }

    /// Größe an den Inhalt anpassen
    func fit() {
        guard panel != nil else { return }
        let size = view.fittingSize
        guard !panel.dragging, abs(size.height - panel.frame.height) > 0.5 || abs(size.width - panel.frame.width) > 0.5 else { return }
        panel.setFrame(anchor.resize(panel.frame, to: size), display: true)
        panel.invalidateShadow()
        panel.saveFrame(usingName: App.place)
    }

    func updateVisibility() {
        let front = NSWorkspace.shared.frontmostApplication
        let working = front?.bundleIdentifier == host || front?.processIdentifier == getpid()
        hotKey.set(working && !model.recording ? model.shortcut : nil)
        if model.state.hidden || model.away { return hide() }
        if working {
            if panel.level != .floating { panel.level = .floating }
            if !panel.isVisible { panel.orderFrontRegardless() }
            return
        }
        // anderes Programm vorne: über Lightroom bleiben, aber hinter dem anderen
        guard !panel.dragging else { return }
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = CGRect(x: panel.frame.minX, y: height - panel.frame.maxY, width: panel.frame.width, height: panel.frame.height)
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: host).first,
              let place = Stacking.target(ScreenWindow.all(), host: app.processIdentifier, panel: panel.windowNumber, frame: frame) else { return hide() }
        if panel.level != .normal { panel.level = .normal }
        if !place.inPlace || !panel.isVisible { panel.order(.above, relativeTo: place.number) }
    }

    func hide() {
        if panel.isVisible { panel.orderOut(nil) }
    }
}

let args = CommandLine.arguments
guard args.count > 1 else {
    FileHandle.standardError.write(Data("Diese Leiste startet das WNE Lightroom Plugin.\n".utf8))
    exit(2)
}
let delegate = App(folder: URL(fileURLWithPath: args[1]), host: args.count > 2 ? args[2] : "com.adobe.LightroomClassicCC7")
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
