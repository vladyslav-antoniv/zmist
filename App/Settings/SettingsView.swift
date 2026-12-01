import SwiftUI
import ZmistCore

struct SettingsWindow: View {
    let dependencies: ReadyDependencies
    @State private var model: SettingsModel?

    var body: some View {
        Group {
            if let model {
                SettingsView(model: model)
                    .onChange(of: model.settings.hotkeyHands) { _, hands in dependencies.hotkeys.apply(hands: hands) }
            } else {
                ProgressView()
            }
        }
        .frame(width: Layout.panelWidth)
        .task { if model == nil { model = dependencies.makeSettingsModel() } }
    }
}

/// Screen 17: keys, hotkey hands, daily limit, JSON format, privacy.
struct SettingsView: View {
    let model: SettingsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                if let error = model.loadError ?? model.saveError {
                    WarningBox {
                        Text("Settings could not be read or saved").font(.headline)
                        Text(error).font(.caption)
                    }
                }
                SectionHeader(title: "API keys")
                KeyField(title: "Claude API", model: model.claudeKey, helpURL: ExternalLinks.claudeKeys)
                KeyField(title: "Soniox API", model: model.sonioxKey, helpURL: ExternalLinks.sonioxKeys)
                hotkeys
                SectionHeader(title: "Work tools (read-only)")
                TokenField(title: "Jira and Confluence token", model: model.atlassianToken)
                TokenField(title: "Figma token", model: model.figmaToken)
                Text("Claude reads them for detailed answers in spaces that turn work tools on. Zmist itself never calls these services.")
                    .font(.caption).foregroundStyle(.secondary)
                SectionHeader(title: "Costs")
                Card {
                    HStack {
                        Text("Daily limit")
                        Spacer()
                        Stepper(value: dailyLimitDollars, in: 1...1_000) {
                            Text(model.settings.dailyLimit.formatted).bold()
                        }
                    }
                }
                SectionHeader(title: "Export")
                Card {
                    HStack {
                        Text("JSON format")
                        Spacer()
                        Picker("JSON format", selection: jsonFormat) {
                            Text("Simple").tag(JSONExportFormat.simple)
                            Text("Full").tag(JSONExportFormat.full)
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }
                SectionHeader(title: "Screenshots")
                Card {
                    Toggle(isOn: includesZmist) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Include Zmist's panel")
                            Text("Off: a whole-screen screenshot leaves Zmist's own windows out.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch).tint(Color.zmistAccent)
                }
                SectionHeader(title: "Privacy")
                Card {
                    Toggle("Keep conversation history", isOn: keepsHistory)
                        .toggleStyle(.switch).tint(Color.zmistAccent)
                }
            }
            .padding()
        }
        .navigationTitle("Settings")
    }

    private var hotkeys: some View {
        Group {
            SectionHeader(title: "Hotkeys")
            Picker("Hotkeys", selection: hands) {
                Text("Both hands").tag(HotkeyHands.both)
                Text("Right").tag(HotkeyHands.right)
                Text("Left").tag(HotkeyHands.left)
            }
            .pickerStyle(.segmented).labelsHidden()
            HotkeyRow(title: "Quick answer", action: .quickAnswer, hands: model.settings.hotkeyHands)
            HotkeyRow(title: "Detailed answer", action: .detailedAnswer, hands: model.settings.hotkeyHands)
            HotkeyRow(title: "Screenshot", action: .fullScreenshot, hands: model.settings.hotkeyHands)
        }
    }

    private var hands: Binding<HotkeyHands> {
        Binding(get: { model.settings.hotkeyHands }, set: { model.setHotkeyHands($0) })
    }

    private var jsonFormat: Binding<JSONExportFormat> {
        Binding(get: { model.settings.jsonExportFormat }, set: { model.setJSONExportFormat($0) })
    }

    private var includesZmist: Binding<Bool> {
        Binding(get: { model.settings.screenshotIncludesZmist }, set: { model.setScreenshotIncludesZmist($0) })
    }

    private var keepsHistory: Binding<Bool> {
        Binding(get: { model.settings.keepsHistory }, set: { model.setKeepsHistory($0) })
    }

    private var dailyLimitDollars: Binding<Int> {
        Binding(get: { Int(model.settings.dailyLimit.dollars) }, set: { model.setDailyLimit(dollars: $0) })
    }
}

private struct HotkeyRow: View {
    let title: LocalizedStringKey
    let action: HotkeyAction
    let hands: HotkeyHands

    var body: some View {
        Card {
            HStack {
                Text(title)
                Spacer()
                Text(HotkeyTable.combos(for: action, hands: hands).map(\.displayText).joined(separator: " · "))
                    .font(.body.bold().monospaced())
            }
        }
    }
}
