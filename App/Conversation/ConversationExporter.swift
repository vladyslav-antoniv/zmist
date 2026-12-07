import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZmistCore

/// ⌘E and «JSON» in history: writes the export where the user chooses.
@MainActor
enum ConversationExporter {
    /// Returns a reason when the export failed; `nil` when saved or cancelled.
    static func export(conversationId: Int64, topic: String, database: AppDatabase, settings: any SettingsStore) async -> String? {
        do {
            let format = try settings.loadSettings().jsonExportFormat
            let data = try await ConversationExport(database: database).json(conversationId: conversationId, format: format)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = (topic.isEmpty ? String(localized: "Conversation") : topic) + ".json"
            guard panel.runModal() == .OK, let url = panel.url else { return nil }
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return String(describing: error)
        }
    }
}

/// The export action for views that do not hold the app's dependencies.
private struct ExportConversationKey: EnvironmentKey {
    static let defaultValue: (@MainActor (Int64, String) async -> String?)? = nil
}

extension EnvironmentValues {
    var exportConversation: (@MainActor (Int64, String) async -> String?)? {
        get { self[ExportConversationKey.self] }
        set { self[ExportConversationKey.self] = newValue }
    }
}
