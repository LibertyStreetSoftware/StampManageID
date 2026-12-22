import PhotosUI
import SwiftUI
import SafariServices
import UIKit

struct StampDetailView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false

    let parentRecordIDs: [StampRecord.ID]
    let onSelectRecord: (StampRecord.ID) -> Void
    let onCloseDetail: (() -> Void)?
    @State private var record: StampRecord
    @State private var selectedCountry: String
    @State private var shareSheetItem: ShareSheetItem?
    @State private var errorMessage: String?
    @State private var googleSearchPage: GoogleSearchPage?
    @State private var selectedImage: StampDetailImage?
    @State private var selectedAlbumID: String
    @State private var albumPage: Int
    @State private var xColumn: Int
    @State private var yRow: Int
    @State private var isShowingCreateAlbum = false
    @State private var imageActionMenuTarget: StampImageActionTarget?
    @State private var cropEditorTarget: StampImageCropTarget?
    @State private var isShowingCenteringAnalyzer = false
    @State private var isShowingShareImageSheet = false
    @State private var isShowingEditSheet = false
    @State private var photoSourceTarget: StampImageActionTarget?
    @State private var cameraTarget: StampImageActionTarget?
    @State private var isShowingPhotoPicker = false
    @State private var photoPickerTarget: StampImageActionTarget?
    @State private var photoPendingRemoval: StampImageActionTarget?
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var imageRefreshID = UUID()
    @State private var topics: [String]
    @State private var topicPendingDeletion: String?
    @State private var isShowingDeleteConfirmation = false

    init(
        record: StampRecord,
        parentRecordIDs: [StampRecord.ID],
        onSelectRecord: @escaping (StampRecord.ID) -> Void,
        onCloseDetail: (() -> Void)? = nil
    ) {
        self.parentRecordIDs = parentRecordIDs
        self.onSelectRecord = onSelectRecord
        self.onCloseDetail = onCloseDetail
        _record = State(initialValue: record)
        _selectedCountry = State(initialValue: record.identification.country)
        _selectedAlbumID = State(initialValue: record.albumID)
        _albumPage = State(initialValue: max(record.albumPage, 1))
        _xColumn = State(initialValue: max(record.xColumn, 1))
        _yRow = State(initialValue: max(record.yRow, 1))
        _topics = State(initialValue: record.identification.topics)
    }

    private var obverseImage: UIImage? {
        ImageStorage.load(path: record.obverseImagePath)
    }

    private var reverseImage: UIImage? {
        ImageStorage.load(path: record.reverseImagePath)
    }

    var body: some View {
        let frontImage = obverseImage
        let backImage = reverseImage
        let frontPhotoPrompt = frontImage == nil ? Text("Add a stamp image") : Text("Replace Front Photo")
        let backPhotoPrompt = backImage == nil ? Text("Add a back photo") : Text("Replace Back Photo")
        StampPanelLayout(splitsWhenFlat: false, spacing: 14) { split in
            if !split { stampHeading }
            stampPhotos(frontImage: frontImage, backImage: backImage, fillsPanel: split)
        } controls: { split in
            if split { stampHeading }

            if let backImage, record.identification.manualHingeCondition.isEmpty {
                HingeConditionView(condition: record.identification.hingeCondition,
                                   check: appState.hingeChecks[record.id]) {
                    guard appState.isIdentificationAccessAllowed else {
                        errorMessage = String(localized: "Identification requires an active subscription.")
                        return
                    }
                    let image = ImageStorage.loadOriginal(path: record.reverseImagePath) ?? backImage
                    appState.checkHinge(for: record.id, path: record.reverseImagePath, image: image)
                }
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            let factColumns = dynamicTypeSize.isAccessibilitySize ? 1 : 2
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .topLeading), count: factColumns), spacing: 0) {
                ForEach(keyFactRows, id: \.label) { row in
                    if row.label == "Country" {
                        countryDropdownRow
                    } else if row.confidence != nil {
                        SavedScottField(record: record, row: row)
                            .id([record.identification.id, imageRefreshID])
                    } else {
                        FieldValueView(row: row)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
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
                FieldValueView(row: StampFieldRow(label: "Historical Notes", value: record.identification.localizedValue(for: "historical_notes", fallback: record.identification.historicalNotes)))
                    .padding(.horizontal)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if !record.identification.interestingFacts.isEmpty {
                FieldValueView(row: StampFieldRow(label: "Interesting Facts", value: record.identification.localizedValue(for: "interesting_facts", fallback: record.identification.interestingFacts)))
                    .padding(.horizontal)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if !record.identification.personalNotes.isEmpty {
                FieldValueView(row: StampFieldRow(label: "Personal Notes", value: record.identification.personalNotes))
                    .padding(.horizontal)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            if !topics.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Topics")
                        .font(.headline)

                    StampTopicLayout {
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

            albumSection

            StampIdentifierView(value: stampIdentifier)
                .padding(.horizontal)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(spacing: 0) {
                TimestampFieldView(label: "Date Created", value: formattedTimestamp(record.createdAt))
                Divider()
                TimestampFieldView(label: "Date Modified", value: formattedTimestamp(record.updatedAt))
            }
            .padding(.horizontal)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .background(Color(.systemGroupedBackground))
        .simultaneousGesture(detailSwipeGesture)
        .navigationTitle("Stamp Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Edit") { isShowingEditSheet = true }
                    .fontWeight(.semibold)
                if let previousID = adjacentRecordID(offset: -1) {
                    Button("Previous stamp", systemImage: "chevron.up") { onSelectRecord(previousID) }
                }
                if let nextID = adjacentRecordID(offset: 1) {
                    Button("Next stamp", systemImage: "chevron.down") { onSelectRecord(nextID) }
                }
            }
            // Put actions directly in the system overflow menu on compact toolbars.
            if #available(iOS 27.0, *) {
                ToolbarOverflowMenu {
                    stampActions(hasBackPhoto: backImage != nil)
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More Options", systemImage: "ellipsis.circle") {
                        stampActions(hasBackPhoto: backImage != nil)
                    }
                    .menuOrder(.fixed)
                }
            }
        }
        .sheet(item: $googleSearchPage) { page in
            SafariView(url: page.url)
                .ignoresSafeArea()
        }
        .sheet(item: $shareSheetItem) { item in
            ActivityView(activityItems: [item.url])
        }
        .sheet(isPresented: $isShowingCenteringAnalyzer) {
            CenteringAnalyzerSheet(
                sourceImage: ImageStorage.loadOriginal(path: record.obverseImagePath),
                stampTitle: record.identification.displayTitle,
                identification: record.identification
            ) { measuredCentering in
                saveMeasuredCentering(measuredCentering)
            }
        }
        .sheet(isPresented: $isShowingShareImageSheet) {
            StampInfographicView(records: [record])
        }
        .sheet(isPresented: $isShowingEditSheet) {
            StampEditView(
                identification: record.identification,
                reverseImage: reverseImage
            ) { updatedIdentification, reverseImageChange in
                try saveEditedStamp(
                    identification: updatedIdentification,
                    reverseImageChange: reverseImageChange
                )
            }
            .environmentObject(appState)
        }
        .fullScreenCover(item: $cameraTarget) { target in
            ImagePicker(
                source: .camera,
                image: Binding(get: { nil }, set: { image in
                    if let image { updatePhoto(image, for: target) }
                }),
                saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                cameraSide: target.side
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $isShowingPhotoPicker,
            selection: $photoPickerItem,
            matching: .images
        )
        .onChange(of: photoPickerItem) { _, item in
            guard let item, let target = photoPickerTarget else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                guard photoPickerItem == item, photoPickerTarget?.id == target.id else { return }
                photoPickerItem = nil
                if let data, let image = UIImage(data: data) {
                    updatePhoto(image, for: target)
                } else {
                    errorMessage = CocoaError(.fileReadCorruptFile).localizedDescription
                }
            }
        }
        .sheet(isPresented: $isShowingCreateAlbum) {
            CreateStampAlbumView { description, image1, image2 in
                createAlbum(description: description, image1: image1, image2: image2)
            }
        }
        .fullScreenCover(item: $selectedImage) { item in
            ZoomableImageView(
                item: item,
                onMeasureCentering: item.shareURL == ImageStorage.url(for: record.obverseImagePath)
                    ? {
                        selectedImage = nil
                        isShowingCenteringAnalyzer = true
                    }
                    : nil,
                onClose: {
                    selectedImage = nil
                }
            )
        }
        .fullScreenCover(item: $cropEditorTarget) { target in
            StampImageCropView(
                image: target.image,
                automaticallyStraighten: target.automaticallyStraighten,
                onCancel: {
                    cropEditorTarget = nil
                },
                onDone: { croppedImage in
                    try saveCroppedImage(croppedImage, for: target)
                }
            )
        }
        .overlay {
            imageActionOverlay
        }
        .alert(
            photoSourceTarget?.side == .back ? backPhotoPrompt : frontPhotoPrompt,
            isPresented: Binding(
                get: { photoSourceTarget != nil },
                set: { if !$0 { photoSourceTarget = nil } }
            ),
            presenting: photoSourceTarget
        ) { target in
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo") { takePhoto(for: target) }
            }
            Button("Choose From Photos") { choosePhoto(for: target) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            photoPendingRemoval?.side == .front ? Text("Remove this front photo?") : Text("Remove this back photo?"),
            isPresented: Binding(
                get: { photoPendingRemoval != nil },
                set: { if !$0 { photoPendingRemoval = nil } }
            ),
            presenting: photoPendingRemoval
        ) { target in
            Button(role: .destructive) {
                updatePhoto(nil, for: target)
            } label: {
                if target.side == .front { Text("Remove Front Photo") } else { Text("Remove Back Photo") }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only this photo will be removed. The stamp will stay in your collection.")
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
            syncEditableState(with: record)
            if appState.countryNames.isEmpty {
                appState.refreshCountryNames()
            }
            appState.refreshStampAlbums()
        }
        .onChange(of: appState.savedStamps) { _, savedStamps in
            guard let updatedRecord = savedStamps.first(where: { $0.id == record.id }) else { return }
            record = updatedRecord
            syncEditableState(with: updatedRecord)
        }
        .alert("Could Not Complete Action", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var detailSubtitle: String {
        [selectedCountry == record.identification.country ? record.identification.displayCountry : selectedCountry,
         record.identification.displayCategory,
         record.identification.localizedValue(for: "denomination", fallback: record.identification.denomination)]
            .filter { !$0.isEmpty }
            .joined(separator: " - ")
    }

    private var stampIdentifier: String {
        record.recordGUID.isEmpty ? "Database ID \(record.id)" : record.recordGUID
    }

    private func adjacentRecordID(offset: Int) -> StampRecord.ID? {
        guard let index = parentRecordIDs.firstIndex(of: record.id) else { return nil }
        let target = index + offset
        return parentRecordIDs.indices.contains(target) ? parentRecordIDs[target] : nil
    }

    private var detailSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 44, coordinateSpace: .local)
            .onEnded { value in
                let horizontalDistance = value.translation.width
                let verticalDistance = value.translation.height
                guard abs(horizontalDistance) > 80,
                      abs(horizontalDistance) > abs(verticalDistance) * 1.35 else {
                    return
                }

                if let id = adjacentRecordID(offset: horizontalDistance > 0 ? 1 : -1) {
                    onSelectRecord(id)
                }
            }
    }

    @ViewBuilder
    private var imageActionOverlay: some View {
        if let target = imageActionMenuTarget {
            GeometryReader { proxy in
                ZStack {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                        .onTapGesture {
                            imageActionMenuTarget = nil
                        }

                    VStack(alignment: .leading, spacing: 18) {
                        Text("Adjust \(target.title) Image")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 8)

                        ViewThatFits(in: .vertical) {
                            imageActions(for: target).fixedSize(horizontal: false, vertical: true)
                            ScrollView { imageActions(for: target) }
                        }
                    }
                    .padding(24)
                    .frame(width: min(proxy.size.width - 48, 340), alignment: .leading)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    }
                    .shadow(color: Color.black.opacity(0.45), radius: 24, y: 12)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    private func imageActions(for target: StampImageActionTarget) -> some View {
        VStack(spacing: 12) {
            imageActionButton(title: "Rotate Left", systemImage: "rotate.left") {
                applySelectedImageEdit(StampImageEditor.rotateLeft)
            }
            imageActionButton(title: "Rotate Right", systemImage: "rotate.right") {
                applySelectedImageEdit(StampImageEditor.rotateRight)
            }
            imageActionButton(title: "Straighten and Crop", systemImage: "wand.and.stars") {
                openCropEditor(automaticallyStraighten: true)
            }
            imageActionButton(title: "Crop", systemImage: "crop") {
                openCropEditor()
            }
            imageActionButton(title: "Replace", systemImage: "arrow.triangle.2.circlepath") {
                imageActionMenuTarget = nil
                photoSourceTarget = target
            }
            imageActionButton(title: "Delete", systemImage: "trash", role: .destructive) {
                imageActionMenuTarget = nil
                photoPendingRemoval = target
            }
        }
    }

    private func imageActionButton(
        title: LocalizedStringKey, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .frame(width: 28)

                Text(title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 0)
            }
            .foregroundStyle(role == .destructive ? Color.red : Color.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.14), in: Capsule())
            .overlay {
                Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func syncEditableState(with record: StampRecord) {
        selectedCountry = record.identification.country
        selectedAlbumID = record.albumID
        albumPage = max(record.albumPage, 1)
        xColumn = max(record.xColumn, 1)
        yRow = max(record.yRow, 1)
        topics = record.identification.topics
    }

    private var keyFactRows: [StampFieldRow] {
        rows(withLabels: ["Country", "Year", "Denomination", "Stamp Category", "Scott # (Est.)", "Michel #", "Gibbons #", "Color"])
    }

    private struct SavedScottField: View {
        let record: StampRecord
        let row: StampFieldRow
        @State private var confidence: ScottConfidence?

        var body: some View {
            FieldValueView(row: StampFieldRow(label: row.label, value: row.value, confidence: confidence))
                .task {
                    let original = GeminiStampIdentifier.savedSingleStamp(in: record.rawAIResponse)
                    let assessment = await StampCatalog.savedConfidence(
                        for: record.identification, original: original,
                        frontURL: ImageStorage.url(for: record.obverseImagePath))
                    if !Task.isCancelled { confidence = assessment }
                }
        }
    }

    private var remainingDetailRows: [StampFieldRow] {
        let excludedLabels = Set([
            "Country",
            "Scott # (Est.)",
            "Michel #",
            "Gibbons #",
            "Stamp Category",
            "Denomination",
            "Year",
            "Color",
            "Rarity",
            "Historical Notes",
            "Interesting Facts",
            "Personal Notes",
            "Stamp Size"
        ])
        return record.identification.fieldRows.filter { row in
            if row.label == "Hinge & Gum" { return !record.identification.manualHingeCondition.isEmpty }
            return !excludedLabels.contains(row.label)
        }
    }

    private func rows(withLabels labels: [String]) -> [StampFieldRow] {
        labels.compactMap { label in
            record.identification.fieldRows.first { $0.label == label }
        }
    }

    private var stampHeading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.identification.displayTitle)
                .font(.title2.bold())
            Text(detailSubtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func stampPhotos(frontImage: UIImage?, backImage: UIImage?, fillsPanel: Bool) -> some View {
        VStack(spacing: 10) {
            if backImage == nil {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Obverse").font(.headline)
                        if frontImage != nil {
                            Text("Touch and hold to adjust")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("Add a back photo", systemImage: "camera") {
                        photoSourceTarget = StampImageActionTarget(record: record, side: .back)
                    }
                    .font(.subheadline)
                    .buttonStyle(.bordered)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                if let frontImage {
                    detailImageButton(side: .front, image: frontImage, showsTitle: backImage != nil, fillsPanel: fillsPanel)
                } else {
                    Button {
                        photoSourceTarget = StampImageActionTarget(record: record, side: .front)
                    } label: {
                        SelectedImageView(title: "Obverse", image: nil, showsTitle: backImage != nil, fillsPanel: fillsPanel)
                    }
                    .buttonStyle(.plain)
                }
                if let backImage {
                    detailImageButton(side: .back, image: backImage, showsTitle: true, fillsPanel: fillsPanel)
                }
            }
        }
    }

    private func detailImageButton(side: StampPhotoSide, image: UIImage, showsTitle: Bool, fillsPanel: Bool) -> some View {
        let target = StampImageActionTarget(record: record, side: side)
        return SelectedImageView(title: target.title, image: image, showsTitle: showsTitle, showsAdjustmentHint: true, fillsPanel: fillsPanel)
            .id("\(target.path)-\(imageRefreshID)")
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onTapGesture(count: 2) {
                selectedImage = StampDetailImage(
                    title: target.title,
                    image: image,
                    shareURL: ImageStorage.url(for: target.path)
                )
            }
            .simultaneousGesture(LongPressGesture().onEnded { _ in
                imageActionMenuTarget = target
            })
            .accessibilityLabel("\(target.title) image")
            .accessibilityHint("Double tap to open full screen. Long press for image edits.")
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

    private var albumDropdownRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Album")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Menu {
                Button {
                    updateAlbum("")
                } label: {
                    if selectedAlbumID.isEmpty {
                        Label("No Album", systemImage: "checkmark")
                    } else {
                        Text("No Album")
                    }
                }

                if !appState.stampAlbums.isEmpty {
                    Divider()

                    ForEach(appState.stampAlbums) { album in
                        Button {
                            updateAlbum(album.id)
                        } label: {
                            if selectedAlbumID == album.id {
                                Label(album.displayTitle, systemImage: "checkmark")
                            } else {
                                Text(album.displayTitle)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    isShowingCreateAlbum = true
                } label: {
                    Label("Create Stamp Album...", systemImage: "plus")
                }
            } label: {
                HStack {
                    Text(selectedAlbumTitle)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private var albumSection: some View {
        VStack(spacing: 0) {
            albumDropdownRow

            if hasValidSelectedAlbum {
                Divider()
                AlbumIntegerRow(title: "Album Page", value: $albumPage) {
                    updateAlbumPosition()
                }
                Divider()
                AlbumIntegerRow(title: "X Column", value: $xColumn) {
                    updateAlbumPosition()
                }
                Divider()
                AlbumIntegerRow(title: "Y Row", value: $yRow) {
                    updateAlbumPosition()
                }
            }
        }
        .padding(.horizontal)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var hasValidSelectedAlbum: Bool {
        appState.stampAlbums.contains { $0.id == selectedAlbumID }
    }

    private var selectedAlbumTitle: String {
        guard !selectedAlbumID.isEmpty else { return String(localized: "No Album") }
        return appState.stampAlbums.first(where: { $0.id == selectedAlbumID })?.displayTitle ?? "Unknown Album"
    }

    @ViewBuilder
    private func stampActions(hasBackPhoto: Bool) -> some View {
        Button("Edit Stamp", systemImage: "pencil") { isShowingEditSheet = true }

        Section {
            let backTarget = StampImageActionTarget(record: record, side: .back)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { takePhoto(for: backTarget) }
                    .accessibilityHint("A back photo is optional. It helps check the gum and hinges.")
            }
            Button("Choose From Photos", systemImage: "photo") { choosePhoto(for: backTarget) }
                .accessibilityHint("A back photo is optional. It helps check the gum and hinges.")
            if hasBackPhoto {
                Button("Remove Back Photo", systemImage: "trash", role: .destructive) {
                    photoPendingRemoval = backTarget
                }
            }
        } header: {
            if hasBackPhoto {
                Text("Replace Back Photo")
            } else {
                Text("Add Back Photo")
            }
        }

        Section {
            Button("Search Google", systemImage: "magnifyingglass") { openGoogleSearch() }
            Button("Create Infographic", systemImage: "photo.on.rectangle") { isShowingShareImageSheet = true }
            Button("Share PDF", systemImage: "square.and.arrow.up") { sharePDF() }
        }

        Section {
            Button("Delete Stamp", systemImage: "trash", role: .destructive) { isShowingDeleteConfirmation = true }
        }
    }

    private func saveEditedStamp(
        identification: StampIdentification,
        reverseImageChange: StampReverseImageChange
    ) throws {
        try appState.updateStamp(
            record: record,
            identification: identification,
            reverseImageChange: reverseImageChange
        )
        if let updated = appState.savedStamps.first(where: { $0.id == record.id }) {
            record = updated
            syncEditableState(with: updated)
        }
        imageRefreshID = UUID()
    }

    private func saveMeasuredCentering(_ centering: String) {
        do {
            try appState.updateCentering(for: record, to: centering)
            if let updated = appState.savedStamps.first(where: { $0.id == record.id }) {
                record = updated
                syncEditableState(with: updated)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func takePhoto(for target: StampImageActionTarget) {
        photoPickerItem = nil
        cameraTarget = target
    }

    private func choosePhoto(for target: StampImageActionTarget) {
        photoPickerItem = nil
        photoPickerTarget = target
        isShowingPhotoPicker = true
    }

    private func updatePhoto(_ image: UIImage?, for target: StampImageActionTarget) {
        guard target.recordID == record.id, target.path == record.imagePath(for: target.side) else { return }
        photoPickerItem = nil
        do {
            try appState.updatePhoto(for: record, side: target.side, to: image)
            if let updated = appState.savedStamps.first(where: { $0.id == record.id }) {
                record = updated
                syncEditableState(with: updated)
            }
            imageRefreshID = UUID()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateCountry(_ country: String) {
        selectedCountry = country
        do {
            try appState.updateCountry(for: record, to: country)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateAlbum(_ albumID: String) {
        selectedAlbumID = albumID
        do {
            try appState.updateAlbum(for: record, to: albumID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateAlbumPosition() {
        guard hasValidSelectedAlbum else { return }
        do {
            try appState.updateAlbumPosition(for: record, albumPage: albumPage, xColumn: xColumn, yRow: yRow)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createAlbum(description: String, image1: UIImage?, image2: UIImage?) {
        do {
            let album = try appState.createStampAlbum(description: description, image1: image1, image2: image2)
            updateAlbum(album.id)
            isShowingCreateAlbum = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applySelectedImageEdit(_ edit: (UIImage) -> UIImage) {
        guard let target = imageActionMenuTarget,
              let image = ImageStorage.loadOriginal(path: target.path) ?? ImageStorage.load(path: target.path)
        else { return }

        let editedImage = edit(image)
        do {
            try ImageStorage.replaceImage(path: target.path, with: editedImage)
            imageActionMenuTarget = nil
            appState.refreshSavedStamps()
            imageRefreshID = UUID()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openCropEditor(automaticallyStraighten: Bool = false) {
        guard let target = imageActionMenuTarget else { return }
        imageActionMenuTarget = nil
        guard let image = ImageStorage.loadOriginal(path: target.path) else {
            errorMessage = CocoaError(.fileReadCorruptFile).localizedDescription
            return
        }
        cropEditorTarget = StampImageCropTarget(recordID: record.id, path: target.path, image: image,
                                                automaticallyStraighten: automaticallyStraighten)
    }

    private func saveCroppedImage(_ image: UIImage, for target: StampImageCropTarget) throws {
        guard cropEditorTarget?.id == target.id, record.id == target.recordID,
              target.path == record.obverseImagePath || target.path == record.reverseImagePath else {
            throw CocoaError(.fileNoSuchFile)
        }
        // Done on an unchanged original must not recompress the saved JPEG.
        if image !== target.image {
            try ImageStorage.replaceImage(path: target.path, with: image)
            appState.refreshSavedStamps()
            imageRefreshID = UUID()
        }
        cropEditorTarget = nil
    }

    private func showTopicInBrowse(_ topic: String) {
        appState.showBrowseTopic(topic)
        closeDetail()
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
            // The parent observes savedStamps and decides which detail to show next.
            try appState.delete(records: [record])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func closeDetail() {
        if let onCloseDetail {
            onCloseDetail()
        } else {
            dismiss()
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
        let configuration = GoogleStampSearchConfiguration.current
        let identification = record.identification
        let query: String

        if configuration.languageCode == "fr" {
            let frenchTitle = identification.localizations["fr"]?["short_desc"]
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? identification.shortDesc
            let frenchColor = identification.localizations["fr"]?["color"]
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? identification.color
            query = [frenchTitle, frenchColor, "timbre-poste"]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        } else {
            let englishTitle = identification.shortDesc.isEmpty
                ? [identification.year, identification.country, identification.designSubject]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                : identification.shortDesc
            query = [englishTitle, identification.color, "postage stamp"]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = configuration.googleHost
        components.path = "/search"
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "hl", value: configuration.languageCode),
            URLQueryItem(name: "gl", value: configuration.regionCode)
        ]

        guard let url = components.url else {
            errorMessage = "Could not create the Google search URL."
            return
        }

        googleSearchPage = GoogleSearchPage(url: url)
    }

    private func sharePDF() {
        do {
            let url = try PDFExporter.export(
                identification: record.identification,
                obverse: obverseImage,
                reverse: reverseImage,
                recordGUID: record.recordGUID,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt
            )
            shareSheetItem = ShareSheetItem(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct GoogleStampSearchConfiguration {
    let languageCode: String
    let regionCode: String
    let googleHost: String

    static var current: GoogleStampSearchConfiguration {
        let preferredLanguage = Locale.preferredLanguages.first ?? "en"
        let languageCode = Locale(identifier: preferredLanguage).language.languageCode?.identifier == "fr" ? "fr" : "en"
        let regionCode = Locale.autoupdatingCurrent.region?.identifier.uppercased() ?? "US"
        return GoogleStampSearchConfiguration(
            languageCode: languageCode,
            regionCode: regionCode,
            googleHost: googleHost(for: regionCode)
        )
    }

    private static func googleHost(for regionCode: String) -> String {
        let domains: [String: String] = [
            "AR": "google.com.ar", "AT": "google.at", "AU": "google.com.au",
            "BE": "google.be", "BR": "google.com.br", "CA": "google.ca",
            "CH": "google.ch", "CL": "google.cl", "CO": "google.com.co",
            "CZ": "google.cz", "DE": "google.de", "DK": "google.dk",
            "ES": "google.es", "FI": "google.fi", "FR": "google.fr",
            "GR": "google.gr", "HK": "google.com.hk", "HU": "google.hu",
            "ID": "google.co.id", "IE": "google.ie", "IL": "google.co.il",
            "IN": "google.co.in", "IT": "google.it", "JP": "google.co.jp",
            "KR": "google.co.kr", "MX": "google.com.mx", "MY": "google.com.my",
            "NL": "google.nl", "NO": "google.no", "NZ": "google.co.nz",
            "PH": "google.com.ph", "PL": "google.pl", "PT": "google.pt",
            "RO": "google.ro", "SE": "google.se", "SG": "google.com.sg",
            "TH": "google.co.th", "TR": "google.com.tr", "TW": "google.com.tw",
            "UA": "google.com.ua", "GB": "google.co.uk", "UK": "google.co.uk",
            "US": "google.com", "VN": "google.com.vn", "ZA": "google.co.za"
        ]
        return "www.\(domains[regionCode] ?? "google.com")"
    }
}

private struct ShareSheetItem: Identifiable {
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

private struct AlbumIntegerRow: View {
    @Environment(\.isEnabled) private var isEnabled

    let title: String
    @Binding var value: Int
    let onChange: () -> Void

    var body: some View {
        Stepper(value: sanitizedValue, in: 1...999, step: 1) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                TextField(title, value: sanitizedValue, format: .number)
                    .font(.body)
                    .foregroundStyle(isEnabled ? .primary : .secondary)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .onChange(of: value) { _, _ in
            onChange()
        }
    }

    private var sanitizedValue: Binding<Int> {
        Binding(
            get: {
                max(value, 1)
            },
            set: { newValue in
                value = min(max(newValue, 1), 999)
            }
        )
    }
}

private struct StampIdentifierView: View {
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Stamp ID")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Text(value)
                .font(.caption2.monospaced())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .allowsTightening(true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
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
                RarityBadge(value: clampedValue)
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
            StampTopicLabel(topic: topic, isHighlighted: isShowingTapFeedback)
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
                .accessibilityLabel("Delete topic \(localizedTopicName(topic))")
            }
        }
        .padding(.top, showsDeleteButton ? 7 : 0)
        .padding(.trailing, showsDeleteButton ? 7 : 0)
        .accessibilityLabel("Show topic \(localizedTopicName(topic))")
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

private struct StampImageActionTarget: Identifiable {
    let id = UUID()
    let recordID: StampRecord.ID
    let side: StampPhotoSide
    let path: String
    var title: String { side == .front ? "Obverse" : "Reverse" }

    init(record: StampRecord, side: StampPhotoSide) {
        recordID = record.id
        self.side = side
        path = record.imagePath(for: side)
    }
}

private struct StampImageCropTarget: Identifiable {
    let id = UUID()
    let recordID: StampRecord.ID
    let path: String
    let image: UIImage
    let automaticallyStraighten: Bool
}

private struct CreateStampAlbumView: View {
    @Environment(\.dismiss) private var dismiss
    let onCreate: (String, UIImage?, UIImage?) -> Void

    @State private var description = ""
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var selectedImages: [UIImage] = []
    @State private var isLoadingImages = false

    private var canCreate: Bool {
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLoadingImages
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Description") {
                    TextField("Album description", text: $description, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("Album Images") {
                    PhotosPicker(
                        selection: $selectedItems,
                        maxSelectionCount: 2,
                        matching: .images
                    ) {
                        Label("Choose up to 2 Images", systemImage: "photo.on.rectangle")
                    }

                    if isLoadingImages {
                        ProgressView("Loading images...")
                    }

                    if !selectedImages.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(Array(selectedImages.enumerated()), id: \.offset) { _, image in
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 92, height: 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(.secondary.opacity(0.25), lineWidth: 1)
                                    }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("New Stamp Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create") {
                        onCreate(description, selectedImages.first, selectedImages.dropFirst().first)
                    }
                    .disabled(!canCreate)
                }
            }
            .onChange(of: selectedItems) { _, newItems in
                Task { await loadImages(from: newItems) }
            }
        }
    }

    private func loadImages(from items: [PhotosPickerItem]) async {
        isLoadingImages = true
        defer { isLoadingImages = false }

        var images: [UIImage] = []
        for item in items.prefix(2) {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                continue
            }
            images.append(image)
        }
        selectedImages = images
    }
}

private struct ZoomableImageView: View {
    let item: StampDetailImage
    var onMeasureCentering: (() -> Void)? = nil
    let onClose: () -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let panels = proxy.stampPhotoPanels
                let photo = panels?.photo ?? CGRect(origin: .zero, size: proxy.size)
                ZStack {
                    Color.black.ignoresSafeArea()

                    Image(uiImage: item.image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: photo.width, height: photo.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .frame(width: photo.width, height: photo.height)
                        .clipped()
                        .contentShape(Rectangle())
                        .gesture(dragGesture)
                        .simultaneousGesture(zoomGesture)
                        .onTapGesture(count: 2) { resetZoom() }
                        .position(x: photo.midX, y: photo.midY)

                    if let controls = panels?.controls {
                        VStack {
                            Text(Double(scale).formatted(.number.precision(.fractionLength(1))) + "×")
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Slider(value: Binding(
                                get: { scale },
                                set: { value in
                                    scale = value
                                    lastScale = value
                                    if value == 1 { resetZoom() }
                                }
                            ), in: 1...6) { Text("Zoom") }
                        }
                        .padding(32)
                        .frame(width: controls.width)
                        .position(x: controls.midX, y: controls.midY)
                    }
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done", action: onClose)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let onMeasureCentering {
                        Button(action: onMeasureCentering) {
                            Label("Grade Centering", systemImage: "viewfinder")
                        }
                    }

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
