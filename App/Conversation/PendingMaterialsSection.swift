import SwiftUI
import ZmistCore

/// Screen 5 «Add to this conversation»: files and pasted text that join the
/// conversation when recording starts (1.0 spec §3.9).
struct PendingMaterialsSection: View {
    let pending: PendingMaterials
    /// What the space's «reads in full» files leave of the budget; `nil` until known.
    let budgetLeft: Int?
    @State private var importing = false
    @State private var pasting = false

    var body: some View {
        SectionHeader(title: "Add to this conversation")
        ForEach(pending.items) { item in
            Card {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.source.displayName).lineLimit(1)
                        Text("Joins when recording starts · this conversation only").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { pending.remove(item.id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove")
                }
            }
        }
        Card(dashed: true) {
            HStack {
                Spacer()
                Button("Add files") { importing = true }.buttonStyle(.link)
                Text("·").foregroundStyle(.secondary)
                Button("Paste text") { pasting = true }.buttonStyle(.link)
                Spacer()
            }
            .foregroundStyle(Color.zmistAccent)
        }
        .dropDestination(for: URL.self) { urls, _ in
            pending.add(urls.map { .file($0) })
            return true
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            pending.add(urls.map { .file($0) })
        }
        .sheet(isPresented: $pasting) {
            PasteTextSheet(left: budgetLeft) { name, text in pending.add([.pastedText(name: name, text: text)]) }
        }
        if let refusal = pending.refusal {
            Text(refusal).font(.caption).foregroundStyle(Color.zmistAccent)
        }
    }
}
