import PhotosUI
import SwiftUI
import UIKit

struct StampEditView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false

    private let original: StampIdentification
    private let frontURL: URL?
    private let frontImage: UIImage?
    private let initialDisplayValues: [String: String]
    private let allowsReversePhotoEditing: Bool
    private let onSave: (StampIdentification, StampReverseImageChange) -> Void

    // Basic Info
    @State private var shortDesc: String
    @State private var country: String
    @State private var year: String
    @State private var denomination: String
    @State private var color: String
    @State private var stampCategory: String
    @State private var category: String
    @State private var designSubject: String
    @State private var scottNumber: String
    @State private var scottMatch: ScottMatch?
    @State private var michelNumber: String
    @State private var gibbonsNumber: String

    // Value & Condition
    @State private var estimatedValue: String
    @State private var askingPrice: String
    @State private var condition: String
    @State private var isUsed: Bool
    @State private var centering: String
    @State private var gumType: String
    @State private var faults: String
    @State private var cancelType: String
    @State private var conditionComments: String
    @State private var rarity: Int

    // Personal Notes
    @State private var personalNotes: String

    // Topics
    @State private var topics: [String]
    @State private var newTopicText = ""
    @State private var isShowingTopicPicker = false

    // Reverse Image
    @State private var reversePreviewImage: UIImage?
    @State private var reverseImageChange: StampReverseImageChange = .unchanged
    @State private var hingeCondition: HingeCondition?
    @State private var hingeCheck: HingeCheckState?
    @State private var isShowingCamera = false
    @State private var cameraCapturedImage: UIImage?
    @State private var reversePhotoPickerItem: PhotosPickerItem?
    @State private var reversePhotoLoadFailed = false

    // Philatelic Details
    @State private var format: String
    @State private var perforation: String
    @State private var watermark: String
    @State private var printingMethod: String
    @State private var plateNumber: String
    @State private var variety: String
    @State private var designers: String
    @State private var stampSizeMM: String
    @State private var textOnStamp: String
    @State private var issuerType: String
    @State private var isPostalStationery: Bool
    @State private var gradingService: String
    @State private var certificationNumber: String

    // Background Notes
    @State private var historicalNotes: String
    @State private var interestingFacts: String

    init(
        identification: StampIdentification,
        frontURL: URL? = nil,
        frontImage: UIImage? = nil,
        reverseImage: UIImage?,
        allowsReversePhotoEditing: Bool = true,
        onSave: @escaping (StampIdentification, StampReverseImageChange) -> Void
    ) {
        self.original = identification
        self.frontURL = frontURL
        self.frontImage = frontImage
        self.allowsReversePhotoEditing = allowsReversePhotoEditing
        self.onSave = onSave

        func initial(_ key: String, fallback: String) -> String {
            identification.localizedValue(for: key, fallback: fallback)
        }

        let displayShortDesc = initial("short_desc", fallback: identification.shortDesc)
        let displayCountry = initial("country", fallback: identification.country)
        let displayDenomination = initial("denomination", fallback: identification.denomination)
        let displayColor = initial("color", fallback: identification.color)
        let displayStampCategory = initial("stamp_category", fallback: identification.stampCategory)
        let displayCategory = initial("category", fallback: identification.category)
        let displayDesignSubject = initial("design_subject", fallback: identification.designSubject)
        let displayCondition = initial("condition", fallback: identification.condition)
        let displayCentering = initial("centering", fallback: identification.centering)
        let displayGumType = initial("gum_type", fallback: identification.gumType)
        let displayFaults = initial("faults", fallback: identification.faults)
        let displayCancelType = initial("cancel_type", fallback: identification.cancelType)
        let displayConditionComments = initial("condition_comments", fallback: identification.conditionComments)
        let displayFormat = initial("format", fallback: identification.format)
        let displayPrintingMethod = initial("printing_method", fallback: identification.printingMethod)
        let displayVariety = initial("variety", fallback: identification.variety)
        let displayDesigners = initial("designers", fallback: identification.designers)
        let displayIssuerType = initial("issuer_type", fallback: identification.issuerType)
        let displayHistoricalNotes = initial("historical_notes", fallback: identification.historicalNotes)
        let displayInterestingFacts = initial("interesting_facts", fallback: identification.interestingFacts)

        self.initialDisplayValues = [
            "short_desc": displayShortDesc,
            "country": displayCountry,
            "denomination": displayDenomination,
            "color": displayColor,
            "stamp_category": displayStampCategory,
            "category": displayCategory,
            "design_subject": displayDesignSubject,
            "condition": displayCondition,
            "centering": displayCentering,
            "gum_type": displayGumType,
            "faults": displayFaults,
            "cancel_type": displayCancelType,
            "condition_comments": displayConditionComments,
            "format": displayFormat,
            "printing_method": displayPrintingMethod,
            "variety": displayVariety,
            "designers": displayDesigners,
            "issuer_type": displayIssuerType,
            "historical_notes": displayHistoricalNotes,
            "interesting_facts": displayInterestingFacts
        ]

        _shortDesc = State(initialValue: displayShortDesc)
        _country = State(initialValue: displayCountry)
        _year = State(initialValue: identification.year)
        _denomination = State(initialValue: displayDenomination)
        _color = State(initialValue: displayColor)
        _stampCategory = State(initialValue: displayStampCategory)
        _category = State(initialValue: displayCategory)
        _designSubject = State(initialValue: displayDesignSubject)

        _estimatedValue = State(initialValue: identification.estimatedValue)
        _askingPrice = State(initialValue: identification.askingPrice)
        _condition = State(initialValue: displayCondition)
        _isUsed = State(initialValue: identification.isUsed)
        _centering = State(initialValue: displayCentering)
        _gumType = State(initialValue: displayGumType)
        _faults = State(initialValue: displayFaults)
        _cancelType = State(initialValue: displayCancelType)
        _conditionComments = State(initialValue: displayConditionComments)
        _rarity = State(initialValue: min(max(identification.rarity, 0), 10))

        _personalNotes = State(initialValue: identification.personalNotes)
        _topics = State(initialValue: identification.topics)
        _reversePreviewImage = State(initialValue: reverseImage)
        _hingeCondition = State(initialValue: identification.hingeCondition)

        _format = State(initialValue: displayFormat)
        _perforation = State(initialValue: identification.perforation)
        _watermark = State(initialValue: identification.watermark)
        _printingMethod = State(initialValue: displayPrintingMethod)
        _plateNumber = State(initialValue: identification.plateNumber)
        _variety = State(initialValue: displayVariety)
        _designers = State(initialValue: displayDesigners)
        _stampSizeMM = State(initialValue: identification.stampSizeMM)
        _scottNumber = State(initialValue: identification.scottNumber ?? "")
        _scottMatch = State(initialValue: identification.scottMatch)
        _michelNumber = State(initialValue: identification.michelNumber ?? "")
        _gibbonsNumber = State(initialValue: identification.gibbonsNumber ?? "")
        _textOnStamp = State(initialValue: identification.textOnStamp)
        _issuerType = State(initialValue: displayIssuerType)
        _isPostalStationery = State(initialValue: identification.isPostalStationery)
        _gradingService = State(initialValue: identification.gradingService)
        _certificationNumber = State(initialValue: identification.certificationNumber)

        _historicalNotes = State(initialValue: displayHistoricalNotes)
        _interestingFacts = State(initialValue: displayInterestingFacts)
    }

    var body: some View {
        NavigationStack {
            Form {
                basicInfoSection
                valueAndConditionSection
                personalNotesSection
                topicsSection
                if allowsReversePhotoEditing {
                    reversePhotoSection
                }
                philatelicDetailsSection
                backgroundNotesSection
            }
            .navigationTitle("Edit Stamp")
            .task(id: [country, year, denomination, designSubject, shortDesc, perforation, textOnStamp, format,
                       color, variety, issuerType, stampCategory, plateNumber, String(isPostalStationery)]) {
                let stamp = editedIdentification()
                if let match = original.scottMatch, stamp.country == original.country,
                   stamp.year == original.year, stamp.denomination == original.denomination,
                   stamp.designSubject == original.designSubject, stamp.shortDesc == original.shortDesc,
                   stamp.perforation == original.perforation, stamp.textOnStamp == original.textOnStamp,
                   stamp.color == original.color, stamp.variety == original.variety, stamp.issuerType == original.issuerType,
                   stamp.stampCategory == original.stampCategory, stamp.plateNumber == original.plateNumber,
                   stamp.format == original.format, stamp.isPostalStationery == original.isPostalStationery {
                    scottMatch = match
                    return
                }
                scottMatch = nil
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                let match = await StampCatalog.suggestions(for: stamp, frontURL: frontURL, frontImage: frontImage)
                if !Task.isCancelled { scottMatch = match }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        saveChanges()
                    }
                    .fontWeight(.semibold)
                    .disabled(isCheckingHinge || reversePhotoPickerItem != nil)
                }
            }
            .fullScreenCover(isPresented: $isShowingCamera) {
                ImagePicker(
                    source: .camera,
                    image: $cameraCapturedImage,
                    saveCameraCapturesToPhotoLibrary: saveCameraCapturesToPhotoLibrary,
                    cameraSide: .back
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $isShowingTopicPicker) {
                TopicPickerSheet(
                    existingTopics: allSuggestedTopics,
                    selectedTopics: Set(topics.map { $0.lowercased() })
                ) { pickedTopic in
                    addTopic(pickedTopic)
                    isShowingTopicPicker = false
                }
            }
            .onChange(of: cameraCapturedImage) { _, image in
                guard let image else { return }
                setReversePhoto(image)
                cameraCapturedImage = nil
            }
            .task(id: reversePhotoPickerItem) {
                guard let item = reversePhotoPickerItem else { return }
                let data = try? await item.loadTransferable(type: Data.self)
                guard !Task.isCancelled, item == reversePhotoPickerItem else { return }
                reversePhotoPickerItem = nil
                if let data, let image = UIImage(data: data) {
                    setReversePhoto(image)
                } else {
                    reversePhotoLoadFailed = true
                }
            }
            .alert("Could Not Complete Action", isPresented: $reversePhotoLoadFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(CocoaError(.fileReadCorruptFile).localizedDescription)
            }
            .onChange(of: original.hingeCondition) { previous, current in
                if case .unchanged = reverseImageChange, hingeCondition == previous {
                    hingeCondition = current
                }
            }
            .task(id: hingeCheck) {
                guard isCheckingHinge, let image = reversePreviewImage else { return }
                let request = hingeCheck
                do {
                    let result = try await GeminiStampIdentifier().assessHinge(in: image)
                    guard !Task.isCancelled, request == hingeCheck else { return }
                    hingeCondition = result
                    hingeCheck = nil
                } catch {
                    if !Task.isCancelled, request == hingeCheck { hingeCheck = .failed }
                }
            }
            .onAppear {
                if appState.countryNames.isEmpty {
                    appState.refreshCountryNames()
                }
            }
        }
    }

    private var basicInfoSection: some View {
        Section("Basic Info") {
            labeledTextField("Short Description", text: $shortDesc, axis: .vertical)

            HStack(spacing: 8) {
                labeledTextField("Country", text: $country)

                if !appState.countryNames.isEmpty {
                    Menu {
                        ForEach(appState.countryNames, id: \.self) { name in
                            Button {
                                country = name
                            } label: {
                                if country == name {
                                    Label(name, systemImage: "checkmark")
                                } else {
                                    Text(name)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.up.chevron.down.circle")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Choose Country")
                }
            }

            labeledTextField("Year", text: $year)
            labeledTextField("Scott # (Est.)", text: $scottNumber)
            if let scottMatch {
                ScottCatalogChoices(match: scottMatch, selection: scottNumber) { scottNumber = $0 }
            }
            labeledTextField("Michel #", text: $michelNumber)
            labeledTextField("Gibbons #", text: $gibbonsNumber)
            labeledTextField("Denomination", text: $denomination)
            labeledTextField("Color", text: $color)
            labeledTextField("Stamp Category", text: $stampCategory)
            labeledTextField("Category", text: $category)
            labeledTextField("Design Subject", text: $designSubject)
        }
    }

    private var valueAndConditionSection: some View {
        Section("Value & Condition") {
            labeledTextField("Estimated Value", text: $estimatedValue)
            labeledTextField("Asking Price", text: $askingPrice)
            labeledTextField("Condition", text: $condition)
            Toggle("Used", isOn: $isUsed)
            labeledTextField("Centering", text: $centering)
            labeledTextField("Gum Type", text: $gumType)
            labeledTextField("Faults", text: $faults, axis: .vertical)
            labeledTextField("Cancel Type", text: $cancelType)
            labeledTextField("Condition Notes", text: $conditionComments, axis: .vertical)

            Stepper(value: $rarity, in: 0...10) {
                HStack {
                    Text("Rarity")
                    Spacer()
                    if rarity == 0 {
                        Text("Not Set")
                            .foregroundStyle(.secondary)
                    } else {
                        RarityBadge(value: rarity)
                    }
                }
            }
        }
    }

    private var personalNotesSection: some View {
        Section("Personal Notes") {
            TextField(
                "Add personal notes, purchase details, or reminders...",
                text: $personalNotes,
                axis: .vertical
            )
            .lineLimit(3...8)
        }
    }

    private var topicsSection: some View {
        Section {
            ForEach(topics, id: \.self) { topic in
                HStack {
                    Text(localizedTopicName(topic))
                    Spacer()
                    Button(role: .destructive) {
                        removeTopic(topic)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete topic \(localizedTopicName(topic))")
                }
            }

            if topics.count < 3 {
                HStack(spacing: 8) {
                    TextField("Add custom topic", text: $newTopicText)
                        .submitLabel(.done)
                        .onSubmit {
                            addCustomTopic()
                        }

                    Button {
                        addCustomTopic()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmedNewTopic.isEmpty)
                    .accessibilityLabel("Add Topic")
                }

                Button {
                    isShowingTopicPicker = true
                } label: {
                    Label("Browse Official Topics", systemImage: "tag")
                }
            }
        } header: {
            Text("Topics")
        } footer: {
            Text("Up to 3 topics can be assigned to a stamp.")
        }
    }

    private var isCheckingHinge: Bool {
        if case .checking = hingeCheck { return true }
        return false
    }

    private func setReversePhoto(_ image: UIImage?) {
        reversePhotoPickerItem = nil
        reversePreviewImage = image
        reverseImageChange = image.map(StampReverseImageChange.set) ?? .remove
        hingeCondition = nil
        hingeCheck = image != nil && appState.isIdentificationAccessAllowed ? .checking(UUID()) : nil
    }

    private var reversePhotoSection: some View {
        Section("Back (Reverse) Photo") {
            if let reversePreviewImage {
                HStack {
                    Spacer()
                    Image(uiImage: reversePreviewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Spacer()
                }
                .padding(.vertical, 4)
                if isCheckingHinge {
                    HStack {
                        ProgressView("Checking the Back…")
                        Spacer()
                        Button("Skip") { hingeCheck = nil }
                            .buttonStyle(.borderless)
                    }
                } else {
                    Picker("Hinge & Gum", selection: $hingeCondition) {
                        if hingeCondition == nil {
                            Text("Not assessed").tag(nil as HingeCondition?)
                        }
                        ForEach(HingeCondition.allCases, id: \.self) { condition in
                            Text(condition.localizedTitle).tag(Optional(condition))
                        }
                    }
                    if hingeCheck == .failed && hingeCondition == nil {
                        Text("Couldn’t assess this photo.")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("No back photo attached.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    isShowingCamera = true
                } label: {
                    Label("Camera", systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))

                PhotosPicker(selection: $reversePhotoPickerItem, matching: .images) {
                    Label("Photos", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            if reversePreviewImage != nil {
                Button(role: .destructive) {
                    setReversePhoto(nil)
                } label: {
                    Label("Remove Back Photo", systemImage: "trash")
                }
            }
        }
    }

    private var philatelicDetailsSection: some View {
        Section("Philatelic Details") {
            labeledTextField("Format", text: $format)
            labeledTextField("Perforation", text: $perforation)
            labeledTextField("Watermark", text: $watermark)
            labeledTextField("Printing Method", text: $printingMethod)
            labeledTextField("Plate Number", text: $plateNumber)
            labeledTextField("Variety", text: $variety)
            labeledTextField("Designers", text: $designers)
            labeledTextField("Stamp Size", text: $stampSizeMM)
            labeledTextField("Text on Stamp", text: $textOnStamp, axis: .vertical)
            labeledTextField("Issuer Type", text: $issuerType)
            Toggle("Postal Stationery", isOn: $isPostalStationery)
            labeledTextField("Grading Service", text: $gradingService)
            labeledTextField("Certification #", text: $certificationNumber)
        }
    }

    private var backgroundNotesSection: some View {
        Section("Historical Notes & Facts") {
            labeledTextField("Historical Notes", text: $historicalNotes, axis: .vertical)
            labeledTextField("Interesting Facts", text: $interestingFacts, axis: .vertical)
        }
    }

    private func labeledTextField(
        _ label: LocalizedStringKey,
        text: Binding<String>,
        axis: Axis = .horizontal
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(label, text: text, axis: axis)
                .lineLimit(axis == .vertical ? 2...6 : 1...1)
        }
        .padding(.vertical, 2)
    }

    private var trimmedNewTopic: String {
        newTopicText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addCustomTopic() {
        let candidate = trimmedNewTopic
        guard !candidate.isEmpty else { return }
        addTopic(candidate)
        newTopicText = ""
    }

    private func addTopic(_ topic: String) {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, topics.count < 3 else { return }
        guard !topics.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        topics.append(trimmed)
    }

    private func removeTopic(_ topic: String) {
        topics.removeAll { $0 == topic }
    }

    private var allSuggestedTopics: [String] {
        var seen = Set<String>()
        var combined: [String] = []

        for topic in Self.officialTopics + appState.savedStamps.flatMap(\.identification.topics) {
            let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                combined.append(trimmed)
            }
        }

        return combined.sorted {
            localizedTopicName($0).localizedCaseInsensitiveCompare(localizedTopicName($1)) == .orderedAscending
        }
    }

    private static let officialTopics: [String] = {
        guard let url = Bundle.main.url(forResource: "Topics", withExtension: "strings", subdirectory: nil, localization: "fr")
                ?? Bundle.main.url(forResource: "Topics", withExtension: "strings"),
              let dictionary = NSDictionary(contentsOf: url) as? [String: String] else {
            return []
        }
        return Array(dictionary.keys)
    }()

    private func saveChanges() {
        var updated = editedIdentification()
        updated.scottMatch = scottMatch
        updated.hingeCondition = hingeCondition
        switch reverseImageChange {
        case .unchanged: break
        case .set, .remove: updated.reverseEvidence = nil
        }
        onSave(updated, reverseImageChange)
        dismiss()
    }

    private func editedIdentification() -> StampIdentification {
        var updated = original
        var updatedLocalizations = original.localizations

        func applyLocalizedField(
            _ editedValue: String,
            key: String,
            originalCanonical: String,
            assign: (String) -> Void
        ) {
            let trimmed = editedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let initialDisplayed = (initialDisplayValues[key] ?? originalCanonical)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed != initialDisplayed else {
                assign(originalCanonical)
                return
            }
            assign(trimmed)
            for languageCode in updatedLocalizations.keys {
                updatedLocalizations[languageCode]?[key] = nil
            }
        }

        applyLocalizedField(shortDesc, key: "short_desc", originalCanonical: original.shortDesc) { updated.shortDesc = $0 }
        applyLocalizedField(country, key: "country", originalCanonical: original.country) { updated.country = $0 }
        applyLocalizedField(denomination, key: "denomination", originalCanonical: original.denomination) { updated.denomination = $0 }
        applyLocalizedField(color, key: "color", originalCanonical: original.color) { updated.color = $0 }
        applyLocalizedField(stampCategory, key: "stamp_category", originalCanonical: original.stampCategory) { updated.stampCategory = $0 }
        applyLocalizedField(category, key: "category", originalCanonical: original.category) { updated.category = $0 }
        applyLocalizedField(designSubject, key: "design_subject", originalCanonical: original.designSubject) { updated.designSubject = $0 }
        applyLocalizedField(condition, key: "condition", originalCanonical: original.condition) { updated.condition = $0 }
        applyLocalizedField(centering, key: "centering", originalCanonical: original.centering) { updated.centering = $0 }
        applyLocalizedField(gumType, key: "gum_type", originalCanonical: original.gumType) { updated.gumType = $0 }
        applyLocalizedField(faults, key: "faults", originalCanonical: original.faults) { updated.faults = $0 }
        applyLocalizedField(cancelType, key: "cancel_type", originalCanonical: original.cancelType) { updated.cancelType = $0 }
        applyLocalizedField(conditionComments, key: "condition_comments", originalCanonical: original.conditionComments) { updated.conditionComments = $0 }
        applyLocalizedField(format, key: "format", originalCanonical: original.format) { updated.format = $0 }
        applyLocalizedField(printingMethod, key: "printing_method", originalCanonical: original.printingMethod) { updated.printingMethod = $0 }
        applyLocalizedField(variety, key: "variety", originalCanonical: original.variety) { updated.variety = $0 }
        applyLocalizedField(designers, key: "designers", originalCanonical: original.designers) { updated.designers = $0 }
        applyLocalizedField(issuerType, key: "issuer_type", originalCanonical: original.issuerType) { updated.issuerType = $0 }
        applyLocalizedField(historicalNotes, key: "historical_notes", originalCanonical: original.historicalNotes) { updated.historicalNotes = $0 }
        applyLocalizedField(interestingFacts, key: "interesting_facts", originalCanonical: original.interestingFacts) { updated.interestingFacts = $0 }

        updated.year = year.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScott = scottNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMichel = michelNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedGibbons = gibbonsNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.scottNumber = trimmedScott.isEmpty ? nil : trimmedScott
        updated.michelNumber = trimmedMichel.isEmpty ? nil : trimmedMichel
        updated.gibbonsNumber = trimmedGibbons.isEmpty ? nil : trimmedGibbons
        updated.estimatedValue = estimatedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.askingPrice = askingPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.isUsed = isUsed
        updated.rarity = rarity
        updated.personalNotes = personalNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        let compactTopics = Array(topics.prefix(3))
        updated.topic1 = compactTopics.indices.contains(0) ? compactTopics[0] : ""
        updated.topic2 = compactTopics.indices.contains(1) ? compactTopics[1] : ""
        updated.topic3 = compactTopics.indices.contains(2) ? compactTopics[2] : ""

        updated.perforation = perforation.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.watermark = watermark.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.plateNumber = plateNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.stampSizeMM = stampSizeMM.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.textOnStamp = textOnStamp.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.isPostalStationery = isPostalStationery
        updated.gradingService = gradingService.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.certificationNumber = certificationNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.localizations = updatedLocalizations

        return updated
    }
}

private struct TopicPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let existingTopics: [String]
    let selectedTopics: Set<String>
    let onSelect: (String) -> Void

    @State private var searchText = ""

    private var filteredTopics: [String] {
        let available = existingTopics.filter { !selectedTopics.contains($0.lowercased()) }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return available }
        return available.filter { topic in
            topic.localizedCaseInsensitiveContains(query)
                || localizedTopicName(topic).localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredTopics.isEmpty {
                    ContentUnavailableView("No Matching Topics", systemImage: "tag")
                } else {
                    ForEach(filteredTopics, id: \.self) { topic in
                        Button {
                            onSelect(topic)
                        } label: {
                            Text(localizedTopicName(topic))
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search topics")
            .navigationTitle("Choose Topic")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}
