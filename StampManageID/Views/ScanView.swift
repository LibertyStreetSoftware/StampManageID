import SwiftUI
import UIKit

struct ScanView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @State private var obverseImage: UIImage?
    @State private var reverseImage: UIImage?
    @State private var selectedPickerTarget: PickerTarget = .obverse
    @State private var activePicker: ActiveImagePicker?
    @State private var isIdentifying = false
    @State private var isPreparingBulkCapture = false
    @State private var result: IdentificationResult?
    @State private var errorMessage: String?

    private let identifier = GeminiStampIdentifier()

    private var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    scanHero

                    capturePanel

                    Button {
                        Task { await identify() }
                    } label: {
                        HStack {
                            if isIdentifying {
                                ProgressView()
                            }
                            Text(isIdentifying ? "Identifying..." : "Identify Stamp")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                    .disabled(obverseImage == nil || isIdentifying)
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 96)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Identification")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: cameraPickerBinding) { picker in
                imagePicker(for: picker)
            }
            .sheet(item: photoLibraryPickerBinding) { picker in
                imagePicker(for: picker)
            }
            .sheet(item: $result) { result in
                IdentificationResultView(
                    result: result,
                    obverseImage: obverseImage,
                    reverseImage: reverseImage
                )
            }
            .alert("Identification Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onChange(of: appState.savedStampNavigationRequestID) { _, requestID in
                guard requestID != nil else { return }
                result = nil
                activePicker = nil
                dismiss()
            }
            .onChange(of: appState.identificationResetRequest) { _, _ in
                resetCapture()
            }
            .overlay {
                if isPreparingBulkCapture {
                    ProgressView("Separating stamps...")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    private var cameraPickerBinding: Binding<ActiveImagePicker?> {
        Binding(
            get: {
                guard activePicker?.source == .camera else { return nil }
                return activePicker
            },
            set: { activePicker = $0 }
        )
    }

    private var photoLibraryPickerBinding: Binding<ActiveImagePicker?> {
        Binding(
            get: {
                guard activePicker?.source == .photoLibrary else { return nil }
                return activePicker
            },
            set: { activePicker = $0 }
        )
    }

    private func imagePicker(for picker: ActiveImagePicker) -> some View {
        ImagePicker(
            source: picker.source,
            image: picker.target == .obverse ? $obverseImage : $reverseImage,
            saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
            onMultiStampImage: { image in
                Task { await prepareBulkIdentification(from: image) }
            }
        )
    }

    private func resetCapture() {
        obverseImage = nil
        reverseImage = nil
        selectedPickerTarget = .obverse
        activePicker = nil
        result = nil
        errorMessage = nil
        isIdentifying = false
        isPreparingBulkCapture = false
    }

    private var scanHero: some View {
        Text("Photograph the front. Add the back for gum, hinges, or faults.")
            .font(.subheadline)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .padding(.horizontal, 8)
    }

    private var capturePanel: some View {
        VStack(spacing: 10) {
            StampSideSelector(selection: $selectedPickerTarget)

            SelectedImageView(
                title: selectedPickerTarget.title,
                image: selectedImage,
                showsTitle: false,
                isScanning: isIdentifying && selectedPickerTarget == .obverse
            )
            .contentShape(Rectangle())
            .onTapGesture {
                openCameraForSelectedImageIfEmpty()
            }

            imageActions(for: selectedPickerTarget)
        }
    }

    private var selectedImage: UIImage? {
        switch selectedPickerTarget {
        case .obverse:
            return obverseImage
        case .reverse:
            return reverseImage
        }
    }

    private func openCameraForSelectedImageIfEmpty() {
        guard selectedImage == nil, isCameraAvailable else { return }
        activePicker = ActiveImagePicker(target: selectedPickerTarget, source: .camera)
    }

    private var hasSelectedImages: Bool {
        obverseImage != nil || reverseImage != nil
    }

    private func imageActions(for target: PickerTarget) -> some View {
        HStack(spacing: 12) {
            Button {
                activePicker = ActiveImagePicker(target: target, source: .camera)
            } label: {
                Label {
                    Text("Camera")
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } icon: {
                    Image(systemName: "camera")
                }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!isCameraAvailable)

            Button {
                activePicker = ActiveImagePicker(target: target, source: .photoLibrary)
            } label: {
                Image(systemName: "photo.on.rectangle")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Photos")

            Button {
                obverseImage = nil
                reverseImage = nil
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.bordered)
            .disabled(!hasSelectedImages)
            .accessibilityLabel("Reset")
        }
    }

    private func identify() async {
        isIdentifying = true
        defer { isIdentifying = false }

        do {
            guard let obverseImage else { throw StampIdentificationError.missingImage }
            ImageStorage.clearTemporarySegmentFiles()

            if let reverseImage {
                result = try await identifySingleStamp(obverse: obverseImage, reverse: reverseImage)
                return
            }

            let segments = try await Task.detached(priority: .userInitiated) {
                try StampImageSegmenter.segments(from: obverseImage)
            }.value

            if segments.count >= 2 {
                do {
                    result = try await identifySegments(segments)
                    return
                } catch {
                    // Keep the crop files available; the whole-image fallback can still attach them to matching tabs.
                }
            }

            let wholeImageResult = try await identifier.identify(obverse: obverseImage, reverse: nil)
            if wholeImageResult.hasMultipleIdentifications,
               segments.count == wholeImageResult.identifications.count {
                result = IdentificationResult(
                    identifications: wholeImageResult.identifications,
                    rawResponse: wholeImageResult.rawResponse,
                    obverseImageURLs: segments.map(\.temporaryImageURL)
                )
            } else {
                segments.forEach { ImageStorage.deleteTemporaryFile(at: $0.temporaryImageURL) }
                result = wholeImageResult
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareBulkIdentification(from image: UIImage) async {
        isPreparingBulkCapture = true
        defer { isPreparingBulkCapture = false }

        do {
            let stampImages = try await Task.detached(priority: .userInitiated) {
                try StampImageSegmenter.images(from: image)
            }.value
            guard stampImages.count >= 2 else {
                throw StampIdentificationError.identificationFailed("Could not find multiple full stamps in the image. Try placing the stamps on a plain, contrasting background with space between each stamp.")
            }
            appState.showBulkIdentification(images: stampImages)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func identifySingleStamp(obverse: UIImage, reverse: UIImage) async throws -> IdentificationResult {
        let identificationResult = try await identifier.identify(obverse: obverse, reverse: reverse)
        guard identificationResult.hasMultipleIdentifications else { return identificationResult }

        return IdentificationResult(
            identification: identificationResult.identification,
            rawResponse: identificationResult.rawResponse
        )
    }

    private func identifySegments(_ segments: [StampImageSegment]) async throws -> IdentificationResult {
        var identifications: [StampIdentification] = []
        var obverseImageURLs: [URL?] = []
        var rawResponses: [String] = []

        for segment in segments {
            let segmentResult = try await identifier.identify(obverseImageURL: segment.temporaryImageURL)
            rawResponses.append(segmentResult.rawResponse)

            for identification in segmentResult.identifications {
                identifications.append(identification)
                obverseImageURLs.append(segment.temporaryImageURL)
            }
        }

        guard !identifications.isEmpty else { throw StampIdentificationError.invalidResponse }
        return IdentificationResult(
            identifications: identifications,
            rawResponse: rawResponses.joined(separator: "\n\n"),
            obverseImageURLs: obverseImageURLs
        )
    }
}

private struct ActiveImagePicker: Identifiable {
    let target: PickerTarget
    let source: ImagePicker.Source

    var id: String { "\(target.rawValue)-\(source.id)" }
}

private struct StampSideSelector: View {
    @Binding var selection: PickerTarget

    var body: some View {
        HStack(spacing: 2) {
            StampSideSegment(
                title: "OBVERSE",
                systemImage: "rectangle.portrait",
                isSelected: selection == .obverse
            ) {
                selection = .obverse
            }

            StampSideSegment(
                title: "REVERSE",
                systemImage: "arrow.triangle.2.circlepath",
                isSelected: selection == .reverse
            ) {
                selection = .reverse
            }
        }
        .padding(3)
        .background(Color(.secondarySystemFill), in: Capsule())
        .accessibilityElement(children: .contain)
    }
}

private struct StampSideSegment: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } icon: {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
            }
            .labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color(.systemGray3))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private enum PickerTarget: String {
    case obverse
    case reverse

    var title: String {
        switch self {
        case .obverse:
            return String(localized: "Obverse")
        case .reverse:
            return String(localized: "Reverse")
        }
    }
}

extension ImagePicker.Source {
    var id: String {
        switch self {
        case .camera:
            return "camera"
        case .photoLibrary:
            return "photoLibrary"
        }
    }
}

extension IdentificationResult: Identifiable {
    var id: String { rawResponse + identification.displayTitle }
}

private extension IdentificationResult {
    var isPlateBlockOrBlockOfFour: Bool {
        guard identifications.count == 1 else { return false }
        return identification.isPlateBlockOrBlockOfFour
    }
}

private extension StampIdentification {
    var isPlateBlockOrBlockOfFour: Bool {
        let normalizedFormat = format
            .lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        return normalizedFormat.contains("plate block")
            || normalizedFormat.contains("block of 4")
            || normalizedFormat.contains("block of four")
    }
}
