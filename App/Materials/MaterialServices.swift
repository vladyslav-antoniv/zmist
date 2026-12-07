import AppKit
import SwiftUI
import ZmistCore

/// What the materials screens need, passed down the view tree.
struct MaterialServices {
    let pipeline: IngestionPipeline
    let repository: MaterialRepository
    let sources: SourceDirectory
    let database: AppDatabase
    let folders: MaterialFolders

    @MainActor
    func model(owner: MaterialOwner, spaceId: Int64) -> MaterialsModel {
        MaterialsModel(owner: owner, spaceId: spaceId, pipeline: pipeline, repository: repository)
    }
}

/// Asks before a file's preparation costs more than $0.10 (1.0 spec §3.3).
struct AlertPreparationApproval: PreparationApproval {
    func approve(fileName: String, estimatedCost: Money) async -> Bool {
        await MainActor.run {
            let alert = NSAlert()
            alert.messageText = String(localized: "Prepare «\(fileName)»?")
            alert.informativeText = String(localized: "Describing its pictures and writing its map will cost about \(estimatedCost.formatted). Without it the text is still searched.")
            alert.addButton(withTitle: String(localized: "Prepare"))
            alert.addButton(withTitle: String(localized: "Text only"))
            return alert.runModal() == .alertFirstButtonReturn
        }
    }
}

private struct MaterialServicesKey: EnvironmentKey {
    static let defaultValue: MaterialServices? = nil
}

extension EnvironmentValues {
    var materialServices: MaterialServices? {
        get { self[MaterialServicesKey.self] }
        set { self[MaterialServicesKey.self] = newValue }
    }
}
