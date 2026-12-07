import SwiftUI
import ZmistCore

/// Step 3: the first space, from a template or empty.
struct FirstSpaceSection: View {
    let spaces: SpacesListModel
    let onCreated: () -> Void

    var body: some View {
        SectionHeader(title: "First space")
        Card(dashed: true) {
            VStack(spacing: Layout.spacing) {
                Text("Create the first space: describe what goes into it, and add files or text")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                SpaceTemplateChips { template in
                    Task {
                        if await spaces.createSpace(template.makeSpace()) != nil { onCreated() }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        if let error = spaces.lastActionError {
            Text(error).font(.caption).foregroundStyle(Color.zmistAccent)
        }
    }
}
