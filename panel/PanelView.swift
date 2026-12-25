// PanelView.swift
// Aussehen der Leiste
import SwiftUI

final class PanelModel: ObservableObject {
    @Published var state = PanelState()
    @Published var stale = false
    /// nach einem Klick gesperrt, bis das Plugin antwortet
    @Published var waiting = false
    /// eingeklappt: nur eine schmale Zeile
    @Published var compact = false
    /// aufgeklappter Bereich der Stories
    @Published var group: String?
    var toggle: () -> Void = {}
    var send: (Command) -> Void = { _ in }
    /// Story für die Auswahl an- oder ausschalten
    var assign: (String) -> Void = { _ in }
    var close: () -> Void = {}

    var canApply: Bool { state.change > 0 && !state.busy && !stale && !waiting }

    var canLook: Bool { state.fresh > 0 && !state.busy && !stale && !waiting }

    var canAssign: Bool { state.total > 0 && !state.busy && !stale && !waiting }

    /// erst, wenn jedes ausgewählte Foto eine Story hat, und nur ein Export gleichzeitig
    var canExport: Bool { canAssign && state.noStory == 0 && state.export.isEmpty }

    /// ausgewählte Fotos ohne Story, für die eingeklappte Leiste; 0, solange geprüft wird
    var missing: Int {
        let known = state.icon == "ok" || state.icon == "warn" || state.icon == "none"
        return known && !state.stories.isEmpty && !stale && !state.busy && !waiting ? state.noStory : 0
    }
    var missingText: String { state.total == 1 ? "Ohne Story" : "\(missing) ohne Story" }

    /// Text der eingeklappten Leiste, solange es nichts anzupassen gibt
    var short: String {
        if stale { return "Keine Antwort" }
        if state.busy || waiting { return "Moment …" }
        switch state.icon {
        case "ok": return "Passt"
        case "error": return "Problem"
        case "none": return state.head
        default: return "Moment …"
        }
    }
}

private let night = Color(red: 0.11, green: 0.12, blue: 0.13)
private let gold = Color(red: 0.87, green: 0.72, blue: 0.45)

private func symbol(_ icon: String) -> (String, Color) {
    switch icon {
    case "ok": return ("checkmark.circle.fill", Color(red: 0.42, green: 0.75, blue: 0.48))
    case "warn": return ("exclamationmark.circle.fill", gold)
    case "error": return ("xmark.octagon.fill", Color(red: 0.90, green: 0.42, blue: 0.38))
    case "none": return ("minus.circle", Color.white.opacity(0.45))
    default: return ("ellipsis.circle", Color.white.opacity(0.45)) // prüft oder wartet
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

/// steht ein- und ausgeklappt gleich und an derselben Stelle
private struct Brand: View {
    var body: some View {
        Text("WNE").font(.system(size: 11, weight: .bold)).kerning(1.5).foregroundColor(gold)
    }
}

private struct IconButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
                .foregroundColor(.white.opacity(0.5))
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Eine Story: Haken = alle ausgewählten Fotos, Strich = ein Teil
private struct StoryRow: View {
    static let height: CGFloat = 26
    let story: Story
    let total: Int
    let action: () -> Void
    private var icon: String {
        if story.count == 0 || total == 0 { return "square" }
        return story.count >= total ? "checkmark.square.fill" : "minus.square.fill"
    }
    private var part: Bool { story.count > 0 && story.count < total }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 14)).foregroundColor(icon == "square" ? .white.opacity(0.45) : gold)
                Text(story.name).font(.system(size: 12)).foregroundColor(.white.opacity(0.9)).lineLimit(1)
                Spacer(minLength: 4)
                if part { Text("\(story.count) von \(total)").font(.system(size: 11)).foregroundColor(.white.opacity(0.6)) }
            }
            .frame(height: Self.height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(story.count >= total && total > 0 ? "Story von den ausgewählten Fotos entfernen" : "Story den ausgewählten Fotos zuweisen")
        .accessibilityLabel(story.name + (part ? ", \(story.count) von \(total) Fotos" : story.count > 0 ? ", zugewiesen" : ", nicht zugewiesen"))
    }
}

/// Alle Stories; mit Bereichen ist höchstens einer aufgeklappt
private struct StoryList: View {
    let stories: [Story]
    let total: Int
    let assign: (String) -> Void
    /// aufgeklappter Bereich
    let open: String?
    let toggle: (String) -> Void

