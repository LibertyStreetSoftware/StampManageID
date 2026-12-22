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
    @State private var identifyingID: UUID?
    @State private var individualScanPhase: StampScanPhase = .idle
    @State private var batchProgress: BatchProgress?
    @State private var reviewsBatchResults = false
    @State private var batchID: UUID?
    @State private var selectedImageID: UUID?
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
            guard let request else { return }
            loadCapturedImages(request)
        }
        .task(id: batchID) { [batchID] in
            if let batchID {
                await runBatch(id: batchID)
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
                ScrollViewReader { proxy in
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
                    isShowingCompactResult = false
                }
            )
        )
    }

    private func sidebarRow(for item: BulkStampImage) -> some View {
        let isSelected = selectedImageID == item.id
        return Button {
            selectedImageID = item.id
            navigation.showDetail()
        } label: {
            HStack(spacing: 10) {
                thumbnail(for: item, size: 52)
                rowDescription(for: item)
                Spacer(minLength: 0)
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
            guard appState.selectedTab == .bulkIdentification, stampImages.isEmpty,
                  !isLoadingSelection, identifyingID == nil else { return }
            pickerItems = []
            isShowingPhotoPicker = true
        }
    }

    private func resetBulkList() {
        batchID = nil
        reviewsBatchResults = false
        discardAllResults()
        pickerItems = []
        stampImages = []
        identifyingID = nil
        individualScanPhase = .idle
        batchProgress = nil
        selectedImageID = nil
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
        stampImages.remove(at: index)
        if batchProgress?.failedIDs.remove(id) != nil {
            batchProgress?.total -= 1
            if batchProgress?.failedIDs.isEmpty == true { batchProgress = nil }
        }
        if selectedImageID == id {
            if selectNeighbor, !stampImages.isEmpty {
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

        discardAllResults()
        batchProgress = nil
        stampImages = loadedImages
        selectedImageID = nil
        navigation.showSidebar()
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
                    updateIdentificationSummary(
                        imageID: item.id,
                        resultTitle: result.identification.displayTitle,
                        estimatedValue: result.identification.estimatedValue,
                        rarity: result.identification.rarity
                    )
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
        stampImages[index].identificationFailed = false
        stampImages[index].result = result
        stampImages[index].draft = IdentificationResultView.Draft(result: result, reverseImage: nil)
        stampImages[index].resultTitle = result.identification.displayTitle
        stampImages[index].estimatedValue = result.identification.estimatedValue
        stampImages[index].rarity = result.identification.rarity
    }

    private func finishBatch() async {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        AudioServicesPlaySystemSound(SystemSoundID(1025))
        try? await Task.sleep(for: .seconds(2))
    }

    private func updateIdentificationSummary(imageID: UUID, resultTitle: String, estimatedValue: String, rarity: Int) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].identificationFailed = false
        stampImages[index].resultTitle = resultTitle
        stampImages[index].estimatedValue = estimatedValue
        stampImages[index].rarity = rarity
    }

    private func markSaved(imageID: UUID, recordID: Int, front: UIImage? = nil) {
        guard let index = stampImages.firstIndex(where: { $0.id == imageID }) else { return }
        stampImages[index].image = front ?? stampImages[index].displayImage
        stampImages[index].savedRecordID = recordID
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

private struct BulkStampImage: Identifiable {
    let id = UUID()
    let title: String
    var image: UIImage
    var identificationFailed = false
    var resultTitle: String?
    var estimatedValue: String?
    var rarity: Int?
    var savedRecordID: Int?
    var result: IdentificationResult?
    var draft: IdentificationResultView.Draft?

    var displayImage: UIImage {
        draft?.frontOverride ?? result?.framedObverse ?? image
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
