import SwiftUI

struct FieldValueView: View {
    let row: StampFieldRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(row.label))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(row.value)
                .font(.body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}
