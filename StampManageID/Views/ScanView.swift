import AVFoundation
import SwiftUI
import UIKit

enum IdentifyStart: String {
    case camera, photos, ask
    static let storageKey = "identifyStart"
    static let automaticKey = "automaticallyIdentifyAfterCapture"
}

enum StampPhotoSide {
    case front, back
}

struct StampScanDraft {
    let id = UUID()
    let front: UIImage
    let fromPhotos: Bool
    var back: UIImage?
    var issue: StampCaptureCheck.Issue?
    let allowsMultiple: Bool
    // A tab switch can interrupt the initial check. Resume it on the same front.
    var needsCheck = true
}

struct ScanView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(IdentifyStart.storageKey) private var identifyStart = IdentifyStart.camera
    @AppStorage(IdentifyStart.automaticKey) private var automaticID = true
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @Binding var draft: StampScanDraft?
    @State private var started = false
    @State private var cameraSide: StampPhotoSide?
    @State private var photosSide: StampPhotoSide = .front
    @State private var showsPhotos = false
    @State private var pickedPhoto: UIImage?
    @State private var reviewSide: StampPhotoSide = .front
    @State private var scanPhase: StampScanPhase = .idle
    @State private var result: IdentificationResult?
    @State private var scanNext = false
    @State private var errorMessage: String?
    @State private var cameraAccess = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var cameraFailedToStart = false

    var identifyStamp: (UIImage, UIImage?) async throws -> IdentificationResult = { front, back in
        try await GeminiStampIdentifier().identify(obverse: front, reverse: back)
    }

    private var cameraAvailable: Bool {
        !cameraFailedToStart && UIImagePickerController.isSourceTypeAvailable(.camera)
            && (cameraAccess == .authorized || cameraAccess == .notDetermined)
    }

    private var busy: Bool { scanPhase.isBusy || draft?.needsCheck == true }

    private var title: LocalizedStringKey {
        if busy || draft == nil { return "Identify Stamps" }
        return draft?.issue == nil ? "Review Stamp" : "Check Photo"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if let cameraSide {
                    IdentifyCamera(
                        side: cameraSide,
                        saveCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                        onImage: { photo, allowsMultiple in
                            receive(photo, side: cameraSide, fromPhotos: false, allowsMultiple: allowsMultiple)
                        },
                        onPhotos: { openPhotos(for: cameraSide) },
                        onUnavailable: {
                            cameraFailedToStart = true
                            self.cameraSide = nil
                        },
                        onCancel: {
                            cameraAccess = AVCaptureDevice.authorizationStatus(for: .video)
                            self.cameraSide = nil
                        }
                    )
                    .toolbar(.hidden, for: .navigationBar)
                } else if let draft {
                    review(draft)
                } else {
                    sourceChoices
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard !started else { return }
                started = true
                if draft == nil { startScan() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    cameraAccess = AVCaptureDevice.authorizationStatus(for: .video)
                    cameraFailedToStart = false
                }
            }
            .sheet(isPresented: $showsPhotos, onDismiss: finishPhotoSelection) {
                ImagePicker(
                    source: .photoLibrary,
                    image: $pickedPhoto,
                    saveCameraCapturesToPhotoLibrary: false
                )
            }
            .task(id: draft?.id) {
                if let draft, draft.needsCheck {
                    await checkFrontPhoto(draft)
                }
            }
            .task(id: scanPhase.isBusy) {
                if scanPhase.isBusy { await identify() }
            }
            .identificationPresentation(item: $result, onDismiss: {
                guard scanNext else { return }
                scanNext = false
                startScan()
            }) { result in
                IdentificationResultView(
                    result: result,
                    obverseImage: draft?.front,
                    reverseImage: draft?.back,
                    onScanNext: { scanNext = true },
                    identifyBack: identifyStamp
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
    }

    private func startScan() {
        draft = nil
        scanPhase = .idle
        reviewSide = .front
        switch identifyStart {
        case .camera where cameraAvailable: cameraSide = .front
        case .photos: openPhotos(for: .front)
        default: break
        }
    }

    private func openPhotos(for side: StampPhotoSide) {
        cameraSide = nil
        photosSide = side
        showsPhotos = true
    }

    private func finishPhotoSelection() {
        guard let pickedPhoto else { return }
        self.pickedPhoto = nil
        receive(pickedPhoto, side: photosSide, fromPhotos: true, allowsMultiple: true)
    }

    private func receive(_ photo: UIImage, side: StampPhotoSide, fromPhotos: Bool, allowsMultiple: Bool) {
        guard appState.selectedTab == .identification else { return }
        cameraSide = nil
        scanPhase = .idle
        reviewSide = side
        switch side {
        case .front:
            draft = StampScanDraft(front: photo, fromPhotos: fromPhotos, allowsMultiple: allowsMultiple)
        case .back:
            draft?.back = photo
        }
    }

    private var sourceChoices: some View {
        ScrollView {
            VStack(spacing: 14) {
                ZStack {
                    Image("introStampGB")
                        .resizable().scaledToFit().frame(width: 155)
                        .rotationEffect(.degrees(-14)).offset(x: -42)
                    Image("introStampCanada")
                        .resizable().scaledToFit().frame(width: 124)
                        .rotationEffect(.degrees(10)).offset(x: 43)
                }
                .shadow(color: .black.opacity(0.18), radius: 8, y: 6)
                .accessibilityHidden(true)
                .padding(.vertical, 30)

                Text("Start with the front").font(.title2.bold())
                Text(cameraAvailable
                     ? "Take a photo of your stamp or choose one you already have."
                     : "Choose a photo of the front of your stamp.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 14)

                if cameraAvailable {
                    Button { cameraSide = .front } label: {
                        Label("Take Photo", systemImage: "camera")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stampTeal)
                }

                Button { openPhotos(for: .front) } label: {
                    Label("Choose From Photos", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)

                if cameraAccess == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Allow Camera Access in Settings", destination: url)
                        .font(.subheadline)
                        .padding(.top, 8)
                }
            }
            .font(.headline)
            .frame(maxWidth: 440)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private func review(_ images: StampScanDraft) -> some View {
        StampPanelLayout(spacing: 14) { split in
            SelectedImageView(
                title: String(localized: "Front"),
                image: reviewSide == .back ? images.back ?? images.front : images.front,
                showsTitle: false,
                scanPhase: images.needsCheck ? .scanning : scanPhase,
                fillsPanel: split
            )
        } controls: { _ in
            if result != nil {
                EmptyView()
            } else if busy {
                VStack(spacing: 18) {
                    if scanPhase == .identified {
                        Label("Identified", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Color.stampTeal)
                    } else {
                        HStack {
                            ProgressView()
                            Text(images.needsCheck ? "Checking Photo…" : "Identifying stamp…")
                        }
                        Button("Cancel") {
                            draft?.needsCheck = false
                            scanPhase = .idle
                        }
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.top)
            } else if let issue = images.issue {
                Label {
                    Text(issue.guidance)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                let choosePhoto = images.fromPhotos || !cameraAvailable
                Button {
                    if choosePhoto { openPhotos(for: .front) } else { cameraSide = .front }
                } label: {
                    Text(choosePhoto ? "Choose Another Photo" : "Retake Photo")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.stampTeal)
                Button("Use This Photo", action: beginIdentification)
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                manualControls(images)
            }
        }
        .toolbar {
            if !busy && result == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Scan", systemImage: "plus.viewfinder", action: startScan)
                }
            }
        }
    }

    private func beginIdentification() {
        draft?.issue = nil
        reviewSide = .front
        scanPhase = .scanning
    }

    @ViewBuilder
    private func manualControls(_ images: StampScanDraft) -> some View {
        if images.back != nil {
            Picker("Stamp Side", selection: $reviewSide) {
                Text("Front").tag(StampPhotoSide.front)
                Text("Back").tag(StampPhotoSide.back)
            }
            .pickerStyle(.segmented)
        }
        ViewThatFits(in: .horizontal) {
            HStack { reviewActions(hasBack: images.back != nil) }
                .fixedSize(horizontal: true, vertical: false)
            VStack { reviewActions(hasBack: images.back != nil) }
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.bordered)
        .controlSize(.large)

        if images.back == nil {
            Text("A back photo is optional. It helps check the gum and hinges.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }

        Button(action: beginIdentification) {
            Text("Identify Stamp")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .buttonStyle(.borderedProminent)
        .tint(.stampTeal)
    }

    @ViewBuilder
    private func reviewActions(hasBack: Bool) -> some View {
        Menu {
            if reviewSide == .back {
                Section("Reverse Picture") { sourceButtons(for: .back) }
                Button("Remove Back Photo", role: .destructive) {
                    reviewSide = .front
                    draft?.back = nil
                }
            } else {
                sourceButtons(for: .front)
            }
        } label: {
            Label("Change Photo", systemImage: "arrow.triangle.2.circlepath")
        }
        if !hasBack {
            Menu {
                Section("Reverse Picture") { sourceButtons(for: .back) }
            } label: {
                Label("Add Back", systemImage: "plus.circle")
            }
            .menuOrder(.fixed)
        }
    }

    @ViewBuilder
    private func sourceButtons(for side: StampPhotoSide) -> some View {
        if cameraAvailable {
            Button("Take Photo", systemImage: "camera") { cameraSide = side }
        }
        Button("Choose From Photos", systemImage: "photo.on.rectangle") { openPhotos(for: side) }
    }

    private func identify() async {
        guard let images = draft, !images.needsCheck else { return }
        defer { if !Task.isCancelled, scanPhase.isBusy { scanPhase = .idle } }

        do {
            try Task.checkCancellation()
            guard appState.isIdentificationAccessAllowed else {
                errorMessage = String(localized: "Identification requires an active subscription.")
                return
            }
            ImageStorage.clearTemporarySegmentFiles()
            let match = try await identifyStamp(images.front, images.back)
            guard draft?.id == images.id, scanPhase == .scanning, appState.selectedTab == .identification else { return }
            async let framed = match.framingSingleStamp(in: images.front)
            try await $scanPhase.confirmIdentification(title: match.identification.displayTitle)
            let prepared = await framed
            guard !Task.isCancelled, draft?.id == images.id, appState.selectedTab == .identification else { return }
            result = prepared.hasMultipleIdentifications
                ? IdentificationResult(identification: prepared.identification, rawResponse: prepared.rawResponse)
                : prepared
        } catch {
            guard !Task.isCancelled else { return }
            scanPhase = .failed
            errorMessage = error.localizedDescription
        }
    }

    private func checkFrontPhoto(_ images: StampScanDraft) async {
        let automatic = automaticID
        let worker = Task.detached(priority: .userInitiated) {
            try StampCaptureCheck.evaluate(front: images.front, allowsMultiple: images.allowsMultiple, automatic: automatic)
        }
        let decision = await withTaskCancellationHandler {
            try? await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, appState.selectedTab == .identification,
              draft?.id == images.id, draft?.needsCheck == true else { return }
        draft?.needsCheck = false
        switch decision {
        case .bulk(let crops):
            draft = nil
            appState.showBulkIdentification(images: crops)
        case .identify:
            beginIdentification()
        case .review(let issue):
            draft?.issue = issue
        case nil:
            break // Preserve the photo for manual review if detection failed.
        }
    }
}

private extension StampCaptureCheck.Issue {
    var guidance: LocalizedStringKey {
        switch self {
        case .blurry: "The stamp may be out of focus. Try a sharper photo."
        case .lighting: "The photo may be too dark or washed out. Try even lighting."
        case .clipped: "A stamp edge appears cut off. Use a new photo with all four edges visible."
        case .tooSmall: "The stamp looks small. Move closer and keep all four edges in view."
        }
    }
}

private extension View {
    @ViewBuilder
    func identificationPresentation<Content: View>(
        item: Binding<IdentificationResult?>,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: @escaping (IdentificationResult) -> Content
    ) -> some View {
        // A form sheet is confined to one side of the fold. Use the whole
        // display throughout review so folding never swaps presentations.
        if #available(iOS 27.1, *) {
            fullScreenCover(item: item, onDismiss: onDismiss, content: content)
        } else {
            sheet(item: item, onDismiss: onDismiss, content: content)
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
