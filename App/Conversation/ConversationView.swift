import AppKit
import SwiftUI
import ZmistCore

/// Screen 6 «During a call», and a past conversation read back.
struct ConversationView: View {
    @Bindable var model: ConversationModel
    @State private var showsCosts = false
    @State private var stoppedNotice = false
    @State private var droppedFiles: MaterialsModel?
    @State private var dropTargeted = false
    @State private var exportProblem: String?
    @Environment(\.exportConversation) private var exportConversation
    @Environment(\.materialServices) private var services

    private func export() {
        guard let exportConversation, let id = model.conversation.id else { return }
        Task { exportProblem = await exportConversation(id, model.conversation.topic) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(model.problems, id: \.self) { problem in
                ProblemBanner(problem: problem).padding(.horizontal).padding(.top, 6)
            }
            if let droppedFiles, !droppedFiles.files.isEmpty || droppedFiles.problem != nil {
                ConversationFilesStrip(model: droppedFiles).padding(.horizontal).padding(.top, 6)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: Layout.spacing) {
                        if let afterCall = model.afterCall, !model.isRecording {
                            AfterCallView(model: afterCall, onExport: export)
                            if let exportProblem { Text(exportProblem).font(.caption).foregroundStyle(Color.zmistAccent) }
                        }
                        ForEach(timeline) { item in
                            switch item.content {
                            case .message(let message) where message.kind == .quickAnswer || message.kind == .detailedAnswer:
                                StoredAnswerView(message: message)
                            case .message(let message):
                                MessageBubble(message: message, otherSideLabel: model.otherSideLabel)
                            case .card(let card):
                                AnswerCardView(card: card) { detailedModel in
                                    Task { await model.answers?.handle(card.againPress(detailedModel: detailedModel)) }
                                }
                            }
                        }
                        ForEach(model.liveLines, id: \.speaker) { line in
                            LiveBubble(line: line, otherSideLabel: model.otherSideLabel)
                        }
                        if let answers = model.answers { LimitBanner(answers: answers) }
                        if stoppedNotice {
                            Text("Answer stopped · Esc").font(.caption).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding()
                }
                .onChange(of: timeline.count) { proxy.scrollTo("bottom") }
                .onChange(of: model.liveLines) { proxy.scrollTo("bottom") }
                .onChange(of: model.answers?.cards.last?.text) { proxy.scrollTo("bottom") }
            }
            if let error = model.loadError {
                Text(error).font(.caption).foregroundStyle(Color.zmistAccent)
            }
            if let pending = model.pendingImage {
                PendingImageStrip(image: pending) { model.discardPendingImage() }.padding(.horizontal)
            }
            InputBar(model: model)
        }
        .navigationTitle(model.conversation.topic.isEmpty ? String(localized: "Conversation") : model.conversation.topic)
        .toolbar {
            ToolbarItem {
                Button { showsCosts.toggle() } label: { MeterPill(model: model) }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showsCosts) { CostsView(model: model) }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Layout.cardCorner)
                    .strokeBorder(Color.zmistAccent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .overlay(Text("Drop to add to this conversation").font(.headline).padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor))))
                    .padding(6)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let droppedFiles else { return false }
            Task { await droppedFiles.add(urls.map { .file($0) }) }
            return true
        } isTargeted: { dropTargeted = $0 }
        .onPasteCommand(of: [.png, .jpeg, .tiff, .heic]) { providers in
            guard let services, let provider = providers.first else { return }
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                guard let data, let pending = try? PendingImageMaker.make(fromData: data) else { return }
                Task { @MainActor in await model.attachImage(pending, kind: .pastedImage, saveTo: services.folders) }
            }
        }
        .onExitCommand {
            model.answers?.stopAll()
            stoppedNotice = true
        }
        .task {
            if droppedFiles == nil, let services, let id = model.conversation.id {
                let files = services.model(owner: .conversation(id), spaceId: model.conversation.spaceId)
                droppedFiles = files
                await files.reload()
            }
            if !model.isRecording { await model.loadHistory() }
            await model.answers?.refreshLimit()
        }
    }

    private var timeline: [ChatItem] {
        let messages = model.messages.map { ChatItem(id: "m\($0.id ?? 0)-\($0.startedAt.timeIntervalSince1970)-\($0.text.count)", date: $0.startedAt, content: .message($0)) }
        let cards = (model.answers?.cards ?? []).map { ChatItem(id: $0.id.uuidString, date: $0.createdAt, content: .card($0)) }
        return (messages + cards).sorted { $0.date < $1.date }
    }
}

/// Screen 8: the image waiting for the next answer.
private struct PendingImageStrip: View {
    let image: PendingImage
    let onRemove: () -> Void

    var body: some View {
        HStack {
            if let thumbnail = NSImage(data: image.reduced.jpeg) {
                Image(nsImage: thumbnail).resizable().scaledToFit().frame(height: 48).clipShape(RoundedRectangle(cornerRadius: 6))
            }
            Text("Goes with the next answer").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button { onRemove() } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
        }
    }
}

