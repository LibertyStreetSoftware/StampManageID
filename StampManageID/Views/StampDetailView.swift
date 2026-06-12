import SwiftUI

struct StampDetailView: View {
    let record: StampRecord
    @State private var pdfURL: URL?
    @State private var errorMessage: String?

    private var obverseImage: UIImage? {
        ImageStorage.load(path: record.obverseImagePath)
    }

    private var reverseImage: UIImage? {
        ImageStorage.load(path: record.reverseImagePath)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    SelectedImageView(title: "Obverse", image: obverseImage)
                    if reverseImage != nil {
                        SelectedImageView(title: "Reverse", image: reverseImage)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(record.identification.displayTitle)
                        .font(.title2.bold())
                    Text(record.identification.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                let rows = record.identification.fieldRows
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        FieldValueView(row: row)
                        if index < rows.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stamp Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let pdfURL {
                    ShareLink(item: pdfURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        createPDF()
                    } label: {
                        Image(systemName: "doc.richtext")
                    }
                }
            }
        }
        .alert("Could not create PDF", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func createPDF() {
        do {
            pdfURL = try PDFExporter.export(
                identification: record.identification,
                obverse: obverseImage,
                reverse: reverseImage
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