    private var groups: [String] {
        stories.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } }
    }
    /// feste Höhe, damit beim Aufklappen nichts springt; was nicht passt, wird gescrollt
    private var rows: CGFloat {
        let most = groups == [""] ? stories.count : groups.count + (groups.map { g in stories.filter { $0.group == g }.count }.max() ?? 0)
        return most > 8 ? 8.5 : CGFloat(most)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(groups, id: \.self) { group in
                    if !group.isEmpty { header(group) }
                    if group.isEmpty || group == open {
                        ForEach(stories.filter { $0.group == group }) { story in
                            StoryRow(story: story, total: total) { assign(story.name) }
                                .padding(.leading, group.isEmpty ? 0 : 18)
                        }
                    }
                }
            }
        }
        .frame(height: StoryRow.height * rows)
    }

    private func header(_ group: String) -> some View {
        let used = stories.filter { $0.group == group && $0.count > 0 }.count
        return Button { toggle(group) } label: {
            HStack(spacing: 8) {
                Image(systemName: open == group ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.5)).frame(width: 10)
                Text(group).font(.system(size: 12)).foregroundColor(.white.opacity(0.9)).lineLimit(1)
                Spacer(minLength: 4)
                // auch zugeklappt sichtbar, wo etwas zugewiesen ist
                if used > 0 { Text("\(used)").font(.system(size: 11, weight: .semibold)).foregroundColor(gold) }
            }
            .frame(height: StoryRow.height).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group + (used > 0 ? ", \(used) zugewiesen" : ""))
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        Group {
            if model.compact { small } else { full }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(night.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private var lookHelp: String {
        model.state.fresh > 0
            ? "Wendet das Preset farbe und die Rauschreduzierung auf \(model.state.fresh == 1 ? "1 unbearbeitetes Foto" : "\(model.state.fresh) unbearbeitete Fotos") an. Schon bearbeitete bleiben, wie sie sind. Rückgängig in einem Schritt"
            : "Nur für Raw-Fotos, die noch nicht bearbeitet sind"
    }

    private var small: some View {
        let s = model.state
        let main = symbol(model.stale ? "wait" : s.icon)
        let preset = symbol(s.presetIcon)
        return HStack(spacing: 8) {
            Brand().padding(.trailing, 2)
            // „Passt“ gilt erst, wenn auch jedes Foto eine Story hat
            if model.missing == 0 || model.canApply {
                Image(systemName: main.0).foregroundColor(main.1).font(.system(size: 14)).help(s.head)
            }
            if model.canApply {
                Button("\(s.change) anpassen") { model.send(.apply) }
                    .buttonStyle(PillStyle(primary: true))
                    .help(s.head + ". Rückgängig in einem Schritt")
            } else if model.missing == 0 {
                Text(model.short).font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.9))
                    .help(s.head)
            }
            if model.missing > 0 {
                Button(action: model.toggle) {
                    HStack(spacing: 6) {
                        Image(systemName: "tag").font(.system(size: 12))
                        // neben „anpassen“ nur das Symbol, damit die Zeile schmal bleibt
                        if !model.canApply { Text(model.missingText).font(.system(size: 12, weight: .semibold)) }
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .frame(minWidth: 24).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.missingText + ". Ausklappen, um eine zuzuweisen").accessibilityLabel(model.missingText)
            }
            if model.canLook {
                Button { model.send(.look) } label: {
                    Image(systemName: "wand.and.stars").foregroundColor(.white.opacity(0.9)).font(.system(size: 13))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(lookHelp).accessibilityLabel("farbe und Rauschreduzierung anwenden")
            }
            if !model.stale && (s.presetIcon == "warn" || s.presetIcon == "error") {
                Button { model.send(.presets) } label: {
                    Image(systemName: preset.0).foregroundColor(preset.1).font(.system(size: 12))
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(s.busy || model.waiting)
                .help(s.presetText).accessibilityLabel(s.presetText)
            }
            IconButton(icon: "chevron.down", label: "Leiste ausklappen", action: model.toggle)
        }
        .padding(.leading, 14).padding(.trailing, 7)
        .frame(height: 40)
        .fixedSize()
    }

    private var exportText: String {
        let s = model.state
        if !s.export.isEmpty { return s.export }
        return s.total == 0 ? "Exportieren" : s.total == 1 ? "1 Foto exportieren" : "\(s.total) Fotos exportieren"
    }

    @ViewBuilder private var stories: some View {
        let s = model.state
        if !s.stories.isEmpty || !s.storyNote.isEmpty {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            HStack {
                Text("Stories").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                Spacer()
                if s.total > 0 && !s.stories.isEmpty {
                    Text(s.noStory == 0 ? "alle zugewiesen" : "\(s.noStory) ohne Story")
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                }
            }
            if s.storyNote.isEmpty {
                StoryList(stories: s.stories, total: s.total, assign: { model.assign($0) }, open: model.group) {
                    model.group = model.group == $0 ? nil : $0
                }
                .disabled(!model.canAssign)
                .opacity(s.total > 0 && !model.stale ? 1 : 0.4)
                Button { model.send(.export) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text(exportText).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillStyle())
                .disabled(!model.canExport)
                .help(s.noStory > 0 ? "Erst jedem ausgewählten Foto eine Story zuweisen" : "Exportiert die ausgewählten Fotos mit dem Preset WNE Social Media")
            } else {
                Text(s.storyNote).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)).lineLimit(2)
            }
        }
    }

    private var full: some View {
        let s = model.state
        let main = symbol(model.stale ? "wait" : s.icon)
        let preset = symbol(model.stale ? "wait" : s.presetIcon)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Brand()
                Spacer()
                IconButton(icon: "chevron.up", label: "Leiste einklappen", action: model.toggle)
                IconButton(icon: "xmark", label: "Leiste schließen", action: model.close)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: main.0).foregroundColor(main.1).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.stale ? "Lightroom antwortet nicht" : s.head)
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(model.stale ? "Falls es so bleibt: Leiste schließen und neu einblenden." : (s.sub.isEmpty ? " " : s.sub))
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                        .lineLimit(2, reservesSpace: true).help(s.sub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
            Button { model.send(.look) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                    Text(s.fresh > 0 ? "farbe + Rauschreduzierung (\(s.fresh))" : "farbe + Rauschreduzierung").lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillStyle())
            .disabled(!model.canLook)
            .help(lookHelp)
            stories
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            HStack(spacing: 8) {
                Image(systemName: preset.0).foregroundColor(preset.1).font(.system(size: 12))
                Text(s.presetText).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)).lineLimit(2)
                Spacer()
                Button("Presets …") { model.send(.presets) }
                    .buttonStyle(PillStyle())
                    .disabled(model.stale || s.busy || model.waiting)
            }
            .frame(height: 28)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
        .frame(width: 290)
    }
}