/// Screens 9 and 27: files dropped into this conversation, with their state.
private struct ConversationFilesStrip: View {
    let model: MaterialsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(model.files) { file in
                Card {
                    HStack {
                        Image(systemName: "doc")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name).lineLimit(1)
                            Text(state(file)).font(.caption).foregroundStyle(file.status == .failed ? Color.zmistAccent : .secondary)
                        }
                        Spacer()
                        if file.status == .processing { ProgressView().controlSize(.small) }
                    }
                }
            }
            if let problem = model.problem { Text(problem).font(.caption).foregroundStyle(Color.zmistAccent) }
        }
    }

    private func state(_ file: ZmistCore.Material) -> String {
        switch file.status {
        case .processing:
            let step = IngestionStep(rawValue: file.completedStep + 1).map(StepName.text) ?? ""
            return String(localized: "Preparing: \(step) · answers already see its text")
        case .ready: return file.mode == .readsInFull ? String(localized: "only this conversation · reads in full") : String(localized: "only this conversation · searched")
        case .failed: return file.failure ?? ""
        }
    }
}

struct ChatItem: Identifiable {
    enum Content {
        case message(StoredMessage)
        case card(AnswerCard)
    }

    let id: String
    let date: Date
    let content: Content
}

private struct MessageBubble: View {
    let message: StoredMessage
    let otherSideLabel: String

    var body: some View {
        switch message.speaker {
        case .me:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(10)
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .background(RoundedRectangle(cornerRadius: Layout.cardCorner).fill(Color.primary))
                    .textSelection(.enabled)
            }
        case nil where message.kind == .typedQuestion:
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: Layout.cardCorner).strokeBorder(Color.primary.opacity(0.3)))
            }
        case .them, nil:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(otherSideLabel).font(.caption.bold()).foregroundStyle(.secondary)
                    Text(message.text).textSelection(.enabled)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Layout.cardCorner).fill(Color.secondary.opacity(0.12)))
                Spacer(minLength: 40)
            }
        }
    }
}

/// The words being spoken right now: gray and italic until final.
private struct LiveBubble: View {
    let line: LiveUtterance
    let otherSideLabel: String

    var body: some View {
        HStack {
            if line.speaker == .me { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 2) {
                if line.speaker == .them { Text(otherSideLabel).font(.caption.bold()).foregroundStyle(.secondary) }
                Text(line.text).italic().foregroundStyle(.secondary)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: Layout.cardCorner).fill(Color.secondary.opacity(0.08)))
            if line.speaker == .them { Spacer(minLength: 40) }
        }
    }
}

/// "● 18:05 · $0.27": time recorded and money spent; red from 80 % of the daily limit.
struct MeterPill: View {
    let model: ConversationModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 6) {
                Circle().fill(model.isRecording ? Color.zmistAccent : Color.secondary).frame(width: 8, height: 8)
                Text("\(ElapsedFormat.text(model.elapsed(at: context.date))) · \(model.totalCost(at: context.date)?.formatted ?? "…")")
                    .monospacedDigit()
                    .foregroundStyle(overLimitWarning ? Color.zmistAccent : .secondary)
            }
        }
    }

    private var overLimitWarning: Bool {
        guard let state = model.answers?.limitState else { return false }
        return state != .normal
    }
}

enum ElapsedFormat {
    /// `18:05`, or `1:02:03` past an hour.
    static func text(_ duration: Duration) -> String {
        let total = Int(duration.seconds)
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

/// Enter asks for a quick answer, ⌘Enter for a detailed one.
private struct InputBar: View {
    @Bindable var model: ConversationModel

    var body: some View {
        HStack {
            TextField("Write to Zmist…", text: $model.draft)
                .textFieldStyle(.plain)
                .onSubmit { Task { await model.askTyped(.quick) } }
            Text("Enter · ⌘Enter").foregroundStyle(.secondary).font(.callout)
            Button("Detailed") { Task { await model.askTyped(.detailed) } }
                .keyboardShortcut(.return, modifiers: .command)
                .hidden()
                .frame(width: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Layout.cardCorner).strokeBorder(Color(nsColor: .separatorColor)))
        .padding()
        .disabled(model.answers == nil)
    }
}

/// One banner per problem; the recording continues (screen 11).
struct ProblemBanner: View {
    let problem: RecordingProblem

    var body: some View {
        WarningBox {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.caption) }
        }
    }

    private var title: LocalizedStringKey {
        switch problem {
        case .transcriptionReconnecting: "Connection to Soniox lost — reconnecting. Audio is kept."
        case .transcription(.missingKey), .transcription(.invalidKey): "The Soniox key does not work. Recording continues without text."
        case .transcription(.balanceEmpty): "The Soniox balance is empty. Recording continues without text."
        case .transcription: "Soniox stopped transcribing."
        case .audioLost: "Part of the audio was lost during a long outage."
        case .storage: "Zmist could not save part of the conversation."
        case .audioCapture(.them, _): "Zmist cannot hear the other side."
        case .audioCapture: "Zmist cannot hear the microphone."
        case .backgroundRequest: "A background request to Claude failed. Answers still work."
        case .screenshot: "The screenshot failed. Check «Screen & System Audio Recording» in System Settings."
        case .materialNotAdded(let name, _): "«\(name)» did not join this conversation."
        case .otherSideSilent: "Zmist hears nothing from the other side. Check that the call is on and its sound plays on this Mac."
        case .echo: "The other side's words come back through your microphone. Put on headphones."
        case .shareAWindow: "Share a window, not the whole screen: Zmist cannot hide from screen sharing."
        }
    }

    private var detail: String? {
        switch problem {
        case .transcription(.rejected(let reason)), .transcription(.serviceUnavailable(let reason)): reason
        case .storage(let reason), .audioCapture(_, let reason), .backgroundRequest(let reason), .screenshot(let reason),
             .materialNotAdded(_, let reason): reason
        default: nil
        }
    }
}
