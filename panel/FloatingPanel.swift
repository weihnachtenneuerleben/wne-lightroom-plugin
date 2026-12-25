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

    /// Mauszeiger auf dem Bildschirm, für Tests austauschbar
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    var moved: () -> Void = {}
    private(set) var dragging = false
    private var grab: (mouse: NSPoint, origin: NSPoint)?

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            grab = (mouse(), frame.origin)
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
