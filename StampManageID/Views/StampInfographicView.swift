import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct StampInfographicView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("stampInfographic.reviewAfterSaving") private var reviewAfterSaving = false
    @State private var document: InfographicSheet
    @State private var current = 0
    @State private var editingStamps = false
    @FocusState private var editingText: Bool
    @State private var renderer = InfographicRenderer()
    @State private var preview: InfographicPreview?
    @State private var renderedPage: InfographicSheet?
    @State private var previewError: String?
    @State private var errorMessage: String?
    @State private var feedback: String?
    @State private var busy = false
    @State private var shareFiles: InfographicFiles?
    @State private var reviewFiles: InfographicFiles?
    @State private var reviewURL: URL?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var listing: Listing?
    private let records: [StampRecord]

    init(records: [StampRecord]) {
        self.records = records
        _document = State(initialValue: InfographicSheet(stamps: records.map(InfographicStamp.init), options: .load()))
    }

    private var multiple: Bool { records.count > 1 }
    private var separate: Bool { multiple && document.options.individual }
    private var page: InfographicSheet { document.page(at: current) }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if geometry.size.width > 700 && geometry.size.width > geometry.size.height {
                    HStack(spacing: 0) {
                        previewPanel(height: max(80, geometry.size.height - 110))
                        settings.frame(width: geometry.size.width * 0.52)
                    }
                } else {
                    VStack(spacing: 0) {
                        previewPanel(height: max(70, min(330, geometry.size.height * (editingText ? 0.22 : 0.34))))
                        settings
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Stamp Infographic")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !editingText { actions }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            run { try await openListing() }
                        } label: {
                            Label("Listing Images", systemImage: "tag")
                        }
                        Toggle("Preview After Saving", isOn: $reviewAfterSaving)
                        Button {
                            document.options = InfographicOptions()
                            reviewAfterSaving = false
                        } label: {
                            Label("Reset Layout", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Label("More Options", systemImage: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if editingText { editingText = false }
                        else { dismiss() }
                    }
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .overlay {
                if busy {
                    ProgressView().padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .task(id: page) { await refresh(page) }
            .onChange(of: current) { _, _ in editingText = false }
            .onChange(of: editingStamps) { _, _ in editingText = false }
            .onChange(of: document.options) { _, options in options.save() }
            .onChange(of: pickedPhoto) { _, item in
                guard let item else { return }
                let index = current
                run {
                    defer { pickedPhoto = nil }
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw InfographicError.noImage }
                    document.stamps[index].catalogImage = try await renderer.catalogPhoto(data)
                }
            }
            .sheet(item: $shareFiles) { files in
                InfographicShareSheet(urls: files.urls)
            }
            .quickLookPreview($reviewURL, in: reviewFiles?.urls ?? [])
            .onChange(of: reviewURL) { _, url in
                if url == nil { reviewFiles = nil }
            }
            .sheet(item: $listing) { listing in
                if listing.entries.count == 1, let stamp = listing.entries.first {
                    StampShareImageSheet(identification: stamp.identification, obverseImage: stamp.obverseImage,
                                         reverseImage: stamp.reverseImage)
                } else {
                    MultiStampShareImageSheet(entries: listing.entries)
                }
            }
            .alert("Infographic", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private func previewPanel(height: CGFloat) -> some View {
        VStack(spacing: 8) {
            if let preview {
                Button {
                    run { try await showPreview() }
                } label: {
                    Image(uiImage: preview.image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: height)
                        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Enlarge Preview")
                .disabled(renderedPage != page)
                .overlay {
                    if renderedPage != page {
                        ProgressView().padding(10).background(.regularMaterial, in: Circle())
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: "plus.magnifyingglass")
                    Text(verbatim: "\(Int(preview.size.width)) × \(Int(preview.size.height)) px")
                    if separate {
                        Text("· \(current + 1) of \(records.count)")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                if preview.missingPhotos > 0 {
                    Button {
                        editingStamps = true
                    } label: {
                        Label("Missing images (\(preview.missingPhotos)) · Choose photos", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                    }
                } else if preview.catalogFallbacks > 0 {
                    Text("Using catalog photos (\(preview.catalogFallbacks))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if let previewError {
                Text(previewError).font(.callout).multilineTextAlignment(.center)
                if multiple && !separate {
                    Button("One PNG per Stamp") { document.options.individual = true }
                }
            } else {
                ProgressView().frame(height: height)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            Picker("Options", selection: $editingStamps) {
                Text("Layout").tag(false)
                Text("Stamp Details").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            if multiple && (editingStamps || separate) { stampNavigator }
            Form {
                if editingStamps {
                    stampSettings
                } else {
                    layoutSettings
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var stampNavigator: some View {
        HStack {
            Button { current -= 1 } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .disabled(current == 0)
            .accessibilityLabel("Previous Stamp")
            Picker("Stamp", selection: $current) {
                ForEach(records.indices, id: \.self) { index in
                    Text(verbatim: "\(index + 1). \(records[index].identification.displayTitle)").tag(index)
                }
            }
            .labelsHidden()
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            Button { current += 1 } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(current == records.count - 1)
            .accessibilityLabel("Next Stamp")
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var layoutSettings: some View {
        Section {
            if multiple {
                Picker("Output", selection: $document.options.individual) {
                    Text("Combined PNG").tag(false)
                    Text("One PNG per Stamp").tag(true)
                }
            }
            Picker("Size", selection: $document.options.size) {
                Text("Fit Content").tag(InfographicOptions.Size.automatic)
                Text("Square (1:1)").tag(InfographicOptions.Size.square)
                Text("Portrait (4:5)").tag(InfographicOptions.Size.portrait)
                Text("Story (9:16)").tag(InfographicOptions.Size.story)
            }
            Picker("Photos", selection: $document.options.photos) {
                Text("Front and Back").tag(InfographicOptions.Photos.both)
                Text("Front Only").tag(InfographicOptions.Photos.front)
                Text("Catalog Image").tag(InfographicOptions.Photos.catalog)
            }
            Picker("Background", selection: $document.options.theme) {
                ForEach(InfographicOptions.Theme.allCases, id: \.self) { theme in
                    Text(theme.title).tag(theme)
                }
            }
            Picker("Font", selection: $document.options.face) {
                ForEach(InfographicOptions.Face.allCases, id: \.self) { face in
                    Text(face == .system ? String(localized: "System") : face.rawValue)
                        .font(Font(face.font(17))).tag(face)
                }
            }
            Picker("Text Position", selection: $document.options.placement) {
                Text("Heading Above, Details Below").tag(InfographicOptions.Placement.split)
                Text("All Above").tag(InfographicOptions.Placement.above)
                Text("All Below").tag(InfographicOptions.Placement.below)
            }
            .disabled(document.options.hideText)
        }
        Section {
            TextField("Title (optional)", text: limited($document.options.title, to: 250), axis: .vertical)
                .focused($editingText)
            TextField("Footer (optional)", text: limited($document.options.footer, to: 250), axis: .vertical)
                .focused($editingText)
            Toggle("Hide Stamp Text", isOn: $document.options.hideText)
        } footer: {
            Text("The layout, title, footer and field choices are remembered for your next infographic.")
        }
    }

    @ViewBuilder
    private var stampSettings: some View {
        Section {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                Label("Choose Catalog Image", systemImage: "photo.on.rectangle")
            }
            if document.stamps[current].catalogImage != nil {
                Button("Remove Catalog Image", role: .destructive) { document.stamps[current].catalogImage = nil }
            }
        } footer: {
            Text("Choose a matching image from Photos for this export. It also fills in for missing scans.")
        }
        Section {
            Toggle("Hide Stamp Text", isOn: $document.options.hideText)
            if !document.options.hideText {
                ForEach(InfographicField.allCases, id: \.self) { field in
                    fieldRow(field, index: current)
                }
            }
        } header: {
            Text("Stamp Text")
        } footer: {
            Text("Field choices apply to all stamps. Edits affect only this export. Check estimated Scott numbers before sharing.")
        }
    }

    private func fieldRow(_ field: InfographicField, index: Int) -> some View {
        let visible = Binding<Bool>(
            get: { !document.options.hidden.contains(field) },
            set: { shown in
                if shown { document.options.hidden.remove(field) }
                else { document.options.hidden.insert(field) }
            }
        )
        let text = Binding<String>(
            get: { document.stamps[index].fields[field, default: ""] },
            set: { document.stamps[index].fields[field] = $0 }
        )
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(field.title, isOn: visible).font(.subheadline.weight(.medium))
            if visible.wrappedValue {
                TextField(field.title, text: limited(text, to: field == .price ? 48 : 500), axis: .vertical)
                    .lineLimit(1...5)
                    .focused($editingText)
            }
        }
    }

    private func limited(_ binding: Binding<String>, to length: Int) -> Binding<String> {
        Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = String($0.prefix(length)) })
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let feedback {
                Label(feedback, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.medium)).foregroundStyle(.green)
                    .task(id: feedback) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { self.feedback = nil }
                    }
            }
            HStack {
                Button {
                    run {
                        let data = try await renderer.png(page)
                        UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
                        confirm(String(localized: "Copied!"))
                    }
                } label: {
                    Label(separate ? "Copy Preview" : "Copy Infographic", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    run { shareFiles = try await renderer.export(document) }
                } label: {
                    Label(separate ? "Share All" : "Share", systemImage: "square.and.arrow.up")
                        .frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                Menu {
                    Button {
                        run { try await savePhotos() }
                    } label: {
                        Label(separate ? "Save All to Photos" : "Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        UIPasteboard.general.string = page.caption
                        confirm(String(localized: "Text Copied!"))
                    } label: {
                        Label("Copy Caption", systemImage: "text.quote")
                    }
                    .disabled(page.caption.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Save or Copy Caption")
            }
            .font(.subheadline.weight(.semibold))
        }
        .disabled(preview == nil || renderedPage != page)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func refresh(_ snapshot: InfographicSheet) async {
        previewError = nil
        do {
            try await Task.sleep(for: .milliseconds(180))
            let result = try await renderer.preview(snapshot)
            guard !Task.isCancelled, snapshot == page else { return }
            renderedPage = snapshot
            preview = result
        } catch {
            guard !Task.isCancelled, snapshot == page else { return }
            renderedPage = nil
            preview = nil
            previewError = error.localizedDescription
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await operation() }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func confirm(_ message: String) {
        feedback = message
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func showPreview() async throws {
        let files = try await renderer.export(page)
        reviewFiles = files
        reviewURL = files.urls.first
    }

    private func savePhotos() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            errorMessage = String(localized: "Allow StampManage ID to add photos in Settings, or use Share to save the PNGs to Files.")
            return
        }
        let files = try await renderer.export(document)
        let urls = files.urls
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, fileURL: url, options: nil)
            }
        }
        confirm(String(localized: "Saved!"))
        if reviewAfterSaving {
            reviewFiles = files
            reviewURL = urls.first
        }
    }

    // Keep the existing listing layouts, photo cleanup and full-size listing
    // packs independent of the infographic's field edits and PNG settings.
    private struct Listing: Identifiable {
        let id = UUID()
        let entries: [MultiStampShareEntry]
    }

    private func openListing() async throws {
        guard records.count <= MultiStampShareImageRenderer.maxSupportedStamps else {
            errorMessage = String(localized: "Listing layouts support up to 12 stamps. Use the infographic for larger selections.")
            return
        }
        let entries = await Task.detached(priority: .userInitiated) { [records] in
            records.compactMap { record -> MultiStampShareEntry? in
                guard let front = ImageStorage.loadOriginal(path: record.obverseImagePath)
                    ?? ImageStorage.load(path: record.obverseImagePath) else { return nil }
                return MultiStampShareEntry(id: record.id, identification: record.identification,
                                            obverseImage: front, reverseImage: ImageStorage.loadOriginal(path: record.reverseImagePath)
                                                ?? ImageStorage.load(path: record.reverseImagePath))
            }
        }.value
        guard entries.count == records.count else {
            errorMessage = String(localized: "Listing layouts require a front photo for every stamp.")
            return
        }
        listing = Listing(entries: entries)
    }
}

extension InfographicFiles: Identifiable {}

private struct InfographicShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
