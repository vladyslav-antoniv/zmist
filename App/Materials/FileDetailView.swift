import AppKit
import SwiftUI
import ZmistCore

/// Screens 21 «File — pages» and 22 «File — map»: what the models see.
struct FileDetailView: View {
    let fileId: Int64
    let services: MaterialServices
    @State private var tab = 0
    @State private var pages: [Page] = []
    @State private var map: FileMap?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                Picker("", selection: $tab) {
                    Text("Pages").tag(0)
                    Text("Map").tag(1)
                }
                .pickerStyle(.segmented).labelsHidden()
                if let problem { Text(problem).font(.caption).foregroundStyle(Color.zmistAccent) }
                if tab == 0 {
                    ForEach(pages) { page in PageRow(page: page, services: services) { await load() } }
                } else if let map {
                    Text(map.fileLine).font(.headline)
                    SectionHeader(title: "Sections")
                    Text(map.sectionLines).textSelection(.enabled)
                    SectionHeader(title: "Pages")
                    Text(map.pageLines).font(.callout).textSelection(.enabled)
                } else {
                    Text("No map yet.").foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .navigationTitle(String(localized: "\(pages.count) pages"))
        .task { await load() }
    }

    private func load() async {
        do {
            pages = try await services.repository.pages(fileId: fileId)
            map = try await services.repository.map(fileId: fileId)
            problem = nil
        } catch {
            problem = String(describing: error)
        }
    }
}

private struct PageRow: View {
    let page: Page
    let services: MaterialServices
    let onChange: () async -> Void
    @State private var expanded = false
    @State private var editing = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Button { expanded.toggle(); editing = page.description ?? "" } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("p. \(page.number) · \(page.isVisual ? String(localized: "text and picture") : String(localized: "text"))")
                            Text(weightText).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(page.enabled ? 1 : 0.5)
                if expanded { details }
            }
        }
    }

    private var weightText: String {
        let text = page.weightTokens.map { String(localized: "\($0) tokens") } ?? "…"
        return page.isVisual ? text + String(localized: " + picture") : text
    }

    @ViewBuilder private var details: some View {
        if let path = page.imagePath, let image = NSImage(contentsOf: services.sources.imageURL(path)) {
            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 200)
        }
        if page.isVisual {
            SectionHeader(title: "Description")
            TextEditor(text: $editing).frame(minHeight: 60).border(Color(nsColor: .separatorColor))
            HStack {
                Button("Fix") { act { try await services.pipeline.updateDescription(pageId: page.id ?? 0, text: editing) } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Describe again") { act { try await services.pipeline.redescribe(pageId: page.id ?? 0) } }
                    .buttonStyle(SecondaryButtonStyle())
                if busy { ProgressView().controlSize(.small) }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(Color.zmistAccent) }
        } else {
            Text(page.text).font(.callout).lineLimit(8).textSelection(.enabled)
        }
        Toggle("Use this page", isOn: Binding(get: { page.enabled }, set: { on in
            act { try await services.repository.setPage(page.id ?? 0, enabled: on) }
        }))
        .toggleStyle(.switch).tint(Color.zmistAccent)
    }

    private func act(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await work()
                problem = nil
            } catch {
                problem = String(describing: error)
            }
            await onChange()
        }
    }
}
