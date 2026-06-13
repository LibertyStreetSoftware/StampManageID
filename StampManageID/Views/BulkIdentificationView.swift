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
    @State private var activeResult: BulkIdentificationResult?
    @State private var errorMessage: String?

    private let identifier = GeminiStampIdentifier()

    var body: some View {
        NavigationStack {
            Group {
                if stampImages.isEmpty {
                    ContentUnavailableView(
                        "No Images Selected",
                        systemImage: "photo.on.rectangle",
                        description: Text("Select multiple obverse stamp images to identify them one at a time.")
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
            .navigationTitle("Bulk Stamp ID")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        appState.selectedTab = .browse
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingPhotoPicker = true
                    } label: {
                        Label(stampImages.isEmpty ? "Select Photos" : "Add Photos", systemImage: "photo.badge.plus")
                    }
                    .disabled(isLoadingSelection || identifyingID != nil)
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
                }
            }
            .onChange(of: pickerItems) { _, newItems in
                Task { await loadSelectedImages(from: newItems) }
            }
            .onAppear {
                guard !hasPresentedInitialPicker else { return }
                hasPresentedInitialPicker = true
                isShowingPhotoPicker = true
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
            .alert("Bulk Identification Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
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
                Text(item.title)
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

            Button {
                Task { await identify(item) }
            } label: {
                if identifyingID == item.id {
                    ProgressView()
                } else {
                    Text("Identify")
                        .lineLimit(1)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(identifyingID != nil || isLoadingSelection)
        }
        .padding(.vertical, 6)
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
                loadedImages.append(BulkStampImage(title: "Stamp \(index + 1)", image: image))
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        stampImages = loadedImages
    }

    private func identify(_ item: BulkStampImage) async {
        identifyingID = item.id
        defer { identifyingID = nil }

        do {
            let result = try await identifier.identify(obverse: item.image, reverse: nil)
            updateResultTitle(imageID: item.id, resultTitle: result.identification.displayTitle)
            activeResult = BulkIdentificationResult(imageID: item.id, image: item.image, result: result)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateResultTitle(imageID: UUID, resultTitle: String) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].resultTitle = resultTitle
    }

    private func markSaved(imageID: UUID, recordID: Int) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].savedRecordID = recordID
    }
}

private struct BulkStampImage: Identifiable {
    let id = UUID()
    let title: String
    let image: UIImage
    var resultTitle: String?
    var savedRecordID: Int?
}

private struct BulkIdentificationResult: Identifiable {
    let id = UUID()
    let imageID: UUID
    let image: UIImage
    let result: IdentificationResult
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
