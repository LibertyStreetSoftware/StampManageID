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
    @State private var scanPhase: StampScanPhase = .idle
    @State private var pendingFrontPhoto: UIImage?
    @State private var separationTask: Task<Void, Never>?
    @State private var result: IdentificationResult?
    @State private var errorMessage: String?

    private let identifier = GeminiStampIdentifier()

    private var isIdentifying: Bool { scanPhase.isBusy }

    private var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    scanHero

                    capturePanel
                        .disabled(isIdentifying || isCheckingFrontPhoto)

                    Button {
                        selectedPickerTarget = .obverse
                        scanPhase = .scanning
                    } label: {
                        HStack {
                            if scanPhase == .identified {
                                Text("Identified")
                            } else {
                                if isIdentifying { ProgressView() }
                                Text(isIdentifying ? "Identifying..." : "Identify Stamp")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                    .disabled(obverseImage == nil || isIdentifying || isCheckingFrontPhoto)
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 96)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Identification")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: cameraPickerBinding, onDismiss: checkPendingFrontPhoto) { picker in
                imagePicker(for: picker)
            }
            .sheet(item: photoLibraryPickerBinding, onDismiss: checkPendingFrontPhoto) { picker in
                imagePicker(for: picker)
            }
            .task(id: isIdentifying) {
                if isIdentifying { await identify() }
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
            .onChange(of: obverseImage) { if scanPhase == .failed { scanPhase = .idle } }
            .onChange(of: reverseImage) { if scanPhase == .failed { scanPhase = .idle } }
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
                if isCheckingFrontPhoto {
                    ProgressView("Separating stamps...")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .onDisappear {
            separationTask?.cancel()
            separationTask = nil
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
            onFrontPhoto: picker.target == .obverse ? { fullPhoto, framedPhoto in
                obverseImage = framedPhoto
                pendingFrontPhoto = fullPhoto
            } : nil
        )
    }

    private func resetCapture() {
        obverseImage = nil
        reverseImage = nil
        selectedPickerTarget = .obverse
        activePicker = nil
        result = nil
        errorMessage = nil
        scanPhase = .idle
        separationTask?.cancel()
        separationTask = nil
        pendingFrontPhoto = nil
    }

    private var scanHero: some View {
        Text("Photograph the front. Add the back for gum, hinges, or faults.")
            .font(.footnote)
            .lineLimit(3)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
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
                scanPhase: selectedPickerTarget == .obverse ? scanPhase : .idle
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
        defer { if scanPhase.isBusy { scanPhase = .idle } }

        do {
            guard let obverseImage else { throw StampIdentificationError.missingImage }
            ImageStorage.clearTemporarySegmentFiles()
            let match = try await identifySingleStamp(obverse: obverseImage, reverse: reverseImage)
            try await $scanPhase.confirmIdentification(title: match.identification.displayTitle)
            result = match
        } catch {
            guard !Task.isCancelled else { return }
            scanPhase = .failed
            errorMessage = error.localizedDescription
        }
    }

    private var isCheckingFrontPhoto: Bool {
        pendingFrontPhoto != nil || separationTask != nil
    }

    private func checkPendingFrontPhoto() {
        guard let image = pendingFrontPhoto else { return }
        pendingFrontPhoto = nil
        separationTask?.cancel()
        separationTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try StampImageSegmenter.automaticallySeparatedImages(from: image)
            }
            let crops = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else { return }
            separationTask = nil
            // Single or uncertain captures stay available for normal identification.
            guard let crops, crops.count >= 2 else { return }
            appState.showBulkIdentification(images: crops)
        }
    }

    private func identifySingleStamp(obverse: UIImage, reverse: UIImage?) async throws -> IdentificationResult {
        let identificationResult = try await identifier.identify(obverse: obverse, reverse: reverse)
        guard identificationResult.hasMultipleIdentifications else { return identificationResult }

        return IdentificationResult(
            identification: identificationResult.identification,
            rawResponse: identificationResult.rawResponse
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
                title: PickerTarget.obverse.title.uppercased(),
                systemImage: "rectangle.portrait",
                isSelected: selection == .obverse
            ) {
                selection = .obverse
            }

            StampSideSegment(
                title: PickerTarget.reverse.title.uppercased(),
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
