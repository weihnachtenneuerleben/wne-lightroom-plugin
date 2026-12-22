// PanelView.swift
// Aussehen der Leiste
import SwiftUI

final class PanelModel: ObservableObject {
    @Published var state = PanelState()
    @Published var stale = false
    /// nach einem Klick gesperrt, bis das Plugin antwortet
    @Published var waiting = false
    var send: (Command) -> Void = { _ in }
    var close: () -> Void = {}

    var canApply: Bool { state.change > 0 && !state.busy && !stale && !waiting }
}

private let night = Color(red: 0.11, green: 0.12, blue: 0.13)
private let gold = Color(red: 0.87, green: 0.72, blue: 0.45)

private func symbol(_ icon: String) -> (String, Color) {
    switch icon {
    case "ok": return ("checkmark.circle.fill", Color(red: 0.42, green: 0.75, blue: 0.48))
    case "warn": return ("exclamationmark.circle.fill", gold)
    case "error": return ("xmark.octagon.fill", Color(red: 0.90, green: 0.42, blue: 0.38))
    default: return ("circle", Color.white.opacity(0.4))
    }
}

private struct PillStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: primary ? .semibold : .regular))
            .foregroundColor(primary ? night : .white.opacity(0.9))
            .padding(.vertical, 6)
            .padding(.horizontal, 12)
            .frame(maxWidth: primary ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: 7).fill(primary ? gold : Color.white.opacity(0.12)))
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        let s = model.state
        let main = symbol(model.stale ? "wait" : s.icon)
        let preset = symbol(model.stale ? "wait" : s.presetIcon)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("WNE").font(.system(size: 11, weight: .bold)).kerning(1.5).foregroundColor(gold)
                Spacer()
                Button(action: model.close) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Leiste schließen")
                .accessibilityLabel("Leiste schließen")
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: main.0).foregroundColor(main.1).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.stale ? "Lightroom antwortet nicht" : s.head)
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Text(model.stale ? "Falls es so bleibt: Leiste schließen und neu einblenden." : s.sub)
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                        .lineLimit(2).help(s.sub)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button(s.busy || model.waiting ? "Moment …" : "Anpassen") { model.send(.apply) }
                    .buttonStyle(PillStyle(primary: true))
                    .help("Passt die ausgewählten Fotos an, rückgängig in einem Schritt")
                Button("Vorschau …") { model.send(.preview) }
                    .buttonStyle(PillStyle())
                    .help("Zeigt vorher je Foto, was sich ändert")
            }
            .disabled(!model.canApply)
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            HStack(spacing: 8) {
                Image(systemName: preset.0).foregroundColor(preset.1).font(.system(size: 12))
                Text(s.presetText).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)).lineLimit(1)
                Spacer()
                Button("Presets …") { model.send(.presets) }
                    .buttonStyle(PillStyle())
                    .disabled(model.stale || s.busy || model.waiting)
            }
        }
        .padding(14)
        .frame(width: 290)
        .background(RoundedRectangle(cornerRadius: 12).fill(night.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }
}
