// main.swift
// Schwebende Leiste über Lightroom. Wird vom Plugin gestartet:
//   WNE Leiste <Austauschordner> [Bundle-ID, für Tests]
// Bleibt über Lightroom, nimmt ihm nie die Tastatur weg, verschwindet, solange
// ein anderes Programm vorne ist, und beendet sich mit Lightroom.
// Braucht keine Freigabe für Bedienungshilfen oder Bildschirmaufnahme.
import AppKit
import SwiftUI

/// Der erste Klick wirkt sofort, auch wenn die Leiste nicht aktiv ist
final class ClickThroughView: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FloatingPanel: NSPanel {
    override var canBecomeMain: Bool { false }
}

final class App: NSObject, NSApplicationDelegate {
    let bridge: Bridge
    let host: String
    let model = PanelModel()
    var panel: FloatingPanel!
    var view: ClickThroughView!
    var ticks = 0
    var waitingSince: Date?
    var activity: NSObjectProtocol?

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
        model.close = { [weak self] in
            self?.bridge.send(.close)
            NSApp.terminate(nil)
        }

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
        panel.isMovableByWindowBackground = true
        if !panel.setFrameUsingName("WNELeiste") { placeDefault() }
        panel.setFrameAutosaveName("WNELeiste")

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateVisibility()
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tick()
    }

    /// erneut eingeblendet: falls sie außerhalb des Bildschirms liegt, zurückholen
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !onScreen() { placeDefault() }
        updateVisibility()
        return false
    }

    func onScreen() -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersection(panel.frame).width > 60 && $0.visibleFrame.intersection(panel.frame).height > 30 }
    }

    func placeDefault() {
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: area.minX + 24, y: area.maxY - 80))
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
                model.state = state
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

    /// Höhe an den Inhalt anpassen, Oberkante bleibt stehen
    func fit() {
        let size = view.fittingSize
        guard abs(size.height - panel.frame.height) > 0.5 || abs(size.width - panel.frame.width) > 0.5 else { return }
        let top = panel.frame.maxY
        panel.setFrame(NSRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    func updateVisibility() {
        let front = NSWorkspace.shared.frontmostApplication
        let show = !model.state.hidden && (front?.bundleIdentifier == host || front?.processIdentifier == getpid())
        if show && !panel.isVisible { panel.orderFrontRegardless() }
        if !show && panel.isVisible { panel.orderOut(nil) }
    }
}

let args = CommandLine.arguments
guard args.count > 1 else {
    FileHandle.standardError.write(Data("Diese Leiste startet das Plugin WNE Preset Sync in Lightroom.\n".utf8))
    exit(2)
}
let delegate = App(folder: URL(fileURLWithPath: args[1]), host: args.count > 2 ? args[2] : "com.adobe.LightroomClassicCC7")
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
