import SwiftUI
import ZmistCore

/// One API key: paste, "Check", and what the check said (screens 1 and 17).
struct KeyField: View {
    let title: LocalizedStringKey
    @Bindable var model: KeyEntryModel
    let helpURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: title)
            SecureField(text: $model.draft) {
                Text(model.savedKeyMask ?? String(localized: "Paste the key (⌘V)"))
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit { Task { await model.checkDraft() } }
            HStack {
                if let helpURL {
                    Link("How to get a key →", destination: helpURL).foregroundStyle(Color.zmistAccent).font(.callout)
                }
                Spacer()
                checkStatus
            }
            if let error = model.saveError {
                Text("The Keychain refused to save the key: \(String(describing: error))")
                    .font(.caption).foregroundStyle(Color.zmistAccent)
            }
        }
    }

    @ViewBuilder private var checkStatus: some View {
        switch model.checkState {
        case .checking:
            ProgressView().controlSize(.small)
        case .finished(.works):
            StatusLabel(text: "Works", tone: .good)
        case .finished(.invalid):
            StatusLabel(text: "Key not accepted", tone: .bad)
        case .finished(.couldNotCheck):
            HStack {
                StatusLabel(text: "Could not check — no answer", tone: .bad)
                checkButton
            }
        case .notChecked:
            if model.draft.isEmpty, model.savedKeyMask != nil {
                StatusLabel(text: "Saved", tone: .good)
            } else {
                checkButton
            }
        }
    }

    private var checkButton: some View {
        Button("Check") { Task { await model.checkDraft() } }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(model.draft.isEmpty)
    }
}
