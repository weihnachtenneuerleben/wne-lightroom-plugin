// Stacking.swift
// Ist ein anderes Programm vorne, bleibt die Leiste direkt über dem Fenster von
// Lightroom liegen: sichtbar, aber hinter allem, was Lightroom verdeckt.
// Die Fensterliste enthält hier nur Nummern und Flächen, keine Titel; dafür
// braucht es keine Freigabe zur Bildschirmaufnahme.
import AppKit

struct ScreenWindow {
    let number: Int
    let pid: pid_t
    /// Ursprung oben links
    let frame: CGRect

    /// sichtbare gewöhnliche Fenster, vorderstes zuerst
    static func all() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  let number = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ScreenWindow(number: number, pid: pid, frame: frame)
        }
    }
}

enum Stacking {
    /// Fenster von Lightroom, über dem die Leiste liegen soll; nil, wenn keins zu
    /// sehen ist. inPlace: dort liegt sie schon.
    static func target(_ windows: [ScreenWindow], host: pid_t, panel: Int, frame: CGRect) -> (number: Int, inPlace: Bool)? {
        func overlap(_ w: ScreenWindow) -> CGFloat {
            let r = w.frame.intersection(frame)
            return r.isNull ? 0 : r.width * r.height
        }
        // kleine Fenster sind Paletten und Meldungen
        let own = windows.indices.filter { windows[$0].pid == host && windows[$0].frame.width > 300 && windows[$0].frame.height > 200 }
        guard var best = own.first else { return nil }
        for i in own where overlap(windows[i]) > overlap(windows[best]) { best = i }
        return (windows[best].number, best > 0 && windows[best - 1].number == panel)
    }
}
