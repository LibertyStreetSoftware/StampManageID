import SwiftUI
import UIKit

struct IdentificationResultView: View {
    struct Actions {
        let save: (Int) -> Void
        let discard: () -> Void
    }

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let result: IdentificationResult
    let obverseImage: UIImage?
    let reverseImage: UIImage?
    var actions: Actions?

    @State private var editableIdentifications: [StampIdentification]
    @State private var editableReverseImage: UIImage?
    @State private var selectedIdentificationIndex = 0
    @State private var selectedPreviewImage: UIImage?
    @State private var saveMessage: String?
    @State private var shareItem: PDFShareItem?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isPreparingShare = false
    @State private var isShowingDiscardConfirmation = false
    @State private var isShowingCenteringAnalyzer = false
    @State private var isShowingPerforationGauge = false
    @State private var isShowingEditSheet = false

    init(
        result: IdentificationResult,
        obverseImage: UIImage?,
        reverseImage: UIImage?,
        actions: Actions? = nil
    ) {
        self.result = result
        self.obverseImage = obverseImage
        self.reverseImage = reverseImage
        self.actions = actions
        _editableIdentifications = State(initialValue: result.identifications)
        _editableReverseImage = State(initialValue: reverseImage)
    }

    private var selectedIdentification: StampIdentification {
        guard editableIdentifications.indices.contains(selectedIdentificationIndex) else {
            return editableIdentifications.first ?? result.identification
        }
        return editableIdentifications[selectedIdentificationIndex]
    }

    private var selectedRows: [StampFieldRow] {
        selectedIdentification.fieldRows.filter { $0.label != "Stamp Size" }
    }

    private var saveButtonTitle: String {
        result.hasMultipleIdentifications ? String(localized: "Save All") : String(localized: "Save")
    }

    private var hasCenteringImage: Bool {
        obverseImage != nil || result.obverseImageURL(at: selectedIdentificationIndex) != nil
    }

    private var centeringImage: UIImage? {
        result.obverseImage(at: selectedIdentificationIndex) ?? obverseImage
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Identification")
                        .font(.title.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    if result.hasMultipleIdentifications {
                        Picker("Stamp", selection: $selectedIdentificationIndex) {
                            ForEach(result.identifications.indices, id: \.self) { index in
                                Text("Stamp \(index + 1)").tag(index)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedIdentificationIndex) { _, _ in
                            shareItem = nil
                            loadSelectedPreviewImage()
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            StampThumbnail(image: selectedPreviewImage)
                                .frame(maxWidth: .infinity)
                            if !result.hasMultipleIdentifications, let editableReverseImage {
                                StampThumbnail(image: editableReverseImage)
                                    .frame(maxWidth: .infinity)
                            }
                        }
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

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            resultActionButtons
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            resultActionButtons
                        }
                    }

                    if let match = selectedIdentification.scottMatch {
                        ScottCatalogChoices(match: match, selection: selectedIdentification.scottNumber) { number in
                            guard editableIdentifications.indices.contains(selectedIdentificationIndex) else { return }
                            editableIdentifications[selectedIdentificationIndex].scottNumber = number
                            shareItem = nil
                        }
                        .id(selectedIdentification.id)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .disabled(isSaving)
                    }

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
                                    Text(localizedTopicName(topic))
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
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isShowingDiscardConfirmation = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Color(.label))
                            .frame(width: 44, height: 44)
                            .background(Color(.systemBackground), in: Circle())
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Discard identification")
                    .accessibilityHint("Shows a confirmation before discarding this result")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        saveStamp()
                    } label: {
                        HStack(spacing: 6) {
                            if isSaving {
                                ProgressView()
                            } else {
                                Image(systemName: "tray.and.arrow.down")
                            }
                            Text(isSaving ? "Saving..." : saveButtonTitle)
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .confirmationDialog(
                "Discard Identification?",
                isPresented: $isShowingDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard", role: .destructive) {
                    if let actions {
                        actions.discard()
                    } else {
                        dismiss()
                    }
                }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("This identification will be lost if you discard it.")
            }
            .safeAreaInset(edge: .bottom, alignment: .trailing) {
                Button {
                    sharePDF()
                } label: {
                    if isPreparingShare {
                        ProgressView()
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.title2.weight(.semibold))
                    }
                }
                .frame(width: 52, height: 52)
                .background(.regularMaterial, in: Circle())
                .overlay {
                    Circle()
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                }
                .padding(.trailing, 20)
                .padding(.bottom, 12)
                .disabled(isPreparingShare)
                .accessibilityLabel("Share")
            }
            .sheet(item: $shareItem) { item in
                ActivityView(activityItems: [item.url])
            }
            .sheet(isPresented: $isShowingCenteringAnalyzer) {
                CenteringAnalyzerSheet(
                    sourceImage: centeringImage,
                    stampTitle: selectedIdentification.displayTitle,
                    identification: selectedIdentification
                ) { measuredCentering in
                    applyPreSaveCentering(measuredCentering)
                }
            }
            .sheet(isPresented: $isShowingPerforationGauge) {
                PerforationGaugeSheet { measuredPerforation in
                    applyPreSavePerforation(measuredPerforation)
                }
            }
            .sheet(isPresented: $isShowingEditSheet) {
                StampEditView(
                    identification: selectedIdentification,
                    frontURL: result.obverseImageURL(at: selectedIdentificationIndex),
                    reverseImage: result.hasMultipleIdentifications ? nil : editableReverseImage,
                    allowsReversePhotoEditing: !result.hasMultipleIdentifications
                ) { updatedIdentification, reverseImageChange in
                    applyPreSaveEdit(
                        identification: updatedIdentification,
                        reverseImageChange: reverseImageChange
                    )
                }
                .environmentObject(appState)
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
        .onAppear {
            loadSelectedPreviewImage()
        }
        .onDisappear {
            if actions == nil && !isShowingCenteringAnalyzer && !isShowingPerforationGauge && !isShowingEditSheet {
                cleanupTemporarySegmentFiles()
            }
        }
    }

