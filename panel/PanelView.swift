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
    /// Ansicht „Presets“ statt der Fotos
    @Published var presets = false
    /// per Tastenkürzel ausgeblendet, läuft aber weiter
    @Published var away = false
    /// nil = kein Tastenkürzel
    @Published var shortcut: Shortcut? = .standard
    /// wartet auf die Tasten für ein neues Kürzel
    @Published var recording = false
    @Published var refused = ""
    /// Tastatur für die Auswahl des Kürzels holen
    var grabKeys: () -> Void = {}
    var keep: (Shortcut?) -> Void = { _ in }
    @Published var first = ""
    @Published var last = ""
    /// Name merken und Presets installieren
    var save: (String, String) -> Void = { _, _ in }
    /// Schalter der Einstellungen, z. B. "startCheck=0"
    var set: (String) -> Void = { _ in }
    /// Tastatur an Lightroom zurückgeben
    var release: () -> Void = {}
    var toggle: () -> Void = {}
    var send: (Command) -> Void = { _ in }
    /// Story für die Auswahl an- oder ausschalten
    var assign: (String) -> Void = { _ in }
    var close: () -> Void = {}

    var idle: Bool { !state.busy && !stale && !waiting }

    private func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    var nameChanged: Bool { trim(first) != state.firstName || trim(last) != state.lastName }
    var canInstall: Bool { idle && !trim(first).isEmpty && !trim(last).isEmpty && (state.pending > 0 || nameChanged) }

    /// neuer Stand vom Plugin
    func show(_ new: PanelState) {
        let asked = !new.page.isEmpty && new.page != state.page
        state = new
        if asked { away = false; openPresets() }
    }

    func openPresets() {
        first = state.firstName
        last = state.lastName
        presets = true
        if compact { toggle() }
    }
    func closePresets() {
        presets = false
        recording = false
        release()
    }
    func record() {
        if recording { return stopRecording() }
        refused = ""
        recording = true
        grabKeys()
    }
    func stopRecording() {
        guard recording else { return }
        recording = false
        release()
    }
    /// Tasten beim Auswählen; false = gehört nicht hierher
    func press(_ input: @autoclosure () -> Shortcut.Input) -> Bool {
        guard recording else { return false }
        switch input() {
        case .refuse(let why): refused = why
        case .cancel: stopRecording()
        case .remove: choose(nil)
        case .use(let s): choose(s)
        }
        return true
    }
    private func choose(_ s: Shortcut?) {
        shortcut = s
        keep(s)
        stopRecording()
    }
    func install() {
        guard canInstall else { return }
        save(trim(first), trim(last))
        release()
    }

    var canApply: Bool { state.change > 0 && !state.busy && !stale && !waiting }

    var canLook: Bool { state.fresh > 0 && !state.busy && !stale && !waiting }

    var canAssign: Bool { state.total > 0 && !state.busy && !stale && !waiting }

    /// erst, wenn jedes ausgewählte Foto eine Story hat, und nur ein Export gleichzeitig
    var canExport: Bool { canAssign && state.noStory == 0 && state.export.isEmpty }

    /// Name des Export-Presets, und ob es noch da ist
    var exportName: String { presetName(state.exportPreset) }
    var exportKnown: Bool { state.exportPresets.contains(state.exportPreset) }
    func presetName(_ id: String) -> String { id.split(separator: "/").last.map(String.init) ?? "" }
    /// Ordner in der Reihenfolge des Plugins
    var exportFolders: [String] {
        state.exportPresets.reduce(into: []) { let f = folder($1); if !$0.contains(f) { $0.append(f) } }
    }
    func folder(_ id: String) -> String { id.split(separator: "/").first.map(String.init) ?? "" }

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
/// WNE-Gold #e3bc65
private let gold = Color(.sRGB, red: 0xe3 / 255, green: 0xbc / 255, blue: 0x65 / 255)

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
            if model.compact { small } else if model.presets { presetPage } else { full }
        }
        .background(RoundedRectangle(cornerRadius: 12).fill(night.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private var lookHelp: String {
        model.state.fresh > 0
            ? "Wendet das Preset WNE farbe und die Rauschreduzierung auf \(model.state.fresh == 1 ? "1 unbearbeitetes Foto" : "\(model.state.fresh) unbearbeitete Fotos") an. Schon bearbeitete bleiben, wie sie sind. Rückgängig in einem Schritt"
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
                .help(lookHelp).accessibilityLabel("Farbe und Rauschreduzierung anwenden")
            }
            if !model.stale && (s.presetIcon == "warn" || s.presetIcon == "error") {
                Button { model.openPresets() } label: {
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
                Text(s.examples ? "Stories (Beispiele)" : "Stories").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                    .help(s.examples ? "Erfundene Beispiele, noch keine eigene Liste. Ein Klick schreibt ihre Stichwörter trotzdem in die Fotos." : "")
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
                // ohne Namen im Dateinamen kein Export: gleich dorthin, wo er fehlt
                Button { if s.nameMissing { model.openPresets() } else { model.send(.export) } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                        Text(exportText).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillStyle())
                .disabled(!model.canExport)
                .help(s.noStory > 0 ? "Erst jedem ausgewählten Foto eine Story zuweisen" : "Exportiert die ausgewählten Fotos mit dem Preset \(model.exportName)")
                // nur nennen, wenn es nicht das übliche ist
                if s.exportPreset != "" && s.exportPreset != "WNE/WNE Social Media" {
                    Text("mit \(model.exportName)").font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            } else {
                Text(s.storyNote).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)).lineLimit(2)
            }
        }
    }

    /// wer hier exportiert: sein Name steht in jedem Dateinamen
    private var person: some View {
        let s = model.state
        let initials = String(s.firstName.prefix(1) + s.lastName.prefix(1)).uppercased()
        return Button(action: model.openPresets) {
            HStack(spacing: 6) {
                if s.nameMissing || initials.isEmpty {
                    Image(systemName: "person.crop.circle.badge.exclamationmark").font(.system(size: 14))
                    Text("Name fehlt").font(.system(size: 11, weight: .semibold))
                } else {
                    Text(initials).font(.system(size: 9, weight: .bold)).foregroundColor(night)
                        .frame(width: 20, height: 20).background(Circle().fill(gold))
                }
            }
            .foregroundColor(gold).frame(height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.leading, 8)
        // solange nichts bekannt ist, auch nichts behaupten
        .opacity(s.nameMissing || !initials.isEmpty ? 1 : 0)
        .disabled(model.presets || model.stale)
        .help(s.nameMissing ? "Bitte deinen Namen eintragen" : s.firstName + " " + s.lastName + ": steht in jedem exportierten Dateinamen. Klicken zum Ändern")
        .accessibilityLabel(s.nameMissing ? "Name fehlt" : s.firstName + " " + s.lastName)
    }

    private func option(_ label: String, _ key: String, _ on: Bool) -> some View {
        Button { model.set(key + (on ? "=0" : "=1")) } label: {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 14)).foregroundColor(on ? gold : .white.opacity(0.45))
                Text(label).font(.system(size: 12)).foregroundColor(.white.opacity(0.9)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!model.idle)
        .accessibilityLabel(label + (on ? ", an" : ", aus"))
    }

    // Auswahl des Export-Presets in kleinen Teilen: ältere Compiler geben sonst auf
    private func exportItem(_ id: String) -> some View {
        let name: String = model.presetName(id)
        return Button { model.set("exportPreset=" + id) } label: {
            if id == model.state.exportPreset { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }

    private func exportSection(_ folder: String) -> some View {
        let title: String = folder == "User Presets" ? "Benutzervorgaben" : folder
        let ids: [String] = model.state.exportPresets.filter { model.folder($0) == folder }
        return Section(title) {
            ForEach(ids, id: \.self) { id in exportItem(id) }
        }
    }

    private var exportLabel: some View {
        HStack(spacing: 6) {
            Text(model.exportName).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.5))
        }
        .font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
        .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
    }

    private var exportMenu: some View {
        Menu {
            ForEach(model.exportFolders, id: \.self) { folder in exportSection(folder) }
        } label: { exportLabel }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.18), lineWidth: 1))
    }

    /// welches Preset der Export-Knopf nimmt
    private var exportChoice: some View {
        let missing: String = model.folder(model.state.exportPreset) == "WNE" ? "Noch nicht installiert" : "Nicht gefunden, bitte ein anderes wählen"
        return VStack(alignment: .leading, spacing: 6) {
            Text("Export-Knopf").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
            exportMenu
                .disabled(!model.idle || model.state.exportPresets.isEmpty)
                .help("Mit diesem Preset exportiert der Knopf unter den Stories")
                .accessibilityLabel("Export-Preset: " + model.exportName)
            if !model.exportKnown {
                Text(missing).font(.system(size: 11)).foregroundColor(gold)
            }
        }
    }

    private var keyText: String { model.recording ? "Tasten drücken …" : model.shortcut?.text ?? "Keins" }
    private var keyHint: String {
        if !model.refused.isEmpty && model.recording { return model.refused }
        return model.recording ? "⌫ entfernt es, esc bricht ab" : "Blendet die Leiste ein und aus"
    }

    /// Tastenkürzel zum Ein- und Ausblenden
    private var keyChoice: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Tastenkürzel").font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                Spacer(minLength: 4)
                Button(action: model.record) {
                    Text(keyText).font(.system(size: 12, weight: .medium)).foregroundColor(model.recording ? gold : .white.opacity(0.9))
                        .lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.recording ? gold : Color.white.opacity(0.18), lineWidth: 1))
                .help("Klicken und die neuen Tasten drücken")
                .accessibilityLabel("Tastenkürzel ändern: " + keyText)
            }
            Text(keyHint).font(.system(size: 11)).lineLimit(1)
                .foregroundColor(model.recording && !model.refused.isEmpty ? gold : .white.opacity(0.6))
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Brand()
            person
            Spacer(minLength: 4)
            if !model.state.pluginAction.isEmpty && !model.stale {
                Button { model.send(.update) } label: {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 14)).foregroundColor(gold)
                        .frame(width: 22, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!model.idle)
                .help(model.state.pluginNote + ". Klicken zum " + (model.state.pluginAction == "Installieren" ? "Installieren" : "Herunterladen"))
                .accessibilityLabel(model.state.pluginNote)
            }
            IconButton(icon: "chevron.up", label: "Leiste einklappen", action: { if model.presets { model.closePresets() }; model.toggle() })
            IconButton(icon: "xmark", label: model.shortcut.map { "Leiste schließen (\($0.text) blendet sie nur aus)" } ?? "Leiste schließen", action: model.close)
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.plain).font(.system(size: 12)).foregroundColor(.white)
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.18), lineWidth: 1))
            .onSubmit { model.install() }
            .accessibilityLabel(label)
    }

    private var installText: String {
        let s = model.state
        if s.busy || model.waiting { return "Moment …" }
        if s.pending > 0 { return s.pending == 1 ? "1 Preset installieren" : "\(s.pending) Presets installieren" }
        return model.nameChanged ? "Name übernehmen" : "Installieren"
    }

    /// Presets und Name, früher ein eigenes Fenster
    private var presetPage: some View {
        let s = model.state
        let icon = symbol(model.stale ? "wait" : s.presetIcon)
        return VStack(alignment: .leading, spacing: 10) {
            header
            Button(action: model.closePresets) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("Einstellungen").font(.system(size: 13, weight: .semibold))
                    Spacer()
                }
                .foregroundColor(.white.opacity(0.9)).frame(height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Zurück zu den Fotos").accessibilityLabel("Zurück zu den Fotos")
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: icon.0).foregroundColor(icon.1).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.stale ? "Lightroom antwortet nicht" : s.presetHead.isEmpty ? s.presetText : s.presetHead)
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
                    Text(s.presetSub).font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                        .lineLimit(2, reservesSpace: true).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !s.presetNote.isEmpty {
                Text(s.presetNote).font(.system(size: 11)).foregroundColor(.white.opacity(0.8)).lineLimit(5).help(s.presetNote)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    field("Vorname", $model.first)
                    field("Nachname", $model.last)
                }
                Text(s.fileName.isEmpty || model.nameChanged ? "Kommt in jeden exportierten Dateinamen" : "Im Dateinamen: \(s.fileName)")
                    .font(.system(size: 11)).foregroundColor(.white.opacity(0.6)).lineLimit(1)
            }
            HStack(spacing: 8) {
                Button(installText, action: model.install)
                    .buttonStyle(PillStyle(primary: true)).disabled(!model.canInstall)
                    .help("Eigene Presets bleiben unberührt, ersetzte WNE-Presets werden gesichert")
                Button("Neu prüfen") { model.send(.refresh) }
                    .buttonStyle(PillStyle()).disabled(!model.idle)
                    .help("Sieht sofort auf GitHub nach neuen Presets")
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            VStack(alignment: .leading, spacing: 0) {
                Text("Beim Start von Lightroom").font(.system(size: 12, weight: .semibold)).foregroundColor(.white).padding(.bottom, 4)
                option("Leiste einblenden", "panelAtStart", s.panelAtStart)
                option("Neue Presets und Versionen melden", "startCheck", s.startCheck)
            }
            if !s.exportPreset.isEmpty {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                exportChoice
            }
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            keyChoice
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            if !s.pluginNote.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill").foregroundColor(gold).font(.system(size: 12))
                    Text(s.pluginNote).font(.system(size: 11)).foregroundColor(.white.opacity(0.9)).lineLimit(2)
                    Spacer()
                    if !s.pluginAction.isEmpty {
                        Button(s.pluginAction) { model.send(.update) }.buttonStyle(PillStyle()).disabled(!model.idle)
                    }
                }
                .frame(height: 28)
            }
            Text([s.source, s.version.isEmpty ? "" : "Plugin \(s.version)"].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 10)).foregroundColor(.white.opacity(0.45)).lineLimit(2)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
        .frame(width: 290)
    }

    private var full: some View {
        let s = model.state
        let main = symbol(model.stale ? "wait" : s.icon)
        let preset = symbol(model.stale ? "wait" : s.presetIcon)
        return VStack(alignment: .leading, spacing: 10) {
            header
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
                    Text(s.fresh > 0 ? "Farbe + Rauschreduzierung (\(s.fresh))" : "Farbe + Rauschreduzierung").lineLimit(1)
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
                Button { model.openPresets() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 14)).foregroundColor(.white.opacity(0.75))
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(model.stale).opacity(model.stale ? 0.4 : 1)
                .help("Einstellungen: Name, Presets und Updates").accessibilityLabel("Einstellungen: Name, Presets und Updates")
            }
            .frame(height: 28)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
        .frame(width: 290)
    }
}
