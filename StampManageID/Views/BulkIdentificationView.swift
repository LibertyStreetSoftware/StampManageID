import AudioToolbox
import PhotosUI
import SwiftUI
import UIKit

struct BulkIdentificationView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navigation = StampSplitNavigation()
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var stampImages: [BulkStampImage] = []
    @State private var isLoadingSelection = false
    @State private var isShowingPhotoPicker = false
    @State private var hasPresentedInitialPicker = false
    @State private var batchCollectionID: Int?
    @State private var identifyingID: UUID?
    @State private var individualScanPhase: StampScanPhase = .idle
    @State private var batchProgress: BatchProgress?
    @State private var reviewsBatchResults = false
    @State private var batchID: UUID?
    @State private var selectedImageID: UUID?
    @State private var queueListID = UUID()
    @State private var pendingScrollID: UUID?
    @State private var isShowingCompactResult = false
    @State private var errorMessage: String?
    @State private var failedAIResponse: FailedAIResponse?
    @State private var isShowingPaywall = false

    private struct BatchProgress {
        var total: Int
        var current = 1
        var completed = 0
        var failedIDs: Set<UUID> = []
        var retryCount = 0
    }

    private let identifier = GeminiStampIdentifier()

    private var showsSplitView: Bool { horizontalSizeClass == .regular }

    private var selectedImage: BulkStampImage? {
        stampImages.first { $0.id == selectedImageID }
    }

    private var savedBatchIDs: [StampRecord.ID] {
        stampImages.compactMap(\.savedRecordID)
    }

    private var unidentifiedImages: [BulkStampImage] {
        stampImages.filter { $0.resultTitle == nil && $0.savedRecordID == nil }
    }

    private var isProcessingBatch: Bool { batchID != nil }
    private var isBusy: Bool { identifyingID != nil || isLoadingSelection || isProcessingBatch }

    private var canStartBatch: Bool {
        guard !isBusy else { return false }
        let count = unidentifiedImages.count
        // When only missed stamps remain, the dedicated retry button handles them.
        return count >= (reviewsBatchResults ? 1 : 2) && count != batchProgress?.failedIDs.count
    }

    private func bulkHeader(inSidebar: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Button {
                    resetBulkList()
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
                    startBatch()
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
                .disabled(isBusy)
            }

            Text("Bulk Stamp ID")
                .font(.largeTitle.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            if let progress = batchProgress {
                batchStatus(progress)
            }
            Divider()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color(.systemBackground))
    }

    private func batchStatus(_ progress: BatchProgress) -> some View {
        let complete = progress.completed == progress.total
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                if complete || !isProcessingBatch {
                    Image(systemName: complete ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(complete ? Color.green : Color.orange)
                        .accessibilityHidden(true)
                    if progress.total == 1 {
                        if complete {
                            Text("1 of 1 stamp identified")
                        } else {
                            Text("0 of 1 stamp identified")
                        }
                    } else {
                        Text("\(progress.completed) of \(progress.total) stamps identified")
                    }
                } else {
                    ProgressView()
                        .accessibilityHidden(true)
                    if progress.retryCount > 0 {
                        Text("Retrying stamp \(progress.current) of \(progress.retryCount)")
                    } else {
                        Text("Identifying stamp \(progress.current) of \(progress.total)")
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)

            ProgressView(value: Double(progress.completed), total: Double(progress.total))
                .progressViewStyle(.linear)
                .tint(.blue)
                .scaleEffect(y: 1.5)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress.completed)
                .accessibilityHidden(true)

            if !isProcessingBatch, !progress.failedIDs.isEmpty {
                Button {
                    startBatch(retry: true)
                } label: {
                    Label {
                        if progress.failedIDs.count == 1 {
                            Text("Retry 1 stamp")
                        } else {
                            Text("Retry \(progress.failedIDs.count) stamps")
                        }
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .disabled(identifyingID != nil || isLoadingSelection)
            }
        }
    }

    private var batchButtonIcon: String {
        guard appState.hasActiveSubscription else { return "lock" }
        return reviewsBatchResults ? "viewfinder" : "tray.and.arrow.down"
    }

    var body: some View {
        Group {
            if showsSplitView {
                NavigationSplitView(columnVisibility: $navigation.visibility) {
                    queue(inSidebar: true)
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: .infinity)
                } detail: {
                    splitDetail
                }
                .stampSplitNavigation($navigation)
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
            }
        }
        .onChange(of: pickerItems) { _, newItems in
            Task { await loadSelectedImages(from: newItems) }
        }
        .onChange(of: appState.bulkCapturedImagesRequest) { _, request in
            guard let request, appState.selectedTab == .bulkIdentification else { return }
            loadCapturedImages(request)
        }
        .onChange(of: appState.savedStamps) { _, records in
            // On iPad a stamp can be edited or deleted alongside the queue.
            guard showsSplitView, appState.selectedTab == .bulkIdentification,
                  batchCollectionID == appState.selectedCollectionID,
                  let index = stampImages.firstIndex(where: { $0.id == selectedImageID }),
                  let id = stampImages[index].savedRecordID else { return }
            if let record = records.first(where: { $0.id == id }) {
                stampImages[index].refresh(from: record)
            } else {
                removeImage(at: index, selectNeighbor: true)
            }
        }
        .task(id: batchID) { [batchID] in
            if let batchID {
                await runBatch(id: batchID)
            }
        }
        .onChange(of: showsSplitView) { _, showsSplitView in
            isShowingCompactResult = !showsSplitView && selectedImage?.result != nil
        }
        .onChange(of: selectedImageID) { _, id in
            if let id, appState.identifiedBatch?.rows.contains(where: { $0.id == id }) == true {
                appState.identifiedBatch?.selectedID = id
            }
        }
        .onAppear {
            guard appState.selectedTab == .bulkIdentification else { return }
            if let request = appState.bulkCapturedImagesRequest {
                loadCapturedImages(request)
            } else if !hasPresentedInitialPicker || batchCollectionID != appState.selectedCollectionID {
                hasPresentedInitialPicker = true
                batchCollectionID = appState.selectedCollectionID
                if let batch = appState.identifiedBatch, batch.collectionID == batchCollectionID {
                    restoreBatch(batch)
                } else {
                    resetBulkList()
                    presentPhotoPickerIfNeeded()
                }
            } else {
                restoreBatchSelection()
            }
        }
        .onDisappear {
            guard appState.selectedTab != .bulkIdentification else { return }
            // Keep the queue and its review drafts, but don't restart interrupted scans.
            if stampImages.isEmpty { hasPresentedInitialPicker = false }
            if isProcessingBatch { batchProgress = nil }
            batchID = nil
            identifyingID = nil
            individualScanPhase = .idle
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
        // Only completed batches open in Browse. Other rows still need review.
        let canBrowse = !isLoadingSelection && stampImages.allSatisfy { $0.savedRecordID != nil }
        return VStack(spacing: 0) {
            bulkHeader(inSidebar: inSidebar)

            if stampImages.isEmpty {
                ContentUnavailableView(
                    "No Images Selected",
                    systemImage: "photo.on.rectangle",
                    description: Text("Select the front image of all the stamps you want to identify.")
                )
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(stampImages) { item in
                            let isSelected = (inSidebar || item.resultTitle != nil) && selectedImageID == item.id
                            queueRow(for: item, inSidebar: inSidebar, canBrowse: canBrowse)
                                .listRowBackground(Color.accentColor.opacity(isSelected ? 0.2 : 0))
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .listStyle(.plain)
                    .id(queueListID)
                    .onChange(of: pendingScrollID, initial: true) { _, id in
                        // Let the list apply deletions before resolving the row's new position.
                        guard let id else { return }
                        pendingScrollID = nil
                        proxy.scrollTo(id, anchor: .center)
                    }
                    .onChange(of: identifyingID) { _, id in
                        if isProcessingBatch, let id {
                            proxy.scrollTo(id)
                        }
                    }
                    .onChange(of: isProcessingBatch) { _, running in
                        if !running, let firstMiss = stampImages.first(where: { $0.identificationFailed }) {
                            proxy.scrollTo(firstMiss.id, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var splitDetail: some View {
        if let item = selectedImage {
            if let savedRecordID = item.savedRecordID,
               let record = appState.savedStamps.first(where: { $0.id == savedRecordID }) {
                StampDetailView(
                    record: record,
                    parentRecordIDs: appState.availableBatchIDs(savedBatchIDs),
                    onSelectRecord: { id in
                        selectedImageID = stampImages.first { $0.savedRecordID == id }?.id
                    }
                )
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
        StampPanelLayout(splitsWhenFlat: false, spacing: 16) { split in
            SelectedImageView(
                title: "Obverse", image: item.displayImage,
                scanPhase: scanPhase(for: item), fillsPanel: split
            )
        } controls: { split in
            if split {
                tabletopQueue(for: item)
            }

            if item.savedRecordID != nil {
                Label("Saved", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            } else if split {
                tabletopActions(for: item)
            } else {
                HStack {
                    identifyButton(for: item)
                    removeButton(for: item)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // The floating sidebar covers the photo in tabletop mode. Use its same
    // selection and scan state in the lower panel while it is tucked away.
    private func tabletopQueue(for item: BulkStampImage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let index = stampImages.firstIndex(where: { $0.id == item.id }) {
                HStack {
                    Text("Bulk Stamp ID")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(index + 1) / \(stampImages.count)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(stampImages) { stamp in
                            let selected = stamp.id == item.id
                            Button {
                                selectedImageID = stamp.id
                            } label: {
                                VStack(spacing: 8) {
                                    thumbnail(for: stamp, size: 108, fitsImage: true)
                                        .overlay {
                                            if selected {
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(Color.stampTeal, lineWidth: 3)
                                            }
                                        }
                                    Text(stamp.title)
                                        .font(.subheadline.weight(selected ? .bold : .regular))
                                        .foregroundStyle(selected ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: item.id, initial: true) { _, id in
                    proxy.scrollTo(id)
                }
            }
            if let batchProgress {
                batchStatus(batchProgress)
            }
        }
    }

    private func tabletopActions(for item: BulkStampImage) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            identifyButton(for: item, expanded: true)
                .tint(.stampTeal)
            Button(role: .destructive) {
                removeImage(id: item.id, selectNeighbor: true)
            } label: {
                Label("Delete", systemImage: "trash")
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 32)
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
        }
        .font(.headline)
        .controlSize(.large)
    }

    private func identificationDetail(for item: BulkStampImage, result: IdentificationResult) -> some View {
        IdentificationResultView(
            result: result,
            obverseImage: item.image,
            reverseImage: nil,
            draft: item.draft,
            actions: .init(
                save: { recordID in
                    markSaved(imageID: item.id, recordID: recordID)
                    removeResult(for: item.id)
                    isShowingCompactResult = false
                },
                discard: {
                    removeResult(for: item.id)
                    rememberBatch()
                    isShowingCompactResult = false
                }
            )
        )
        .onChange(of: item.draft?.identifications) { saveReview(item) }
        .onChange(of: item.draft?.frontOverride) { saveReview(item) }
        .onChange(of: item.draft?.reverseImage) { saveReview(item) }
    }

    @ViewBuilder
    private func queueRow(for item: BulkStampImage, inSidebar: Bool, canBrowse: Bool) -> some View {
        if canBrowse, let recordID = item.savedRecordID {
            Button {
                appState.showSavedStamp(id: recordID, batchIDs: savedBatchIDs)
            } label: {
                if inSidebar {
                    sidebarRowLabel(for: item)
                } else {
                    bulkRow(for: item)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Stamp Details")
        } else if inSidebar {
            Button {
                selectedImageID = item.id
                navigation.showDetail()
            } label: {
                sidebarRowLabel(for: item)
            }
            .buttonStyle(.plain)
        } else {
            bulkRow(for: item)
        }
    }

    private func sidebarRowLabel(for item: BulkStampImage) -> some View {
        HStack(spacing: 10) {
            thumbnail(for: item, size: 52)
            rowDescription(for: item)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func presentPhotoPickerIfNeeded() {
        guard stampImages.isEmpty, !isLoadingSelection, identifyingID == nil else { return }
        pickerItems = []

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard appState.selectedTab == .bulkIdentification, stampImages.isEmpty,
                  !isLoadingSelection, identifyingID == nil else { return }
            pickerItems = []
            isShowingPhotoPicker = true
        }
    }

    private func resetBulkList() {
        if batchCollectionID == appState.selectedCollectionID { appState.identifiedBatch = nil }
        batchID = nil
        reviewsBatchResults = false
        discardAllResults()
        pickerItems = []
        stampImages = []
        identifyingID = nil
        individualScanPhase = .idle
        batchProgress = nil
        selectedImageID = nil
        pendingScrollID = nil
        navigation.showSidebar()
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

    private func scanPhase(for item: BulkStampImage) -> StampScanPhase {
        if item.resultTitle != nil {
            return .identified
        }
        if identifyingID == item.id {
            return isProcessingBatch ? .scanning : individualScanPhase
        }
        return item.identificationFailed ? .failed : .idle
    }

    private func thumbnail(for item: BulkStampImage, size: CGFloat, fitsImage: Bool = false) -> some View {
        Image(uiImage: item.displayImage)
            .resizable()
            .aspectRatio(contentMode: fitsImage ? .fit : .fill)
            .padding(fitsImage ? 8 : 0)
            .frame(width: size, height: size)
            .background(fitsImage ? Color(.secondarySystemGroupedBackground) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.secondary.opacity(0.25), lineWidth: 1)
            }
            .overlay { StampScanOverlay(phase: scanPhase(for: item), isThumbnail: true) }
    }

    private func rowDescription(for item: BulkStampImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let rarity = item.rarity, (1...10).contains(rarity) {
                HStack(spacing: 6) {
                    Text("Rarity")
                        .font(.headline)
                        .lineLimit(1)
                    RarityBadge(value: rarity)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
            }

            if identifyingID == item.id, item.resultTitle == nil {
                Text(individualScanPhase == .identified ? "Identified" : "Identifying...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if item.identificationFailed {
                Text("Not identified")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            } else if let resultTitle = item.resultTitle {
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
            Image(systemName: "trash")
                .font(.title3)
                .foregroundStyle(.red)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(item.title)")
        .disabled(isBusy)
    }

    private func identifyButton(for item: BulkStampImage, expanded: Bool = false) -> some View {
        Button {
            Task { await identify(item) }
        } label: {
            Group {
                if identifyingID == item.id {
                    if individualScanPhase == .identified {
                        Image(systemName: "checkmark")
                    } else {
                        ProgressView()
                    }
                } else if expanded {
                    Label("Identify", systemImage: "viewfinder")
                        .foregroundStyle(Color.stampInk)
                } else {
                    Text("Identify")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: expanded ? .infinity : nil, minHeight: expanded ? 32 : nil)
        }
        .frame(minWidth: 108)
        .buttonStyle(.borderedProminent)
        .disabled(isBusy)
    }

    private func removeImage(id: UUID, selectNeighbor: Bool = false) {
        guard !isBusy, let index = stampImages.firstIndex(where: { $0.id == id }),
              stampImages[index].resultTitle == nil, stampImages[index].savedRecordID == nil else { return }
        removeImage(at: index, selectNeighbor: selectNeighbor)
    }

    private func removeImage(at index: Int, selectNeighbor: Bool) {
        let id = stampImages.remove(at: index).id
        if stampImages.isEmpty {
            resetBulkList()
            return
        }
        if batchProgress?.failedIDs.remove(id) != nil {
            batchProgress?.total -= 1
            if batchProgress?.failedIDs.isEmpty == true { batchProgress = nil }
        }
        if selectedImageID == id {
            if selectNeighbor {
                selectedImageID = stampImages[min(index, stampImages.count - 1)].id
            } else {
                selectedImageID = nil
                navigation.showSidebar()
            }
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

        guard !loadedImages.isEmpty, batchCollectionID == appState.selectedCollectionID else { return }
        appState.identifiedBatch = nil
        discardAllResults()
        batchProgress = nil
        stampImages = loadedImages
        selectedImageID = nil
        navigation.showSidebar()
        isShowingCompactResult = false
    }

    private func loadCapturedImages(_ request: BulkCapturedImagesRequest) {
        hasPresentedInitialPicker = true
        batchCollectionID = appState.selectedCollectionID
        resetBulkList()
        stampImages = request.images.enumerated().map { index, image in
            BulkStampImage(title: localizedStampTitle(index: index), image: image.normalizedForBulkIdentification())
        }
        appState.bulkCapturedImagesRequest = nil
        if request.identifyAll {
            reviewsBatchResults = true
            startBatch()
        }
    }

    private func localizedStampTitle(index: Int) -> String {
        "\(String(localized: "Stamp")) \(index + 1)"
    }

    private func identifyStamp(_ item: BulkStampImage) async throws -> IdentificationResult {
        let result = try await identifier.identify(obverse: item.image, reverse: nil)
        // Empty responses can decode as a placeholder. Keep that row available for retry.
        guard !result.identification.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            removeTemporaryFiles(for: result)
            throw StampIdentificationError.invalidResponse
        }
        return await result.framingSingleStamp(in: item.image)
    }

    private func identify(_ item: BulkStampImage) async {
        guard identifyingID == nil, !isLoadingSelection, !isProcessingBatch else { return }
        selectedImageID = item.id
        identifyingID = item.id
        individualScanPhase = .scanning
        defer {
            if identifyingID == item.id {
                individualScanPhase = .idle
                identifyingID = nil
            }
        }

        do {
            let result = try await identifyStamp(item)
            // Only a manual identification needs a pause before presenting the result.
            // A batch keeps each badge in its own row while the next scan starts.
            if !Task.isCancelled, appState.selectedTab == .bulkIdentification, identifyingID == item.id {
                try? await $individualScanPhase.confirmIdentification(title: result.identification.displayTitle)
            }
            guard !Task.isCancelled, appState.selectedTab == .bulkIdentification, identifyingID == item.id,
                  let index = stampImages.firstIndex(where: { $0.id == item.id }) else {
                removeTemporaryFiles(for: result)
                return
            }
            storeResult(result, at: index)
            if batchProgress?.failedIDs.remove(item.id) != nil {
                batchProgress?.completed += 1
                if batchProgress?.failedIDs.isEmpty == true { batchProgress = nil }
            }
            if selectedImageID == item.id {
                isShowingCompactResult = true
            }
        } catch {
            if !Task.isCancelled, identifyingID == item.id {
                markIdentificationFailed(item.id)
                handleIdentificationError(error)
            }
        }
    }

    private func startBatch(retry: Bool = false) {
        guard !isProcessingBatch, identifyingID == nil, !isLoadingSelection else { return }
        guard appState.hasActiveSubscription else {
            isShowingPaywall = true
            return
        }
        if retry {
            guard let count = batchProgress?.failedIDs.count, count > 0 else { return }
            batchProgress?.retryCount = count
            batchProgress?.current = 1
        } else {
            guard canStartBatch else { return }
            batchProgress = BatchProgress(total: unidentifiedImages.count)
        }
        batchID = UUID()
    }

    private func runBatch(id: UUID) async {
        guard !Task.isCancelled, batchID == id, let progress = batchProgress else { return }
        var keepSummary = false
        defer {
            if batchID == id {
                if !keepSummary { batchProgress = nil }
                identifyingID = nil
                batchID = nil
            }
        }

        // Keep the original denominator across retries. Only revisit failed, unsaved rows.
        let items = unidentifiedImages.filter { progress.retryCount == 0 || progress.failedIDs.contains($0.id) }
        for (offset, item) in items.enumerated() {
            guard !Task.isCancelled, batchID == id, appState.selectedTab == .bulkIdentification else { return }
            guard appState.hasActiveSubscription else {
                isShowingPaywall = true
                return
            }
            batchProgress?.current = offset + 1
            identifyingID = item.id

            let result: IdentificationResult
            do {
                result = try await identifyStamp(item)
            } catch {
                guard !Task.isCancelled, batchID == id, appState.selectedTab == .bulkIdentification else { return }
                markIdentificationFailed(item.id)
                batchProgress?.failedIDs.insert(item.id)
                continue
            }
            guard !Task.isCancelled, batchID == id, appState.selectedTab == .bulkIdentification,
                  let index = stampImages.firstIndex(where: { $0.id == item.id }) else {
                removeTemporaryFiles(for: result)
                return
            }

            if reviewsBatchResults {
                storeResult(result, at: index)
                if selectedImageID == nil { selectedImageID = item.id }
            } else {
                do {
                    let front = result.framedObverse ?? item.image
                    let recordID = try appState.save(
                        identification: result.identification,
                        obverse: front,
                        reverse: nil,
                        rawResponse: result.rawResponse
                    )
                    stampImages[index].updateSummary(from: result.identification)
                    markSaved(imageID: item.id, recordID: recordID, front: front)
                } catch {
                    // A storage error needs attention before more stamps are added.
                    handleIdentificationError(error)
                    return
                }
            }
            batchProgress?.failedIDs.remove(item.id)
            batchProgress?.completed += 1
        }

        if batchProgress?.failedIDs.isEmpty == false {
            keepSummary = true
        } else if batchProgress?.completed == progress.total {
            await finishBatch()
        }
    }

    private func markIdentificationFailed(_ id: UUID) {
        guard let index = stampImages.firstIndex(where: { $0.id == id }) else { return }
        stampImages[index].identificationFailed = true
    }

    private func storeResult(_ result: IdentificationResult, at index: Int) {
        stampImages[index].result = result
        stampImages[index].draft = IdentificationResultView.Draft(result: result, reverseImage: nil)
        stampImages[index].updateSummary(from: result.identification)
        saveReview(stampImages[index])
        rememberBatch()
    }

    private func finishBatch() async {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AudioServicesPlaySystemSound(SystemSoundID(1025))
        try? await Task.sleep(for: .seconds(2))
    }

    private func rememberBatch() {
        guard let collectionID = batchCollectionID, collectionID == appState.selectedCollectionID else { return }
        let rows = stampImages.compactMap { item -> IdentifiedBatch.Row? in
            guard item.savedRecordID != nil || item.result != nil else { return nil }
            return IdentifiedBatch.Row(id: item.id, recordID: item.savedRecordID)
        }
        let selection = rows.first { $0.id == selectedImageID }?.id
        appState.identifiedBatch = rows.isEmpty ? nil : IdentifiedBatch(
            collectionID: collectionID, rows: rows, selectedID: selection
        )
    }

    private func saveReview(_ item: BulkStampImage) {
        guard let draft = item.draft, let result = item.result else { return }
        do {
            let review = BatchReview(
                identifications: draft.identifications, response: result.rawResponse,
                backResponse: draft.backResponse, front: try ImageStorage.storedJPEGData(for: item.displayImage),
                reverse: try draft.reverseImage.map { try ImageStorage.storedJPEGData(for: $0) }
            )
            let url = IdentifiedBatch.reviewURL(for: item.id)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListEncoder().encode(review).write(to: url, options: .atomic)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreBatch(_ batch: IdentifiedBatch) {
        let records = appState.savedStamps
        let indices = Dictionary(uniqueKeysWithValues: records.indices.map { (records[$0].id, $0) })
        stampImages = batch.rows.enumerated().compactMap { index, row in
            let title = localizedStampTitle(index: index)
            if let id = row.recordID {
                guard let index = indices[id] else { return nil }
                var item = BulkStampImage(id: row.id, title: title, image: UIImage(systemName: "photo") ?? UIImage())
                item.savedRecordID = id
                item.refresh(from: records[index])
                return item
            }
            do {
                let data = try Data(contentsOf: IdentifiedBatch.reviewURL(for: row.id))
                let review = try PropertyListDecoder().decode(BatchReview.self, from: data)
                guard let image = UIImage(data: review.front) else { throw CocoaError(.fileReadCorruptFile) }
                var item = BulkStampImage(id: row.id, title: title, image: image)
                let result = IdentificationResult(identifications: review.identifications, rawResponse: review.response)
                item.result = result
                item.draft = IdentificationResultView.Draft(result: result, reverseImage: review.reverse.flatMap { UIImage(data: $0) })
                item.draft?.backResponse = review.backResponse
                item.updateSummary(from: result.identification)
                return item
            } catch {
                errorMessage = error.localizedDescription
                return nil
            }
        }
        selectedImageID = stampImages.first { $0.id == batch.selectedID }?.id
        pendingScrollID = selectedImageID
    }

    private func restoreBatchSelection() {
        // Back, tab switches and relaunches share the same remembered row.
        if let id = appState.identifiedBatch?.selectedID { selectedImageID = id }
        refreshSavedRows()
        guard let selectedImageID, selectedImage != nil else { return }
        navigation.showSidebar()
        pendingScrollID = selectedImageID
    }

    private func refreshSavedRows() {
        guard stampImages.contains(where: { $0.savedRecordID != nil }) else { return }
        let records = appState.savedStamps
        let indices = Dictionary(uniqueKeysWithValues: records.indices.map { (records[$0].id, $0) })
        let originalCount = stampImages.count
        stampImages = stampImages.compactMap { item in
            guard let id = item.savedRecordID else { return item }
            guard let index = indices[id] else { return nil }
            var updated = item
            updated.refresh(from: records[index])
            return updated
        }
        if stampImages.isEmpty {
            resetBulkList()
        } else if stampImages.count != originalCount {
            // The offscreen list can still reference old row indexes when edits and deletes coincide.
            queueListID = UUID()
        }
    }

    private func markSaved(imageID: UUID, recordID: Int, front: UIImage? = nil) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].image = front ?? stampImages[index].displayImage
        if let record = appState.savedStamps.first(where: { $0.id == recordID }) {
            // Retain a thumbnail while other tabs are active. The full photo is saved on disk.
            stampImages[index].refresh(from: record)
        }
        stampImages[index].savedRecordID = recordID
        rememberBatch()
    }

    private func removeResult(for imageID: UUID) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }),
              let result = stampImages[index].result else { return }
        removeTemporaryFiles(for: result)
        stampImages[index].result = nil
        stampImages[index].draft = nil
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

private struct BatchReview: Codable {
    let identifications: [StampIdentification]
    let response: String
    let backResponse: String?
    let front: Data
    let reverse: Data?
}

private struct BulkStampImage: Identifiable {
    var id = UUID()
    let title: String
    var image: UIImage
    var identificationFailed = false
    var resultTitle: String?
    var estimatedValue: String?
    var rarity: Int?
    var savedRecordID: Int?
    private(set) var frontModifiedAt: Date?
    var result: IdentificationResult?
    var draft: IdentificationResultView.Draft?

    var displayImage: UIImage {
        draft?.frontOverride ?? result?.framedObverse ?? image
    }

    mutating func updateSummary(from stamp: StampIdentification) {
        identificationFailed = false
        resultTitle = stamp.displayTitle
        estimatedValue = stamp.estimatedValue
        rarity = stamp.rarity
    }

    mutating func refresh(from record: StampRecord) {
        updateSummary(from: record.identification)
        // Cropping and rotating overwrite the same JPEG. Decode only changed fronts.
        guard let url = ImageStorage.url(for: record.obverseImagePath),
              let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              modified != frontModifiedAt,
              let front = ImageStorage.previewImage(from: url, maxDimension: 360) else { return }
        image = front
        frontModifiedAt = modified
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
