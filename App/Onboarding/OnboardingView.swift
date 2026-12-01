import SwiftUI
import ZmistCore

/// Screens 1 and 2: first launch in three steps.
struct OnboardingView: View {
    @State var model: OnboardingModel
    let spaces: SpacesListModel
    let onFinished: () -> Void
    @State private var finishError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            HStack {
                Text("Welcome").font(.title3.bold())
                Spacer()
                Text("Step \(model.step.rawValue) of \(OnboardingStep.count)").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.spacing) {
                    switch model.step {
                    case .permissions:
                        PermissionsSection(model: model)
                    case .keys:
                        PermissionsSection(model: model)
                        KeyField(title: "Claude API", model: model.claudeKey, helpURL: ExternalLinks.claudeKeys)
                        KeyField(title: "Soniox API", model: model.sonioxKey, helpURL: ExternalLinks.sonioxKeys)
                    case .firstSpace:
                        FirstSpaceSection(spaces: spaces, onCreated: finish)
                    }
                }
            }
            if let finishError {
                Text(finishError).font(.caption).foregroundStyle(Color.zmistAccent)
            }
            footer
        }
        .padding()
        .task { await model.requestAudioPermissions() }
    }

    @ViewBuilder private var footer: some View {
        HStack {
            Spacer()
            switch model.step {
            case .permissions:
                Button("Check again") { Task { await model.refreshPermissions() } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Next") { model.goNext() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canGoNext)
            case .keys:
                Button("Back") { model.goBack() }.buttonStyle(SecondaryButtonStyle())
                Button("Next") { model.goNext() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canGoNext)
            case .firstSpace:
                Button("Back") { model.goBack() }.buttonStyle(SecondaryButtonStyle())
                Button("Skip") { finish() }.buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func finish() {
        do {
            try model.finish()
            onFinished()
        } catch {
            finishError = String(describing: error)
        }
    }
}

enum ExternalLinks {
    static let claudeKeys = URL(string: "https://console.anthropic.com/settings/keys")
    static let sonioxKeys = URL(string: "https://console.soniox.com")
    static let anthropicBilling = URL(string: "https://console.anthropic.com/settings/billing")
}
