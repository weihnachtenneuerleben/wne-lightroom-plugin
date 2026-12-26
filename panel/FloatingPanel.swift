// FloatingPanel.swift
// Fenster der Leiste: überall anfassen und verschieben, auch auf einem Knopf.
// isMovableByWindowBackground greift bei einer SwiftUI-Ansicht nicht.
import AppKit
import SwiftUI

/// Der erste Klick wirkt sofort, auch wenn die Leiste nicht aktiv ist
final class ClickThroughView: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FloatingPanel: NSPanel {
    override var canBecomeMain: Bool { false }
    /// nur, solange es etwas einzutippen gibt; sonst behält Lightroom die Tastatur
    override var canBecomeKey: Bool { typing() && !returning }
    private var returning = false
    var typing: () -> Bool = { false }

    /// Tastatur an Lightroom zurückgeben. Das geht nur, indem das Fenster mit der
    /// Tastatur verschwindet: dafür übernimmt sie kurz ein unsichtbares, sonst
    /// würde die Leiste flackern.
    func giveBackKeyboard() {
        guard isKeyWindow else { return }
        makeFirstResponder(nil)
        let helper = KeyHolder(contentRect: NSRect(x: frame.minX, y: frame.minY, width: 1, height: 1),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        helper.isReleasedWhenClosed = false
        helper.alphaValue = 0
        helper.level = level
        helper.makeKeyAndOrderFront(nil)
        returning = true
        helper.orderOut(nil)
        returning = false
    }

    /// nimmt beim Auswählen des Tastenkürzels jede Taste entgegen
    var record: (NSEvent) -> Bool = { _ in false }

    /// ohne Menüleiste gäbe es im Textfeld kein Kopieren und Einsetzen
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown && record(event) { return true }
        let actions = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:))]
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let action = actions[event.charactersIgnoringModifiers ?? ""], let text = firstResponder as? NSText {
            return text.tryToPerform(action, with: nil)
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Mauszeiger auf dem Bildschirm, für Tests austauschbar
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    var moved: () -> Void = {}
    private(set) var dragging = false
    private var grab: (mouse: NSPoint, origin: NSPoint)?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            if record(event) { return }
        case .leftMouseDown:
            // im Textfeld markiert Ziehen den Text
            let hit = contentView?.hitTest(event.locationInWindow)
            grab = hit is NSText || hit is NSTextField ? nil : (mouse(), frame.origin)
            dragging = false
        case .leftMouseDragged:
            if let grab {
                let now = mouse()
                let dx = now.x - grab.mouse.x, dy = now.y - grab.mouse.y
                if !dragging && hypot(dx, dy) > 4 {
                    dragging = true
                    release(event)
                }
                if dragging {
                    setFrameOrigin(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
                    return
                }
            }
        case .leftMouseUp:
            grab = nil
            if dragging {
                dragging = false
                moved()
                return
            }
        default: break
        }
        super.sendEvent(event)
    }

    /// Ein gedrückter Knopf wird außerhalb losgelassen und löst damit nicht aus
    private func release(_ event: NSEvent) {
        guard let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -5000, y: -5000), modifierFlags: [],
                                          timestamp: event.timestamp, windowNumber: windowNumber, context: nil,
                                          eventNumber: event.eventNumber, clickCount: 1, pressure: 0) else { return }
        super.sendEvent(up)
    }
}

private final class KeyHolder: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Welche Kante stehen bleibt, wenn die Leiste größer oder kleiner wird:
/// links, damit der Schriftzug stehen bleibt, im rechten Drittel rechts, damit
/// sie nicht hinausragt. Ebenso oben oder unten.
struct Anchor: Equatable {
    var x: CGFloat = 0
    var y: CGFloat = 1

    init() {}
    init(frame: NSRect, in area: NSRect) {
        let px = (frame.midX - area.minX) / area.width
        x = px > 2 / 3 ? 1 : 0
        y = frame.midY < area.midY ? 0 : 1
    }

    func resize(_ frame: NSRect, to size: NSSize) -> NSRect {
        NSRect(x: (frame.minX + (frame.width - size.width) * x).rounded(),
               y: (frame.minY + (frame.height - size.height) * y).rounded(),
               width: size.width, height: size.height)
    }
}
