import AudioToolbox
import PhotosUI
import SwiftUI
import UIKit

struct BulkIdentificationView: View {
    @EnvironmentObject private var appState: AppState
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var stampImages: [BulkStampImage] = []
    @State private var isLoadingSelection = false
    @State private var isShowingPhotoPicker = false
    @State private var hasPresentedInitialPicker = false
    @State private var identifyingID: UUID?
    @State private var isBatchAdding = false
    @State private var activeResult: BulkIdentificationResult?
    @State private var errorMessage: String?
    @State private var failedAIResponse: FailedAIResponse?
    @State private var isShowingPaywall = false

    private let identifier = GeminiStampIdentifier()

    private var unidentifiedImages: [BulkStampImage] {
        stampImages.filter { $0.resultTitle == nil && $0.savedRecordID == nil }
    }

    private var canBatchAdd: Bool {
        unidentifiedImages.count >= 2 && identifyingID == nil && !isBatchAdding && !isLoadingSelection
    }

    private var bulkHeader: some View {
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
                    Text("Reset")
                        .font(.headline)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 105)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Reset")
                .disabled(stampImages.isEmpty && pickerItems.isEmpty)

                Spacer(minLength: 4)

                Button {
                    if appState.hasActiveSubscription {
                        Task { await batchAddUnidentifiedStamps() }
                    } else {
                        isShowingPaywall = true
                    }
                } label: {
                    Text(appState.hasActiveSubscription ? "📥 Batch" : "🔒 Batch")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(width: 104)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .disabled(!canBatchAdd)

                Button {
                    isShowingPhotoPicker = true
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.title2)
                        .frame(width: 42, height: 34)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .disabled(isLoadingSelection || identifyingID != nil || isBatchAdding)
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

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                bulkHeader

                Group {
                    if stampImages.isEmpty {
                        ContentUnavailableView(
                            "No Images Selected",
                            systemImage: "photo.on.rectangle",
                            description: Text("Select the front image of all the stamps you want to identify.")
                        )
                    } else {
                        List {
                            ForEach(stampImages) { item in
                                bulkRow(for: item)
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .navigationBarHidden(true)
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
                } else if isBatchAdding {
                    ProgressView("Batch adding stamps...")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                Task { await loadSelectedImages(from: newItems) }
            }
            .onChange(of: appState.bulkPhotoSelectionRequest) { _, _ in
                resetBulkList()
                presentPhotoPickerIfNeeded()
            }
            .onChange(of: appState.bulkCapturedImagesRequest) { _, request in
                guard let request else { return }
                loadCapturedImages(request.images)
            }
            .onAppear {
                if let request = appState.bulkCapturedImagesRequest {
                    hasPresentedInitialPicker = true
                    loadCapturedImages(request.images)
                    return
                }

                guard !hasPresentedInitialPicker else { return }
                hasPresentedInitialPicker = true
                resetBulkList()
                presentPhotoPickerIfNeeded()
            }
            .sheet(item: $activeResult) { activeResult in
                IdentificationResultView(
                    result: activeResult.result,
                    obverseImage: activeResult.image,
                    reverseImage: nil,
                    onSave: { recordID in
                        markSaved(imageID: activeResult.imageID, recordID: recordID)
                    }
                )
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
    }

    private func presentPhotoPickerIfNeeded() {
        guard stampImages.isEmpty, !isLoadingSelection, identifyingID == nil, activeResult == nil else { return }
        pickerItems = []

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard stampImages.isEmpty, !isLoadingSelection, identifyingID == nil, activeResult == nil else { return }
            pickerItems = []
            isShowingPhotoPicker = true
        }
    }

    private func resetBulkList() {
        pickerItems = []
        stampImages = []
        identifyingID = nil
        isBatchAdding = false
        activeResult = nil
        errorMessage = nil
        failedAIResponse = nil
        isLoadingSelection = false
    }

    private func bulkRow(for item: BulkStampImage) -> some View {
        HStack(spacing: 14) {
            Image(uiImage: item.image)
                .resizable()
                .scaledToFill()
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(.secondary.opacity(0.25), lineWidth: 1)
                }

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

            Spacer(minLength: 8)

            if item.resultTitle != nil {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Identified")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if let estimatedValue = item.estimatedValue, !estimatedValue.isEmpty {
                        Text(estimatedValue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.trailing)
                        }
                }
            } else {
                HStack(spacing: 10) {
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
                    .disabled(identifyingID != nil || isLoadingSelection || isBatchAdding)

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
                    .disabled(identifyingID != nil || isLoadingSelection || isBatchAdding)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func removeImage(id: UUID) {
        stampImages.removeAll { $0.id == id && $0.resultTitle == nil && $0.savedRecordID == nil }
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

        stampImages = loadedImages
    }

    private func loadCapturedImages(_ images: [UIImage]) {
        resetBulkList()
        stampImages = images.enumerated().map { index, image in
            BulkStampImage(title: localizedStampTitle(index: index), image: image.normalizedForBulkIdentification())
        }
        appState.bulkCapturedImagesRequest = nil
    }

    private func localizedStampTitle(index: Int) -> String {
        "\(String(localized: "Stamp")) \(index + 1)"
    }

    private func identify(_ item: BulkStampImage) async {
        identifyingID = item.id
        defer { identifyingID = nil }

        do {
            let result = try await identifier.identify(obverse: item.image, reverse: nil)
            updateIdentificationSummary(
                imageID: item.id,
                resultTitle: result.identification.displayTitle,
                estimatedValue: result.identification.estimatedValue,
                rarity: result.identification.rarity
            )
            activeResult = BulkIdentificationResult(imageID: item.id, image: item.image, result: result)
        } catch {
            handleIdentificationError(error)
        }
    }

    private func batchAddUnidentifiedStamps() async {
        let itemsToAdd = unidentifiedImages
        guard itemsToAdd.count >= 2 else { return }

        isBatchAdding = true
        defer {
            isBatchAdding = false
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

    var displayTitle: String {
        guard let rarity else { return title }
        return "Rarity \(min(max(rarity, 1), 10))/10"
    }
}

private struct BulkIdentificationResult: Identifiable {
    let id = UUID()
    let imageID: UUID
    let image: UIImage
    let result: IdentificationResult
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
