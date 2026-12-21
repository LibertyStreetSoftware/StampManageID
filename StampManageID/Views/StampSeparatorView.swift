import PhotosUI
import SwiftUI
import UIKit

struct StampSeparatorView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @State private var request: SeparationRequest?
    @State private var photoItem: PhotosPickerItem?
    @State private var cameraImage: UIImage?
    @State private var showsCamera = false
    @State private var showsSubscription = false
    @State private var stamps: [SeparatedStamp] = []
    @State private var savedIDs: Set<UUID> = []
    @State private var selection: UUID?
    @State private var compactDestination: UUID?
    @State private var failure: LocalizedStringKey?

    let onBulkIdentify: ([UIImage]) -> Void

    init(sourceImage: UIImage? = nil, onBulkIdentify: @escaping ([UIImage]) -> Void) {
        _request = State(initialValue: sourceImage.map { SeparationRequest(source: .image($0)) })
        self.onBulkIdentify = onBulkIdentify
    }

    var body: some View {
        VStack(spacing: 0) {
            sourceControls
                .padding()

            Divider()

            if request != nil {
                ProgressView("Separating stamps...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failure {
                ContentUnavailableView("Couldn’t Separate Stamps", systemImage: "exclamationmark.circle", description: Text(failure))
            } else if stamps.isEmpty {
                ContentUnavailableView(
                    "Separate Stamps",
                    systemImage: "rectangle.split.2x2",
                    description: Text("Photograph two or more stamps from above. Leave space between them and use a plain, contrasting background.")
                )
            } else if horizontalSizeClass == .regular {
                HStack(spacing: 0) {
                    stampList
                        .frame(minWidth: 190, idealWidth: 240, maxWidth: 280)
                    Divider()
                    Group {
                        if let stamp = stamps.first(where: { $0.id == selection }) {
                            preview(for: stamp)
                        } else {
                            ContentUnavailableView("Select a Stamp", systemImage: "rectangle.stack")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                stampList
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Stamp Separator")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $compactDestination) { id in
            if let stamp = stamps.first(where: { $0.id == id }) {
                preview(for: stamp)
            }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            ImagePicker(
                source: .camera,
                image: $cameraImage,
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                captureMode: .separator
            )
            .ignoresSafeArea()
        }
        .subscriptionPaywall(isPresented: $showsSubscription)
        .onChange(of: cameraImage) { _, image in
            guard let image else { return }
            separate(.image(image))
            cameraImage = nil
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            separate(.photo(item))
            photoItem = nil
        }
        .onChange(of: horizontalSizeClass) { _, sizeClass in
            compactDestination = sizeClass == .regular ? nil : selection
        }
        .task(id: request?.id) {
            guard let request else { return }
            await runSeparation(request)
        }
    }

    private var pendingStamps: [SeparatedStamp] {
        stamps.filter { !savedIDs.contains($0.id) }
    }

    private var sourceControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { sourceButtons }
            VStack(alignment: .leading, spacing: 8) { sourceButtons }
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var sourceButtons: some View {
        Button {
            showsCamera = true
        } label: {
            Label("Camera", systemImage: "camera")
        }
        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

        PhotosPicker(selection: $photoItem, matching: .images) {
            Label("Photos", systemImage: "photo.on.rectangle")
        }

        if !pendingStamps.isEmpty {
            Button {
                guard appState.hasActiveSubscription else {
                    showsSubscription = true
                    return
                }
                onBulkIdentify(pendingStamps.map(\.image))
            } label: {
                Label("Identify All", systemImage: appState.hasActiveSubscription ? "rectangle.stack" : "lock")
            }
        }
    }

    private var stampList: some View {
        List {
            Section {
                ForEach(stamps) { stamp in
                    Button {
                        selection = stamp.id
                        if horizontalSizeClass != .regular {
                            compactDestination = stamp.id
                        }
                    } label: {
                        stampRow(stamp)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isHighlighted(stamp) ? .isSelected : [])
                    .listRowBackground(isHighlighted(stamp) ? Color.accentColor.opacity(0.15) : nil)
                }
            } header: {
                Text("\(stamps.count) stamps")
            }
        }
        .listStyle(.plain)
    }

    private func stampRow(_ stamp: SeparatedStamp) -> some View {
        HStack(spacing: 12) {
            Image(uiImage: stamp.image)
                .resizable()
                .scaledToFit()
                .padding(4)
                .frame(width: 56, height: 56)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(stamp.title)
                    .font(.headline)
                if savedIDs.contains(stamp.id) {
                    Text("Saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)

            if horizontalSizeClass != .regular {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private func isHighlighted(_ stamp: SeparatedStamp) -> Bool {
        horizontalSizeClass == .regular && selection == stamp.id
    }

    private func preview(for stamp: SeparatedStamp) -> some View {
        SeparatorStampPreview(stamp: stamp, isSaved: savedIDs.contains(stamp.id)) {
            savedIDs.insert(stamp.id)
        }
        .id(stamp.id)
    }

    private func separate(_ source: ImageSource) {
        request = SeparationRequest(source: source)
        stamps = []
        savedIDs = []
        selection = nil
        compactDestination = nil
        failure = nil
    }

    private func runSeparation(_ request: SeparationRequest) async {
        let extraction = Task.detached(priority: .userInitiated) {
            let image: UIImage
            switch request.source {
            case .image(let capturedImage):
                image = capturedImage
            case .photo(let item):
                guard let data = try await item.loadTransferable(type: Data.self),
                      let decodedImage = UIImage(data: data) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                image = decodedImage
            }

            try Task.checkCancellation()
            return try StampImageSegmenter.separatedImages(from: image)
        }

        do {
            let images = try await withTaskCancellationHandler {
                try await extraction.value
            } onCancel: {
                extraction.cancel()
            }
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            stamps = images.enumerated().map { index, image in
                SeparatedStamp(image: image, title: String(localized: "Stamp \(index + 1)"))
            }
            if stamps.isEmpty {
                failure = "Try again with two or more complete stamps, spaced apart on a contrasting background."
            }
        } catch {
            guard !Task.isCancelled, self.request?.id == request.id else { return }
            failure = "Try taking a new photo or choosing another one."
        }

        self.request = nil
    }

    private struct SeparationRequest: Sendable {
        let id = UUID()
        let source: ImageSource
    }

    private enum ImageSource: Sendable {
        case image(UIImage)
        case photo(PhotosPickerItem)
    }
}

private struct SeparatedStamp: Identifiable {
    let id = UUID()
    let image: UIImage
    let title: String
}

private struct SeparatorStampPreview: View {
    @EnvironmentObject private var appState: AppState
    @State private var showsSubscription = false
    @State private var scanPhase: StampScanPhase = .idle
    @State private var review: IdentificationReview?
    @State private var errorMessage: String?

    private var isIdentifying: Bool { scanPhase.isBusy }

    let stamp: SeparatedStamp
    let isSaved: Bool
    let onSave: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SelectedImageView(title: stamp.title, image: stamp.image, showsTitle: false, scanPhase: scanPhase)

                if isSaved {
                    Label("Saved", systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Button {
                        if appState.isIdentificationAccessAllowed {
                            scanPhase = .scanning
                        } else {
                            showsSubscription = true
                        }
                    } label: {
                        if scanPhase == .identified {
                            Text("Identified")
                        } else if isIdentifying {
                            ProgressView("Identifying...")
                        } else {
                            Label("Identify Stamp", systemImage: "viewfinder")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isIdentifying)
                }
            }
            .frame(maxWidth: 640)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(stamp.title)
        .navigationBarTitleDisplayMode(.inline)
        .subscriptionPaywall(isPresented: $showsSubscription)
        .task(id: isIdentifying) {
            if isIdentifying { await identify() }
        }
        .sheet(item: $review) { review in
            IdentificationResultView(
                result: review.result,
                obverseImage: stamp.image,
                reverseImage: nil,
                actions: .init(
                    save: { _ in
                        self.review = nil
                        onSave()
                    },
                    discard: { self.review = nil }
                )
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
    }

    private func identify() async {
        defer { if scanPhase.isBusy { scanPhase = .idle } }

        do {
            let match = try await GeminiStampIdentifier().identify(obverse: stamp.image, reverse: nil)
            async let framed = match.framingSingleStamp(in: stamp.image)
            try await $scanPhase.confirmIdentification(title: match.identification.displayTitle)
            let prepared = await framed
            try Task.checkCancellation()
            review = IdentificationReview(result: prepared.hasMultipleIdentifications
                ? IdentificationResult(identification: prepared.identification, rawResponse: prepared.rawResponse)
                : prepared)
        } catch {
            guard !Task.isCancelled else { return }
            scanPhase = .failed
            errorMessage = error.localizedDescription
        }
    }

    private struct IdentificationReview: Identifiable {
        let id = UUID()
        let result: IdentificationResult
    }
}
