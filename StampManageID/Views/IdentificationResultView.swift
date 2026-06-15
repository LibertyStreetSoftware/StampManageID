import SwiftUI

struct IdentificationResultView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let result: IdentificationResult
    let obverseImage: UIImage?
    let reverseImage: UIImage?
    var onSave: ((Int) -> Void)?

    @State private var selectedIdentificationIndex = 0
    @State private var saveMessage: String?
    @State private var pdfURL: URL?
    @State private var errorMessage: String?

    private var selectedIdentification: StampIdentification {
        guard result.identifications.indices.contains(selectedIdentificationIndex) else {
            return result.identification
        }
        return result.identifications[selectedIdentificationIndex]
    }

    private var selectedRows: [StampFieldRow] {
        selectedIdentification.fieldRows.filter { $0.label != "Stamp Size" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if result.hasMultipleIdentifications {
                        Picker("Stamp", selection: $selectedIdentificationIndex) {
                            ForEach(result.identifications.indices, id: \.self) { index in
                                Text("Stamp \(index + 1)").tag(index)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedIdentificationIndex) { _, _ in
                            pdfURL = nil
                        }
                    }

                    HStack(spacing: 12) {
                        StampThumbnail(image: obverseImage)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(selectedIdentification.displayTitle)
                                .font(.title3.bold())
                            Text(selectedIdentification.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    VStack(spacing: 0) {
                        ForEach(Array(selectedRows.enumerated()), id: \.element.id) { index, row in
                            FieldValueView(row: row)
                            if index < selectedRows.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .padding(.horizontal)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if !selectedIdentification.topics.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Topics")
                                .font(.headline)

                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .leading)],
                                alignment: .leading,
                                spacing: 8
                            ) {
                                ForEach(selectedIdentification.topics, id: \.self) { topic in
                                    Text(topic)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(2)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Color.stampTeal.opacity(0.18))
                                        .foregroundStyle(Color.stampTeal)
                                        .clipShape(Capsule())
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    if let saveMessage {
                        Text(saveMessage)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Identification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        saveStamp()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "tray.and.arrow.down")
                            Text("Save")
                        }
                    }

                    Spacer()

                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label("Share PDF", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            createPDF()
                        } label: {
                            Label("Create PDF", systemImage: "doc.richtext")
                        }
                    }
                }
            }
            .alert("Action Failed", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func saveStamp() {
        do {
            var savedRecordIDs: [Int] = []

            for identification in result.identifications {
                let recordID = try appState.save(
                    identification: identification,
                    obverse: obverseImage,
                    reverse: reverseImage,
                    rawResponse: result.rawResponse
                )
                savedRecordIDs.append(recordID)
            }

            if let firstRecordID = savedRecordIDs.first {
                if let onSave {
                    onSave(firstRecordID)
                } else {
                    appState.showSavedStamp(id: firstRecordID)
                }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createPDF() {
        do {
            pdfURL = try PDFExporter.export(
                identification: selectedIdentification,
                obverse: obverseImage,
                reverse: reverseImage
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
