import SwiftUI
import SafariServices

struct StampDetailView: View {
    let record: StampRecord
    @State private var pdfURL: URL?
    @State private var errorMessage: String?
    @State private var googleSearchPage: GoogleSearchPage?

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
                Menu {
                    Button {
                        openGoogleSearch()
                    } label: {
                        Label("Search Google", systemImage: "magnifyingglass")
                    }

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
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $googleSearchPage) { page in
            SafariView(url: page.url)
                .ignoresSafeArea()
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

    private func openGoogleSearch() {
        let query = [
            record.identification.displayTitle,
            record.identification.color
        ].filter { !$0.isEmpty }.joined(separator: " ")

        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encodedQuery)") else {
            errorMessage = "Could not create the Google search URL."
            return
        }

        googleSearchPage = GoogleSearchPage(url: url)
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

private struct GoogleSearchPage: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
