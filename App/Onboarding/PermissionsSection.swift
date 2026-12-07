import SwiftUI
import ZmistCore

/// The two audio permissions with their state, and what to do when one is missing.
struct PermissionsSection: View {
    let model: OnboardingModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        SectionHeader(title: "Permissions")
        PermissionRow(title: "Microphone", hint: "without it Zmist cannot hear you", state: model.microphone)
        PermissionRow(title: "Other apps' audio", hint: "without it Zmist cannot hear the other side", state: model.systemAudio)
        if model.microphone == .denied {
            WarningBox {
                Text("macOS did not give access to the microphone").font(.headline)
                Text("Open System Settings → Privacy & Security → Microphone and turn on «Zmist».")
                Button("Open settings →") { openURL(PermissionSettingsLink.url(for: .microphone)) }
                    .buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        }
        if model.systemAudio == .denied {
            WarningBox {
                Text("macOS did not give access to audio").font(.headline)
                Text("Open System Settings → Privacy & Security → Screen & System Audio Recording and turn on «Zmist».")
                Button("Open settings →") { openURL(PermissionSettingsLink.url(for: .systemAudio)) }
                    .buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        }
    }
}

private struct PermissionRow: View {
    let title: LocalizedStringKey
    let hint: LocalizedStringKey
    let state: PermissionState

    var body: some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if state != .granted {
                        Text(hint).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                switch state {
                case .granted: StatusLabel(text: "Allowed", tone: .good)
                case .denied: StatusLabel(text: "Missing", tone: .bad)
                case .notAsked: StatusLabel(text: "Not asked yet", tone: .neutral)
                }
            }
        }
    }
}
