import SwiftUI
import UniformTypeIdentifiers
import ZmistCore

/// Screens 18–20: the «reads in full» meter, files with their mode, adding.
struct MaterialsSection: View {
    @State var model: MaterialsModel
    let services: MaterialServices
    let detailedModel: DetailedModel
    @State private var importing = false
    @State private var pasting = false

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            if model.files.isEmpty {
                emptyState
            } else {
                meter
                ForEach(model.files) { file in
                    NavigationLink(value: FileRoute(fileId: file.id ?? 0)) { MaterialRow(file: file, model: model) }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Delete", role: .destructive) { Task { await model.delete(file.id ?? 0) } } }
                }
                Text("Quick ≈ \(QuestionPriceEstimate.quick(readsInFull: model.readsInFullUsed).formatted) · detailed ≈ \(QuestionPriceEstimate.detailed(detailedModel).formatted) (\(detailedModel == .opus ? "Opus" : "Sonnet"))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let problem = model.problem {
                WarningBox {
                    Text(problem)
                    Button("OK") { model.dismissProblem() }
                }
            }
            if case .refused(let needToFree) = model.refusal {
                WarningBox {
                    Text("It does not fit «reads in full». Free \(needToFree.formatted()) tokens: switch off pages or another file.")
                    Button("OK") { model.dismissProblem() }
                }
            }
            HStack {
                Button("Add files") { importing = true }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut("o", modifiers: .command)
                Button("Paste text") { pasting = true }.buttonStyle(SecondaryButtonStyle())
                if model.working { ProgressView().controlSize(.small) }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.add(urls.map { .file($0) }) }
            return true
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.add(urls.map { .file($0) }) }
        }
        .sheet(isPresented: $pasting) {
            PasteTextSheet(left: Budgets.readsInFullTokens - model.readsInFullUsed) { name, text in
                Task { await model.add([.pastedText(name: name, text: text)]) }
            }
        }
        .navigationDestination(for: FileRoute.self) { route in FileDetailView(fileId: route.fileId, services: services) }
        .task { await model.reload() }
    }

    private var meter: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Reads in full")
            HStack {
                Text("\(model.readsInFullUsed.formatted()) of \(Budgets.readsInFullTokens.formatted()) tokens")
                Spacer()
                Text("\(model.readsInFullUsed * 100 / Budgets.readsInFullTokens)%")
            }
            ProgressView(value: Double(min(model.readsInFullUsed, Budgets.readsInFullTokens)), total: Double(Budgets.readsInFullTokens))
                .tint(Color.primary)
        }
    }

    private var emptyState: some View {
        Card(dashed: true) {
            VStack(spacing: Layout.spacing) {
                Image(systemName: "tray.and.arrow.down").font(.title)
                Text("Drop files here").font(.headline)
                Text("PDF, DOCX, PPTX, XLSX, CSV, TXT, MD, code (PY, JS, TS, SWIFT…), JPG, PNG, HEIC · up to 100 MB · up to 50 files")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct FileRoute: Hashable {
    let fileId: Int64
}

private struct MaterialRow: View {
    let file: ZmistCore.Material
    let model: MaterialsModel

    var body: some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.name).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(file.status == .failed ? Color.zmistAccent : .secondary)
                }
                Spacer()
                switch file.status {
                case .processing: ProgressView().controlSize(.small)
                case .failed: Text("Did not open").bold().foregroundStyle(Color.zmistAccent)
                case .ready:
                    Toggle("", isOn: Binding(get: { file.mode == .readsInFull },
                                             set: { on in Task { await model.setMode(on ? .readsInFull : .searched, fileId: file.id ?? 0) } }))
                        .toggleStyle(.switch).tint(Color.zmistAccent).labelsHidden()
                }
            }
        }
    }

    private var subtitle: String {
        switch file.status {
        case .failed: return file.failure ?? ""
        case .processing:
            let step = IngestionStep(rawValue: file.completedStep + 1).map(StepName.text) ?? ""
            return String(localized: "Preparing: \(step)")
        case .ready:
            let weight = file.weightTokens.map { $0.formatted() } ?? "…"
            let mode = file.mode == .readsInFull ? String(localized: "reads in full") : String(localized: "searched")
            guard file.isTableCut, let rows = file.tableRowCount else { return "\(weight) · \(mode)" }
            let cut = String(localized: "only the first \(Budgets.tableMaxRows.formatted()) of \(rows.formatted()) rows")
            return "\(weight) · \(mode) · \(cut)"
        }
    }
}

/// Screen 19: each step named in plain words.
enum StepName {
    static func text(_ step: IngestionStep) -> String {
        switch step {
        case .copied, .registered: String(localized: "copying")
        case .textExtracted: String(localized: "reading the text")
        case .wordIndexed: String(localized: "indexing words")
        case .visualPagesDetected: String(localized: "finding pictures")
        case .described: String(localized: "describing pictures")
        case .counted: String(localized: "counting tokens")
        case .mapped: String(localized: "writing the map")
        case .embedded: String(localized: "building search")
        }
    }
}

/// Screen 23: name, text, live weight.
struct PasteTextSheet: View {
    /// `nil` while what is left of the budget is not known.
    let left: Int?
    let onAdd: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            SectionHeader(title: "Name")
            TextField("Questions for the defense", text: $name).textFieldStyle(.roundedBorder)
            SectionHeader(title: "Text")
            TextEditor(text: $text).frame(minHeight: 200).border(Color(nsColor: .separatorColor))
            // An estimate before adding; the real weight is counted after.
            let estimate = text.count / Budgets.splitCharactersPerToken
            Group {
                if let left {
                    Text("\(text.count.formatted()) characters ≈ \(estimate.formatted()) tokens · \(estimate <= left ? String(localized: "fits in full") : String(localized: "will be searched"))")
                } else {
                    Text("\(text.count.formatted()) characters ≈ \(estimate.formatted()) tokens")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle())
                Button("Add") {
                    onAdd(name.isEmpty ? String(localized: "Pasted text") : name, text)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding()
        .frame(width: Layout.panelWidth)
    }
}