    @ViewBuilder
    private var resultActionButtons: some View {
        Button {
            isShowingEditSheet = true
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        .buttonStyle(.bordered)
        .disabled(isSaving)

        if hasCenteringImage {
            Button {
                isShowingCenteringAnalyzer = true
            } label: {
                Label("Measure Centering", systemImage: "viewfinder")
            }
            .buttonStyle(.bordered)
            .disabled(isSaving)
        }

        Button {
            isShowingPerforationGauge = true
        } label: {
            Label("Measure Perf", systemImage: "ruler")
        }
        .buttonStyle(.bordered)
        .disabled(isSaving)
    }

    private func applyPreSaveCentering(_ centering: String) {
        guard editableIdentifications.indices.contains(selectedIdentificationIndex) else { return }
        editableIdentifications[selectedIdentificationIndex].centering = centering
        for languageCode in editableIdentifications[selectedIdentificationIndex].localizations.keys {
            editableIdentifications[selectedIdentificationIndex].localizations[languageCode]?["centering"] = nil
        }
        shareItem = nil
    }

    private func applyPreSavePerforation(_ perforation: String) {
        guard editableIdentifications.indices.contains(selectedIdentificationIndex) else { return }
        editableIdentifications[selectedIdentificationIndex].perforation = perforation
        let stamp = selectedIdentification
        Task {
            let match = await StampCatalog.suggestions(
                for: stamp, frontURL: result.obverseImageURL(at: selectedIdentificationIndex),
                frontImage: result.hasMultipleIdentifications ? nil : obverseImage)
            guard selectedIdentification == stamp else { return }
            editableIdentifications[selectedIdentificationIndex].scottMatch = match
        }
        shareItem = nil
    }

    private func applyPreSaveEdit(
        identification: StampIdentification,
        reverseImageChange: StampReverseImageChange
    ) {
        if editableIdentifications.indices.contains(selectedIdentificationIndex) {
            editableIdentifications[selectedIdentificationIndex] = identification
        } else if editableIdentifications.isEmpty {
            editableIdentifications = [identification]
        }

        if !result.hasMultipleIdentifications {
            switch reverseImageChange {
            case .unchanged:
                break
            case .set(let image):
                editableReverseImage = image
            case .remove:
                editableReverseImage = nil
            }
        }
        shareItem = nil
    }

    private func saveStamp() {
        isSaving = true
        selectedPreviewImage = nil
        shareItem = nil

        do {
            var savedRecordIDs: [Int] = []

            for (index, identification) in editableIdentifications.enumerated() {
                let obverseImageURL = result.obverseImageURL(at: index)
                let recordID = try appState.save(
                    identification: identification,
                    obverse: obverseImageURL == nil ? obverseImage : nil,
                    obverseImageURL: obverseImageURL,
                    reverse: obverseImageURL == nil ? editableReverseImage : nil,
                    rawResponse: result.rawResponse,
                    refreshAfterSave: false
                )
                savedRecordIDs.append(recordID)
            }

            appState.refreshSavedStamps()
            if let firstRecordID = savedRecordIDs.first {
                if let actions {
                    actions.save(firstRecordID)
                } else {
                    appState.showSavedStamp(id: firstRecordID)
                }
            }
            if actions == nil {
                dismiss()
            }
        } catch {
            isSaving = false
            loadSelectedPreviewImage()
            errorMessage = error.localizedDescription
        }
    }

    private func sharePDF() {
        isPreparingShare = true
        defer { isPreparingShare = false }

        do {
            let pdfURL = try PDFExporter.export(
                identification: selectedIdentification,
                obverse: selectedPreviewImage,
                reverse: result.hasMultipleIdentifications ? nil : editableReverseImage
            )
            shareItem = PDFShareItem(url: pdfURL)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadSelectedPreviewImage() {
        if let url = result.obverseImageURL(at: selectedIdentificationIndex) {
            selectedPreviewImage = ImageStorage.previewImage(from: url, maxDimension: 360)
        } else {
            selectedPreviewImage = obverseImage
        }
    }

    private func cleanupTemporarySegmentFiles() {
        selectedPreviewImage = nil
        Set(result.obverseImageURLs.compactMap { $0 }).forEach { url in
            ImageStorage.deleteTemporaryFile(at: url)
        }
    }
}

struct ScottCatalogChoices: View {
    let match: ScottMatch
    let selection: String?
    let select: (String) -> Void

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(match.candidates) { item in
                    Divider()
                    Button {
                        select(item.number)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "#\(item.number)  \(item.description)")
                                    .font(.subheadline.weight(.semibold))
                                if match.visualNumber == item.number {
                                    Label("Visual match", systemImage: "photo")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.stampTeal)
                                }
                                Text(verbatim: [item.year, item.denomination, item.perforation]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selection == item.number {
                                Image(systemName: "checkmark").foregroundStyle(Color.stampTeal)
                            }
                        }
                        .frame(minHeight: 44)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selection == item.number ? .isSelected : [])
                }
                if let original = match.originalNumber, !original.isEmpty,
                   !match.candidates.contains(where: { $0.number == original }) {
                    Divider()
                    Button {
                        select(original)
                    } label: {
                        HStack {
                            Text("Original estimate")
                            Text(verbatim: "#\(original)")
                            Spacer()
                            if selection == original {
                                Image(systemName: "checkmark").foregroundStyle(Color.stampTeal)
                            }
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("StampManage catalog").font(.headline)
                if let recommended = match.recommendedNumber {
                    HStack(spacing: 4) {
                        Text("Suggested Scott #\(recommended)")
                        if let year = match.candidates.first?.year, !year.isEmpty {
                            Text(verbatim: "· \(year)")
                        }
                    }
                    .font(.subheadline)
                    if match.visualNumber == recommended {
                        Label("Visual match", systemImage: "photo")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.stampTeal)
                    }
                } else {
                    Text("Review possible Scott numbers").font(.subheadline)
                }
            }
        }
    }
}

private struct PDFShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
