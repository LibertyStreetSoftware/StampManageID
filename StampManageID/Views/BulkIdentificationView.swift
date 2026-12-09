import AudioToolbox
import PhotosUI
import SwiftUI
import UIKit

struct BulkIdentificationView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var stampImages: [BulkStampImage] = []
    @State private var isLoadingSelection = false
    @State private var isShowingPhotoPicker = false
    @State private var hasPresentedInitialPicker = false
    @State private var identifyingID: UUID?
    @State private var isProcessingBatch = false
    @State private var reviewsBatchResults = false
    @State private var batchReviewID: UUID?
    @State private var selectedImageID: UUID?
    @State private var isShowingCompactResult = false
    @State private var errorMessage: String?
    @State private var failedAIResponse: FailedAIResponse?
    @State private var isShowingPaywall = false

    private let identifier = GeminiStampIdentifier()

    private var showsSplitView: Bool { horizontalSizeClass == .regular }

    private var selectedImage: BulkStampImage? {
        stampImages.first { $0.id == selectedImageID }
    }

    private var unidentifiedImages: [BulkStampImage] {
        stampImages.filter { $0.resultTitle == nil && $0.savedRecordID == nil }
    }

    private var hasBatchWork: Bool { isProcessingBatch || batchReviewID != nil }

    private var canStartBatch: Bool {
        unidentifiedImages.count >= (reviewsBatchResults ? 1 : 2)
            && identifyingID == nil && !hasBatchWork && !isLoadingSelection
    }

    private func bulkHeader(inSidebar: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Button {
                    appState.selectedTab = .browse
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 42, height: 42)
                        .background(.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Done")

                Button {
                    resetBulkList()
                } label: {
                    if inSidebar {
                        Image(systemName: "arrow.counterclockwise")
                            .frame(width: 24, height: 34)
                    } else {
                        Text("Reset")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 105)
                    }
                }
                .foregroundStyle(.red)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Reset")
                .disabled(stampImages.isEmpty && pickerItems.isEmpty)

                Spacer(minLength: 4)

                Button {
                    if appState.hasActiveSubscription {
                        if reviewsBatchResults {
                            batchReviewID = UUID()
                        } else {
                            Task { await batchAddUnidentifiedStamps() }
                        }
                    } else {
                        isShowingPaywall = true
                    }
                } label: {
                    if inSidebar {
                        Image(systemName: batchButtonIcon)
                            .frame(width: 24, height: 34)
                    } else if reviewsBatchResults {
                        Label("Identify All", systemImage: batchButtonIcon)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text(appState.hasActiveSubscription ? "📥 Batch" : "🔒 Batch")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(width: 104)
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityLabel(reviewsBatchResults ? "Identify All" : "Batch Add")
                .disabled(!canStartBatch)

                Button {
                    isShowingPhotoPicker = true
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.title2)
                        .frame(width: 42, height: 34)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Choose Stamp Photos")
                .disabled(isLoadingSelection || identifyingID != nil || hasBatchWork)
            }

            Text("Bulk Stamp ID")
                .font(.largeTitle.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Divider()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color(.systemBackground))
    }

    private var batchButtonIcon: String {
        guard appState.hasActiveSubscription else { return "lock" }
        return reviewsBatchResults ? "viewfinder" : "tray.and.arrow.down"
    }

    var body: some View {
        Group {
            if showsSplitView {
                NavigationSplitView {
                    queue(inSidebar: true)
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 320)
                } detail: {
                    splitDetail
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    queue(inSidebar: false)
                        .navigationBarHidden(true)
                }
                .sheet(isPresented: $isShowingCompactResult) {
                    if let item = selectedImage, let result = item.result {
                        identificationDetail(for: item, result: result)
                    }
                }
            }
        }
        .photosPicker(
            isPresented: $isShowingPhotoPicker,
            selection: $pickerItems,
            maxSelectionCount: nil,
            matching: .images
        )
        .overlay {
            if isLoadingSelection {
                ProgressView("Loading images...")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if isProcessingBatch {
                ProgressView(reviewsBatchResults ? "Identifying stamps…" : "Batch adding stamps...")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .onChange(of: pickerItems) { _, newItems in
            Task { await loadSelectedImages(from: newItems) }
        }
        .onChange(of: appState.bulkCapturedImagesRequest) { _, request in
            guard let request else { return }
            loadCapturedImages(request)
        }
        .task(id: batchReviewID) {
            if let batchReviewID {
                await identifyBatchForReview(id: batchReviewID)
            }
        }
        .onChange(of: showsSplitView) { _, showsSplitView in
            isShowingCompactResult = !showsSplitView && selectedImage?.result != nil
        }
        .onAppear {
            if let request = appState.bulkCapturedImagesRequest {
                hasPresentedInitialPicker = true
                loadCapturedImages(request)
                return
            }

            guard !hasPresentedInitialPicker else { return }
            hasPresentedInitialPicker = true
            resetBulkList()
            presentPhotoPickerIfNeeded()
        }
        .onDisappear {
            if appState.selectedTab != .bulkIdentification {
                discardAllResults()
            }
        }
        .sheet(item: $failedAIResponse) { failedAIResponse in
            FailedAIResponseView(response: failedAIResponse.response)
        }
        .alert("Bulk Identification Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .subscriptionPaywall(isPresented: $isShowingPaywall)
    }

    private func queue(inSidebar: Bool) -> some View {
        VStack(spacing: 0) {
            bulkHeader(inSidebar: inSidebar)

            if stampImages.isEmpty {
                ContentUnavailableView(
                    "No Images Selected",
                    systemImage: "photo.on.rectangle",
                    description: Text("Select the front image of all the stamps you want to identify.")
                )
            } else {
                List {
                    ForEach(stampImages) { item in
                        if inSidebar {
                            sidebarRow(for: item)
                        } else {
                            bulkRow(for: item)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var splitDetail: some View {
        if let item = selectedImage {
            if let savedRecordID = item.savedRecordID,
               let record = appState.savedStamps.first(where: { $0.id == savedRecordID }) {
                StampDetailView(record: record)
                    .id(record.id)
            } else if let result = item.result {
                identificationDetail(for: item, result: result)
                    .id(item.id)
            } else {
                preview(for: item)
            }
        } else {
            ContentUnavailableView(
                "Select a Stamp",
                systemImage: "rectangle.stack",
                description: Text("Select a stamp to preview it or review its identification.")
            )
        }
    }

    private func preview(for item: BulkStampImage) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                SelectedImageView(title: "Obverse", image: item.image)

                if item.savedRecordID != nil {
                    Label("Saved", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        identifyButton(for: item)
                        removeButton(for: item)
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func identificationDetail(for item: BulkStampImage, result: IdentificationResult) -> some View {
        IdentificationResultView(
            result: result,
            obverseImage: item.image,
            reverseImage: nil,
            actions: .init(
                save: { recordID in
                    markSaved(imageID: item.id, recordID: recordID)
                    removeResult(for: item.id)
                    isShowingCompactResult = false
                },
                discard: {
                    removeResult(for: item.id)
                    isShowingCompactResult = false
                }
            )
        )
    }

    private func sidebarRow(for item: BulkStampImage) -> some View {
        let isSelected = selectedImageID == item.id
        return Button {
            selectedImageID = item.id
        } label: {
            HStack(spacing: 10) {
                thumbnail(for: item, size: 52)
                rowDescription(for: item)
                Spacer(minLength: 0)
                if identifyingID == item.id {
                    ProgressView()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.17) : Color.clear)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func presentPhotoPickerIfNeeded() {
        guard stampImages.isEmpty, !isLoadingSelection, identifyingID == nil else { return }
        pickerItems = []

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard stampImages.isEmpty, !isLoadingSelection, identifyingID == nil else { return }
            pickerItems = []
            isShowingPhotoPicker = true
        }
    }

    private func resetBulkList() {
        batchReviewID = nil
        reviewsBatchResults = false
        discardAllResults()
        pickerItems = []
        stampImages = []
        identifyingID = nil
        isProcessingBatch = false
        selectedImageID = nil
        isShowingCompactResult = false
        errorMessage = nil
        failedAIResponse = nil
        isLoadingSelection = false
    }

    private func bulkRow(for item: BulkStampImage) -> some View {
        HStack(spacing: 14) {
            thumbnail(for: item, size: 72)
            rowDescription(for: item)

            Spacer(minLength: 8)

            if item.resultTitle != nil {
                VStack(alignment: .trailing, spacing: 3) {
                    if item.result != nil {
                        Button("Identified") {
                            selectedImageID = item.id
                            isShowingCompactResult = true
                        }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.semibold))
                    } else {
                        Text("Identified")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    if let estimatedValue = item.estimatedValue, !estimatedValue.isEmpty {
                        Text(CurrencyValueService.localizedEstimatedValue(estimatedValue))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                        }
                }
            } else {
                HStack(spacing: 10) {
                    removeButton(for: item)
                    identifyButton(for: item)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func thumbnail(for item: BulkStampImage, size: CGFloat) -> some View {
        Image(uiImage: item.image)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.secondary.opacity(0.25), lineWidth: 1)
            }
    }

    private func rowDescription(for item: BulkStampImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.displayTitle)
                .font(.headline)
                .lineLimit(1)

            if let resultTitle = item.resultTitle {
                Text(resultTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if item.savedRecordID != nil {
                Text("Saved")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Ready")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func removeButton(for item: BulkStampImage) -> some View {
        Button {
            removeImage(id: item.id)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.red)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(item.title)")
        .disabled(identifyingID != nil || isLoadingSelection || hasBatchWork)
    }

    private func identifyButton(for item: BulkStampImage) -> some View {
        Button {
            Task { await identify(item) }
        } label: {
            if identifyingID == item.id {
                ProgressView()
            } else {
                Text("Identify")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(minWidth: 108)
        .buttonStyle(.borderedProminent)
        .disabled(identifyingID != nil || isLoadingSelection || hasBatchWork)
    }

    private func removeImage(id: UUID) {
        stampImages.removeAll { $0.id == id && $0.resultTitle == nil && $0.savedRecordID == nil }
        if selectedImageID == id {
            selectedImageID = nil
        }
    }

    private func loadSelectedImages(from items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        isLoadingSelection = true
        defer { isLoadingSelection = false }

        var loadedImages: [BulkStampImage] = []
        for (index, item) in items.enumerated() {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data)?.normalizedForBulkIdentification() else {
                    continue
                }
                loadedImages.append(BulkStampImage(title: localizedStampTitle(index: index), image: image))
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        discardAllResults()
        stampImages = loadedImages
        selectedImageID = nil
        isShowingCompactResult = false
    }

    private func loadCapturedImages(_ request: BulkCapturedImagesRequest) {
        resetBulkList()
        stampImages = request.images.enumerated().map { index, image in
            BulkStampImage(title: localizedStampTitle(index: index), image: image.normalizedForBulkIdentification())
        }
        appState.bulkCapturedImagesRequest = nil
        if request.identifyAll {
            reviewsBatchResults = true
            batchReviewID = UUID()
        }
    }

    private func localizedStampTitle(index: Int) -> String {
        "\(String(localized: "Stamp")) \(index + 1)"
    }

    private func identify(_ item: BulkStampImage) async {
        guard identifyingID == nil, !isLoadingSelection, !hasBatchWork else { return }
        selectedImageID = item.id
        identifyingID = item.id
        defer {
            if identifyingID == item.id {
                identifyingID = nil
            }
        }

        do {
            let result = try await identifier.identify(obverse: item.image, reverse: nil)
            guard appState.selectedTab == .bulkIdentification, identifyingID == item.id,
                  let index = stampImages.firstIndex(where: { $0.id == item.id }) else {
                removeTemporaryFiles(for: result)
                return
            }
            storeResult(result, at: index)
            if selectedImageID == item.id {
                isShowingCompactResult = true
            }
        } catch {
            if identifyingID == item.id {
                handleIdentificationError(error)
            }
        }
    }

    private func identifyBatchForReview(id: UUID) async {
        guard !Task.isCancelled, batchReviewID == id else { return }
        defer {
            if batchReviewID == id {
                isProcessingBatch = false
                identifyingID = nil
                batchReviewID = nil
            }
        }

        let items = unidentifiedImages
        guard !items.isEmpty else { return }
        isProcessingBatch = true
        var hadFailures = false

        for item in items {
            guard !Task.isCancelled, batchReviewID == id, appState.selectedTab == .bulkIdentification else { return }
            guard appState.hasActiveSubscription else {
                isShowingPaywall = true
                return
            }
            identifyingID = item.id

            do {
                let result = try await identifier.identify(obverse: item.image, reverse: nil)
                guard !Task.isCancelled, batchReviewID == id, appState.selectedTab == .bulkIdentification,
                      let index = stampImages.firstIndex(where: { $0.id == item.id }) else {
                    removeTemporaryFiles(for: result)
                    return
                }
                storeResult(result, at: index)
                if selectedImageID == nil {
                    selectedImageID = item.id
                }
            } catch {
                guard !Task.isCancelled, batchReviewID == id else { return }
                hadFailures = true
            }
        }

        if hadFailures {
            errorMessage = String(localized: "Some stamps could not be identified. You can retry them from the list.")
        } else {
            playBatchCompletionCue()
        }
    }

    private func storeResult(_ result: IdentificationResult, at index: Int) {
        stampImages[index].result = result
        stampImages[index].resultTitle = result.identification.displayTitle
        stampImages[index].estimatedValue = result.identification.estimatedValue
        stampImages[index].rarity = result.identification.rarity
    }

    private func batchAddUnidentifiedStamps() async {
        let itemsToAdd = unidentifiedImages
        guard itemsToAdd.count >= 2 else { return }

        isProcessingBatch = true
        defer {
            isProcessingBatch = false
            identifyingID = nil
        }

        var didFail = false
        var identifiedCount = 0

        for item in itemsToAdd {
            guard stampImages.contains(where: { $0.id == item.id && $0.resultTitle == nil && $0.savedRecordID == nil }) else {
                continue
            }

            identifyingID = item.id

            do {
                let result = try await identifier.identify(obverse: item.image, reverse: nil)
                let recordID = try appState.save(
                    identification: result.identification,
                    obverse: item.image,
                    reverse: nil,
                    rawResponse: result.rawResponse
                )
                updateIdentificationSummary(
                    imageID: item.id,
                    resultTitle: result.identification.displayTitle,
                    estimatedValue: result.identification.estimatedValue,
                    rarity: result.identification.rarity
                )
                markSaved(imageID: item.id, recordID: recordID)
                identifiedCount += 1
            } catch {
                didFail = true
                handleIdentificationError(error)
                break
            }
        }

        if !didFail, identifiedCount == itemsToAdd.count, unidentifiedImages.isEmpty {
            playBatchCompletionCue()
        }
    }

    private func playBatchCompletionCue() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AudioServicesPlaySystemSound(SystemSoundID(1025))
    }

    private func updateIdentificationSummary(imageID: UUID, resultTitle: String, estimatedValue: String, rarity: Int) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].resultTitle = resultTitle
        stampImages[index].estimatedValue = estimatedValue
        stampImages[index].rarity = rarity
    }

    private func markSaved(imageID: UUID, recordID: Int) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].savedRecordID = recordID
    }

    private func removeResult(for imageID: UUID) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }),
              let result = stampImages[index].result else { return }
        removeTemporaryFiles(for: result)
        stampImages[index].result = nil
        if stampImages[index].savedRecordID == nil {
            stampImages[index].resultTitle = nil
            stampImages[index].estimatedValue = nil
            stampImages[index].rarity = nil
        }
    }

    private func discardAllResults() {
        for item in stampImages {
            if let result = item.result {
                removeTemporaryFiles(for: result)
            }
        }
    }

    private func removeTemporaryFiles(for result: IdentificationResult) {
        for url in Set(result.obverseImageURLs.compactMap { $0 }) {
            ImageStorage.deleteTemporaryFile(at: url)
        }
    }

    private func handleIdentificationError(_ error: Error) {
        if case StampIdentificationError.malformedJSON(let response) = error {
            errorMessage = "Gemini returned text that was not valid JSON. The raw response will open for review."
            failedAIResponse = FailedAIResponse(response: response)
        } else {
            errorMessage = error.localizedDescription
        }
    }
}

private struct BulkStampImage: Identifiable {
    let id = UUID()
    let title: String
    let image: UIImage
    var resultTitle: String?
    var estimatedValue: String?
    var rarity: Int?
    var savedRecordID: Int?
    var result: IdentificationResult?

    var displayTitle: String {
        guard let rarity else { return title }
        return "Rarity \(min(max(rarity, 1), 10))/10"
    }
}

private struct FailedAIResponse: Identifiable {
    let id = UUID()
    let response: String
}

private struct FailedAIResponseView: View {
    @Environment(\.dismiss) private var dismiss
    let response: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(response)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("AI Response")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private extension UIImage {
    func normalizedForBulkIdentification() -> UIImage {
        guard imageOrientation != .up else { return self }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
