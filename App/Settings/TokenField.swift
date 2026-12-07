import SwiftUI
import ZmistCore

/// A work-tool token on screen 17: paste and save, or remove. No check.
struct TokenField: View {
    let title: LocalizedStringKey
    @Bindable var model: TokenEntryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: title)
            HStack {
                SecureField(text: $model.draft) {
                    Text(model.savedMask ?? String(localized: "Paste the token (⌘V)"))
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.save() }
                Button("Save") { model.save() }.buttonStyle(SecondaryButtonStyle()).disabled(model.draft.isEmpty)
                if model.savedMask != nil {
                    Button("Remove") { model.remove() }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
                }
            }
            if let problem = model.problem {
                Text("The Keychain refused: \(String(describing: problem))").font(.caption).foregroundStyle(Color.zmistAccent)
            }
        }
    }
}
