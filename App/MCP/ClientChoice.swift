import DuostoreFeatures
import SwiftUI

/// The clients a set-up text can be shown for, as plain buttons in rows. Buttons rather than a
/// segmented control or a pop-up button: the accessibility audit reports those as undescribed or without an
/// action.
struct ClientChoice: View {
    let clients: [MCPModel.SetupClient]
    @Binding var selection: MCPModel.SetupClient
    /// The buttons' identifiers are this, a dot and the client's title.
    let identifier: String
    var perRow = 3

    private var rows: [[MCPModel.SetupClient]] {
        stride(from: 0, to: clients.count, by: perRow).map { Array(clients[$0 ..< min($0 + perRow, clients.count)]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { client in
                        Button(client.title) { selection = client }
                            .buttonStyle(.duostore(selection == client ? .primary : .secondary, size: .regular))
                            .accessibilityLabel("Set-up text for \(client.title)")
                            .accessibilityAddTraits(selection == client ? .isSelected : [])
                            .accessibilityIdentifier("\(identifier).\(client.title)")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
