import SwiftUI
import SafariServices

struct StampDetailView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let record: StampRecord
    @State private var selectedCountry: String
    @State private var pdfURL: URL?
    @State private var errorMessage: String?
    @State private var googleSearchPage: GoogleSearchPage?
    @State private var selectedImage: StampDetailImage?
    @State private var topics: [String]
    @State private var topicPendingDeletion: String?
    @State private var isShowingDeleteConfirmation = false

    init(record: StampRecord) {
        self.record = record
        _selectedCountry = State(initialValue: record.identification.country)
        _topics = State(initialValue: record.identification.topics)
    }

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
                    detailImageButton(title: "Obverse", image: obverseImage, path: record.obverseImagePath)
                    if reverseImage != nil {
                        detailImageButton(title: "Reverse", image: reverseImage, path: record.reverseImagePath)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(record.identification.displayTitle)
                        .font(.title2.bold())
                    Text(detailSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 0) {
                    ForEach(Array(keyFactRows.enumerated()), id: \.element.id) { index, row in
                        if row.label == "Country" {
                            countryDropdownRow
                        } else {
                            FieldValueView(row: row)
                        }
                        if index < keyFactRows.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if record.identification.rarity > 0 {
                    RarityScaleView(value: record.identification.rarity)
                        .padding(.horizontal)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                VStack(spacing: 0) {
                    ForEach(Array(remainingDetailRows.enumerated()), id: \.element.id) { index, row in
                        FieldValueView(row: row)
                        if index < remainingDetailRows.count - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if !record.identification.historicalNotes.isEmpty {
                    FieldValueView(row: StampFieldRow(label: "Historical Notes", value: record.identification.historicalNotes))
                        .padding(.horizontal)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                if !record.identification.interestingFacts.isEmpty {
                    FieldValueView(row: StampFieldRow(label: "Interesting Facts", value: record.identification.interestingFacts))
                        .padding(.horizontal)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                if !topics.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Topics")
                            .font(.headline)

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .leading)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(topics, id: \.self) { topic in
                                TopicChip(
                                    topic: topic,
                                    showsDeleteButton: topicPendingDeletion == topic,
                                    onTap: {
                                        showTopicInBrowse(topic)
                                    },
                                    onLongPress: {
                                        topicPendingDeletion = topic
                                    },
                                    onDelete: {
                                        deleteTopic(topic)
                                    }
                                )
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                VStack(spacing: 0) {
                    TimestampFieldView(label: "Date Created", value: formattedTimestamp(record.createdAt))
                    Divider()
                    TimestampFieldView(label: "Date Modified", value: formattedTimestamp(record.updatedAt))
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

                    Divider()

                    Button(role: .destructive) {
                        isShowingDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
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
        .fullScreenCover(item: $selectedImage) { item in
            ZoomableImageView(item: item) {
                selectedImage = nil
            }
        }
        .confirmationDialog(
            "Delete this stamp?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                deleteCurrentRecord()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete this stamp record from the database.")
        }
        .onAppear {
            selectedCountry = record.identification.country
            if appState.countryNames.isEmpty {
                appState.refreshCountryNames()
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

    private var detailSubtitle: String {
        [selectedCountry, record.identification.displayCategory, record.identification.denomination]
            .filter { !$0.isEmpty }
            .joined(separator: " - ")
    }

    private var keyFactRows: [StampFieldRow] {
        rows(withLabels: ["Country", "Stamp Category", "Denomination", "Year", "Color"])
    }

    private var remainingDetailRows: [StampFieldRow] {
        let excludedLabels = Set([
            "Country",
            "Stamp Category",
            "Denomination",
            "Year",
            "Color",
            "Rarity",
            "Historical Notes",
            "Interesting Facts",
            "Stamp Size"
        ])
        return record.identification.fieldRows.filter { !excludedLabels.contains($0.label) }
    }

    private func rows(withLabels labels: [String]) -> [StampFieldRow] {
        labels.compactMap { label in
            record.identification.fieldRows.first { $0.label == label }
        }
    }

    private func detailImageButton(title: String, image: UIImage?, path: String) -> some View {
        Button {
            guard let image else { return }
            selectedImage = StampDetailImage(
                title: title,
                image: image,
                shareURL: ImageStorage.url(for: path)
            )
        } label: {
            SelectedImageView(title: title, image: image)
        }
        .buttonStyle(.plain)
        .disabled(image == nil)
    }

    private var countryOptions: [String] {
        let trimmedSelectedCountry = selectedCountry.trimmingCharacters(in: .whitespacesAndNewlines)
        var countries = appState.countryNames
        if !trimmedSelectedCountry.isEmpty && !countries.contains(trimmedSelectedCountry) {
            countries.insert(trimmedSelectedCountry, at: 0)
        }
        return countries
    }

    private var countryDropdownRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Country")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Menu {
                if countryOptions.isEmpty {
                    Text("No countries")
                } else {
                    ForEach(countryOptions, id: \.self) { country in
                        Button {
                            updateCountry(country)
                        } label: {
                            if selectedCountry == country {
                                Label(country, systemImage: "checkmark")
                            } else {
                                Text(country)
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text(selectedCountry.isEmpty ? "Select Country" : selectedCountry)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .disabled(countryOptions.isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func updateCountry(_ country: String) {
        selectedCountry = country
        do {
            try appState.updateCountry(for: record, to: country)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showTopicInBrowse(_ topic: String) {
        appState.showBrowseTopic(topic)
        dismiss()
    }

    private func deleteTopic(_ topic: String) {
        let updatedTopics = topics.filter { $0 != topic }
        do {
            try appState.updateTopics(for: record, to: updatedTopics)
            topics = updatedTopics
            topicPendingDeletion = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteCurrentRecord() {
        do {
            try appState.delete(records: [record])
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func formattedTimestamp(_ timestamp: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let date = formatter.date(from: timestamp) ?? ISO8601DateFormatter().date(from: timestamp)
        guard let date else { return timestamp }

        return date.formatted(date: .abbreviated, time: .shortened)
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

private struct TimestampFieldView: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(value)
                .font(.footnote)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

private struct RarityScaleView: View {
    let value: Int

    private var clampedValue: Int {
        min(max(value, 1), 10)
    }

    private var progress: CGFloat {
        CGFloat(clampedValue) / 10
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Rarity")
                    .font(.headline)
                Spacer()
                Text("\(clampedValue)/10")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("1 Common")
                Spacer()
                Text("5")
                Spacer()
                Text("10 Very Rare")
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color(.systemGray5))

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.red, .orange, .yellow],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(12, proxy.size.width * progress))
                }
            }
            .frame(height: 10)
        }
        .padding(.vertical, 12)
    }
}

private struct TopicChip: View {
    let topic: String
    let showsDeleteButton: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onDelete: () -> Void

    @State private var isShowingTapFeedback = false

    var body: some View {
        Button(action: handleTap) {
            Text(topic)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isShowingTapFeedback ? Color.stampTeal.opacity(0.34) : Color.stampTeal.opacity(0.18))
                .foregroundStyle(isShowingTapFeedback ? .white : Color.stampTeal)
                .clipShape(Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.stampTeal.opacity(isShowingTapFeedback ? 0.95 : 0), lineWidth: 2)
                }
                .scaleEffect(isShowingTapFeedback ? 0.94 : 1)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture().onEnded { _ in onLongPress() })
        .overlay(alignment: .topTrailing) {
            if showsDeleteButton {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white, Color.red)
                }
                .buttonStyle(.plain)
                .offset(x: 7, y: -7)
                .accessibilityLabel("Delete topic \(topic)")
            }
        }
        .padding(.top, showsDeleteButton ? 7 : 0)
        .padding(.trailing, showsDeleteButton ? 7 : 0)
        .accessibilityLabel("Show topic \(topic)")
        .animation(.snappy(duration: 0.12), value: isShowingTapFeedback)
    }

    private func handleTap() {
        withAnimation(.snappy(duration: 0.12)) {
            isShowingTapFeedback = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            onTap()
        }
    }
}

private struct StampDetailImage: Identifiable {
    let id = UUID()
    let title: String
    let image: UIImage
    let shareURL: URL?
}

private struct ZoomableImageView: View {
    let item: StampDetailImage
    let onClose: () -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: item.image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .gesture(dragGesture)
                        .simultaneousGesture(zoomGesture)
                        .onTapGesture(count: 2) {
                            resetZoom()
                        }
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done", action: onClose)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    if let shareURL = item.shareURL {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(lastScale * value, 1), 6)
            }
            .onEnded { _ in
                lastScale = scale
                if scale == 1 {
                    offset = .zero
                    lastOffset = .zero
                }
            }
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    private func resetZoom() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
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
