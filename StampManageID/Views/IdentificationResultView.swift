import AVFoundation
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
    private let originalFront: UIImage?
    private let initialReverseImage: UIImage?
    var actions: Actions?
    let onScanNext: (() -> Void)?
    private let identifyBack: (UIImage, UIImage) async throws -> IdentificationResult
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false

    // A bulk item owns its draft across transitions between a sheet and
    // the detail column. Standalone results own their draft locally.
    @Observable
    final class Draft {
        var identifications: [StampIdentification]
        var frontOverride: UIImage?
        var reverseImage: UIImage?
        var backResponse: String?
        var selectedIndex = 0
        var isSaving = false

        init(result: IdentificationResult, reverseImage: UIImage?) {
            identifications = result.identifications
            self.reverseImage = reverseImage
        }
    }

    @State private var draft: Draft
    @State private var selectedPreviewImage: UIImage?
    @State private var saveMessage: String?
    @State private var shareItem: PDFShareItem?
    @State private var errorMessage: String?
    @State private var isPreparingShare = false
    @State private var isShowingDiscardConfirmation = false
    @State private var isShowingCenteringAnalyzer = false
    @State private var isShowingPerforationGauge = false
    @State private var isShowingEditSheet = false
    @State private var isCroppingFront = false
    @State private var backSource: ImagePicker.Source?
    @State private var pendingBack: UIImage?
    @State private var isCheckingBack = false
    @State private var confirmNext = false

    init(
        result: IdentificationResult,
        obverseImage: UIImage?,
        reverseImage: UIImage?,
        draft: Draft? = nil,
        actions: Actions? = nil,
        onScanNext: (() -> Void)? = nil,
        identifyBack: @escaping (UIImage, UIImage) async throws -> IdentificationResult = { front, back in
            try await GeminiStampIdentifier().identify(obverse: front, reverse: back)
        }
    ) {
        self.result = result
        self.originalFront = obverseImage
        self.initialReverseImage = reverseImage
        self.actions = actions
        self.onScanNext = onScanNext
        self.identifyBack = identifyBack
        _draft = State(initialValue: draft ?? Draft(result: result, reverseImage: reverseImage))
    }

    private var obverseImage: UIImage? {
        draft.frontOverride ?? result.framedObverse ?? originalFront
    }

    private var selectedIdentification: StampIdentification {
        guard draft.identifications.indices.contains(draft.selectedIndex) else {
            return draft.identifications.first ?? result.identification
        }
        return draft.identifications[draft.selectedIndex]
    }

    private var selectedRows: [StampFieldRow] {
        selectedIdentification.fieldRows.filter { row in
            if row.label == "Hinge & Gum" { return !selectedIdentification.manualHingeCondition.isEmpty }
            return row.label != "Stamp Size"
        }
    }

    private func isBackDetail(_ row: StampFieldRow) -> Bool {
        draft.backResponse != nil && ["Gum Type", "Faults", "Condition", "Condition Notes"].contains(row.label)
    }

    private var saveButtonTitle: String {
        result.hasMultipleIdentifications ? String(localized: "Save All") : String(localized: "Save")
    }

    private var hasFrontImage: Bool {
        obverseImage != nil || result.obverseImageURL(at: draft.selectedIndex) != nil
    }

    private var selectedFrontImage: UIImage? {
        result.obverseImage(at: draft.selectedIndex) ?? obverseImage
    }

    var body: some View {
        NavigationStack {
            StampPanelLayout(splitsWhenFlat: actions == nil) { split in
                Text("Identification")
                    .font(.title.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                if result.hasMultipleIdentifications {
                    Picker("Stamp", selection: $draft.selectedIndex) {
                        ForEach(result.identifications.indices, id: \.self) { index in
                            Text("Stamp \(index + 1)").tag(index)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.selectedIndex) { _, _ in
                        shareItem = nil
                        loadSelectedPreviewImage()
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    photoRow(expanded: split)
                    if !result.hasMultipleIdentifications, draft.reverseImage != nil, selectedIdentification.manualHingeCondition.isEmpty {
                        HingeConditionView(condition: selectedIdentification.hingeCondition)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(selectedIdentification.displayTitle)
                            .font(.title3.bold())
                        Text(selectedIdentification.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if draft.backResponse != nil {
                        ForEach(selectedRows.filter(isBackDetail)) { row in
                            Divider()
                            FieldValueView(row: row)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } controls: { _ in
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
                        guard draft.identifications.indices.contains(draft.selectedIndex) else { return }
                        draft.identifications[draft.selectedIndex].scottNumber = number
                        shareItem = nil
                    }
                    .id(selectedIdentification.id)
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .disabled(draft.isSaving)
                }

                let rows = selectedRows.filter { !isBackDetail($0) }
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

                if !selectedIdentification.topics.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Topics")
                            .font(.headline)

                        StampTopicLayout {
                            ForEach(selectedIdentification.topics, id: \.self) { topic in
                                StampTopicLabel(topic: topic)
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
            .disabled(isCheckingBack)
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
                    if onScanNext != nil {
                        shareButton
                    } else {
                        Button {
                            saveStamp()
                        } label: {
                            HStack(spacing: 6) {
                                if draft.isSaving {
                                    ProgressView()
                                } else {
                                    Image(systemName: "tray.and.arrow.down")
                                }
                                Text(draft.isSaving ? "Saving..." : saveButtonTitle)
                            }
                        }
                        .disabled(draft.isSaving || isCheckingBack)
                    }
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
                if onScanNext != nil {
                    VStack(spacing: 2) {
                        Button(action: saveStamp) {
                            Label("Add to Collection", systemImage: "plus")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.stampTeal)
                        Button {
                            if draft.identifications != result.identifications || draft.reverseImage !== initialReverseImage
                                || draft.frontOverride != nil {
                                confirmNext = true
                            } else {
                                nextScan()
                            }
                        } label: {
                            Label("Scan Next", systemImage: "viewfinder")
                                .frame(minHeight: 44)
                        }
                        .confirmationDialog("Discard Identification?", isPresented: $confirmNext, titleVisibility: .visible) {
                            Button("Discard", role: .destructive, action: nextScan)
                            Button("Keep Editing", role: .cancel) {}
                        } message: {
                            Text("This identification will be lost if you discard it.")
                        }
                    }
                    .disabled(draft.isSaving || isCheckingBack)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .background(.regularMaterial)
                } else {
                    shareButton
                        .frame(width: 52, height: 52)
                        .background(.regularMaterial, in: Circle())
                        .overlay { Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1) }
                        .padding(.trailing, 20)
                        .padding(.bottom, 12)
                }
            }
            .sheet(item: $backSource, onDismiss: { isCheckingBack = pendingBack != nil }) { source in
                ImagePicker(source: source, image: $pendingBack,
                            saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                            cameraSide: .back)
            }
            .task(id: isCheckingBack) {
                if isCheckingBack { await checkBack() }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(activityItems: [item.url])
            }
            .fullScreenCover(isPresented: $isCroppingFront) {
                if let obverseImage {
                    StampImageCropView(image: obverseImage, onCancel: { isCroppingFront = false }) { image in
                        chooseFront(image)
                        isCroppingFront = false
                    }
                }
            }
            .sheet(isPresented: $isShowingCenteringAnalyzer) {
                CenteringAnalyzerSheet(
                    sourceImage: selectedFrontImage,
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
                    reverseImage: result.hasMultipleIdentifications ? nil : draft.reverseImage,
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
            if actions == nil && !isShowingCenteringAnalyzer && !isShowingPerforationGauge && !isShowingEditSheet && !isCroppingFront {
                cleanupTemporarySegmentFiles()
            }
        }
    }

    private func photoRow(expanded: Bool) -> some View {
        let reverse = result.hasMultipleIdentifications ? nil : draft.reverseImage
        let cropSource = !result.hasMultipleIdentifications && result.obverseImageURL(at: 0) == nil ? originalFront : nil
        let singleThumbnail = !expanded && onScanNext == nil && reverse == nil && cropSource != nil

        return HStack(spacing: 6) {
            if singleThumbnail {
                // Balance the flexible controls column so the thumbnail stays centered.
                Color.clear
            }
            previewImage(selectedPreviewImage, expanded: expanded)
                .frame(maxWidth: singleThumbnail ? nil : .infinity)
            if let reverse {
                previewImage(reverse, expanded: expanded)
                    .frame(maxWidth: .infinity)
            }
            if let cropSource {
                ViewThatFits {
                    if singleThumbnail {
                        frontPhotoControls(original: cropSource)
                            .font(.subheadline)
                            .buttonStyle(.bordered)
                    }
                    frontPhotoControls(original: cropSource)
                        .labelStyle(.iconOnly)
                        .buttonStyle(PhotoIconButtonStyle())
                }
                .frame(minWidth: singleThumbnail ? 0 : 44, maxWidth: singleThumbnail ? .infinity : 44,
                       maxHeight: 96, alignment: .trailing)
            }
        }
    }

    private struct PhotoIconButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 19))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(Color(.tertiarySystemFill), in: Circle())
                .opacity(configuration.isPressed ? 0.5 : 1)
        }
    }

    private func frontPhotoControls(original: UIImage) -> some View {
        VStack(spacing: 8) {
            Button {
                isCroppingFront = true
            } label: {
                Label("Crop", systemImage: "crop")
            }
            if obverseImage !== original {
                Button {
                    chooseFront(original)
                } label: {
                    Label("Use Original", systemImage: "arrow.uturn.backward")
                }
            } else if result.framedObverse != nil {
                Button {
                    chooseFront(nil)
                } label: {
                    Label("Auto Crop", systemImage: "wand.and.stars")
                }
            }
        }
        .disabled(draft.isSaving || isCheckingBack)
    }

    private func chooseFront(_ image: UIImage?) {
        let initial = result.framedObverse ?? originalFront
        draft.frontOverride = image === initial ? nil : image
        shareItem = nil
        loadSelectedPreviewImage()
    }

    private func nextScan() {
        onScanNext?()
        dismiss()
    }

    private var shareButton: some View {
        Button(action: sharePDF) {
            if isPreparingShare {
                ProgressView().frame(width: 24, height: 24)
            } else {
                Image(systemName: "square.and.arrow.up").font(.title2.weight(.semibold))
            }
        }
        .disabled(isPreparingShare || isCheckingBack)
        .accessibilityLabel("Share")
    }

    @ViewBuilder
    private var backCheck: some View {
        if isCheckingBack {
            ProgressView("Checking the Back…")
        } else {
            Menu {
                Section("Reverse Picture") {
                    let access = AVCaptureDevice.authorizationStatus(for: .video)
                    if UIImagePickerController.isSourceTypeAvailable(.camera),
                       access == .authorized || access == .notDetermined {
                        Button("Take Photo", systemImage: "camera") { backSource = .camera }
                    }
                    Button("Choose From Photos", systemImage: "photo.on.rectangle") { backSource = .photoLibrary }
                }
            } label: {
                Label("Add Back Photo", systemImage: "camera")
            }
            .menuOrder(.fixed)
            .buttonStyle(.bordered)
            .disabled(draft.isSaving)
            .accessibilityHint("A back photo is optional. It helps check the gum and hinges.")
        }
    }

    private func checkBack() async {
        defer {
            pendingBack = nil
            isCheckingBack = false
        }
        guard let back = pendingBack else { return }
        guard let front = selectedFrontImage else {
            errorMessage = StampIdentificationError.missingImage.localizedDescription
            return
        }
        guard appState.isIdentificationAccessAllowed else {
            errorMessage = String(localized: "Identification requires an active subscription.")
            return
        }
        do {
            let checked = try await identifyBack(front, back)
            try Task.checkCancellation()
            guard !checked.hasMultipleIdentifications,
                  !checked.identification.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw StampIdentificationError.invalidResponse
            }
            var stamp = selectedIdentification
            stamp.applyBackCheck(checked.identification, original: result.identification)
            draft.identifications[0] = stamp
            draft.reverseImage = back
            draft.backResponse = checked.rawResponse
            shareItem = nil
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func previewImage(_ image: UIImage?, expanded: Bool) -> some View {
        if expanded, let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .containerRelativeFrame(.vertical) { height, _ in
                    max(180, height * 0.5)
                }
        } else if onScanNext != nil, let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 210)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        } else {
            StampThumbnail(image: image)
        }
    }

    private static let showsMeasurementButtons = false

    @ViewBuilder
    private var resultActionButtons: some View {
        Button {
            isShowingEditSheet = true
        } label: {
            Label("Edit", systemImage: "pencil")
        }
        .buttonStyle(.bordered)
        .disabled(draft.isSaving)

        if !result.hasMultipleIdentifications && hasFrontImage && draft.reverseImage == nil {
            backCheck
                .frame(minHeight: 44)
        }

        if Self.showsMeasurementButtons {
            if hasFrontImage {
                Button {
                    isShowingCenteringAnalyzer = true
                } label: {
                    Label("Measure Centering", systemImage: "viewfinder")
                }
                .buttonStyle(.bordered)
                .disabled(draft.isSaving)
            }

            Button {
                isShowingPerforationGauge = true
            } label: {
                Label("Measure Perf", systemImage: "ruler")
            }
            .buttonStyle(.bordered)
            .disabled(draft.isSaving)
        }
    }

    private func applyPreSaveCentering(_ centering: String) {
        guard draft.identifications.indices.contains(draft.selectedIndex) else { return }
        draft.identifications[draft.selectedIndex].centering = centering
        for languageCode in draft.identifications[draft.selectedIndex].localizations.keys {
            draft.identifications[draft.selectedIndex].localizations[languageCode]?["centering"] = nil
        }
        shareItem = nil
    }

    private func applyPreSavePerforation(_ perforation: String) {
        guard draft.identifications.indices.contains(draft.selectedIndex) else { return }
        draft.identifications[draft.selectedIndex].perforation = perforation
        refreshCatalogMatch()
        shareItem = nil
    }

    // Only the identification screen displays catalog suggestions. Keep the
    // collector's Scott number untouched when refreshing the evidence.
    private func refreshCatalogMatch() {
        let index = draft.selectedIndex
        guard draft.identifications.indices.contains(index) else { return }
        let stamp = draft.identifications[index]
        draft.identifications[index].scottMatch = nil
        let pending = draft.identifications[index]
        let frontURL = result.obverseImageURL(at: index)
        Task {
            let match = await StampCatalog.suggestions(
                for: stamp, frontURL: frontURL,
                frontImage: result.hasMultipleIdentifications ? nil : obverseImage)
            guard draft.identifications.indices.contains(index), draft.identifications[index] == pending else { return }
            draft.identifications[index].scottMatch = match
        }
    }

    private func applyPreSaveEdit(
        identification: StampIdentification,
        reverseImageChange: StampReverseImageChange
    ) {
        let previous = selectedIdentification
        if draft.identifications.indices.contains(draft.selectedIndex) {
            draft.identifications[draft.selectedIndex] = identification
        } else if draft.identifications.isEmpty {
            draft.identifications = [identification]
        }
        if previous.scottMatch == nil || previous.country != identification.country ||
            previous.year != identification.year || previous.denomination != identification.denomination ||
            previous.designSubject != identification.designSubject || previous.shortDesc != identification.shortDesc ||
            previous.perforation != identification.perforation || previous.textOnStamp != identification.textOnStamp ||
            previous.color != identification.color || previous.variety != identification.variety ||
            previous.issuerType != identification.issuerType || previous.stampCategory != identification.stampCategory ||
            previous.plateNumber != identification.plateNumber || previous.format != identification.format ||
            previous.isPostalStationery != identification.isPostalStationery {
            refreshCatalogMatch()
        }

        if !result.hasMultipleIdentifications {
            switch reverseImageChange {
            case .unchanged:
                break
            case .set(let image):
                draft.reverseImage = image
                draft.backResponse = nil
            case .remove:
                draft.reverseImage = nil
                draft.backResponse = nil
            }
        }
        shareItem = nil
    }

    private func saveStamp() {
        guard !draft.isSaving, !isCheckingBack else { return }
        draft.isSaving = true
        selectedPreviewImage = nil
        shareItem = nil

        do {
            var savedRecordIDs: [Int] = []

            for (index, identification) in draft.identifications.enumerated() {
                let obverseImageURL = result.obverseImageURL(at: index)
                let recordID = try appState.save(
                    identification: identification,
                    obverse: obverseImageURL == nil ? obverseImage : nil,
                    obverseImageURL: obverseImageURL,
                    reverse: result.hasMultipleIdentifications ? nil : draft.reverseImage,
                    rawResponse: draft.backResponse ?? result.rawResponse,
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
            draft.isSaving = false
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
                reverse: result.hasMultipleIdentifications ? nil : draft.reverseImage
            )
            shareItem = PDFShareItem(url: pdfURL)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadSelectedPreviewImage() {
        if let url = result.obverseImageURL(at: draft.selectedIndex) {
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
        let selectedNumber = ScottConfidence.clean(selection)
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(match.candidates) { item in
                    let isSelected = selectedNumber == ScottConfidence.clean(item.number)
                    Divider()
                    Button {
                        select(item.number)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "#\(item.number)  \(item.description)")
                                    .font(.subheadline.weight(.semibold))
                                if match.visualNumber == item.number && !match.needsPerforationCheck {
                                    Label {
                                        if match.needsVarietyCheck {
                                            Text("Closest catalog photo")
                                        } else {
                                            Text("Visual match")
                                        }
                                    } icon: {
                                        Image(systemName: "photo")
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.stampTeal)
                                }
                                Text(verbatim: [item.year, item.denomination, item.perforation]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark").foregroundStyle(Color.stampTeal)
                            }
                        }
                        .frame(minHeight: 44)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
                if let original = match.separateOriginalNumber {
                    Divider()
                    Button {
                        select(original)
                    } label: {
                        HStack {
                            Text("Original estimate")
                            Text(verbatim: "#\(original)")
                            Spacer()
                            if selectedNumber == original {
                                Image(systemName: "checkmark").foregroundStyle(Color.stampTeal)
                            }
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selectedNumber == original ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("StampManage catalog").font(.headline)
                if match.needsPerforationCheck || match.needsVarietyCheck {
                    Label("Design match", systemImage: "photo")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.stampTeal)
                    let numbers = match.candidates.map { "#" + $0.number }.formatted(.list(type: .or))
                    if match.needsPerforationCheck {
                        Text("Check perforations to distinguish \(numbers).").font(.subheadline)
                    } else {
                        Text("Check the printing to distinguish \(numbers).").font(.subheadline)
                    }
                } else if let recommended = match.recommendedNumber {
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
                if match.hasDenominationConflict {
                    Text("The original estimate conflicts with the printed value.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
