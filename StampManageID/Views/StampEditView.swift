import PhotosUI
import SwiftUI
import UIKit

struct StampEditView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false

    private let original: StampIdentification
    private let initialDisplayValues: [String: String]
    private let allowsReversePhotoEditing: Bool
    private let onSave: (StampIdentification, StampReverseImageChange) throws -> Void
    @State private var errorMessage: String?

    // Basic Info
    @State private var shortDesc: String
    @State private var country: String
    @State private var year: String
    @State private var isChoosingYear = false
    @State private var denomination: String
    @State private var color: String
    @State private var stampCategory: String
    @State private var category: String
    @State private var designSubject: String
    @State private var scottNumber: String
    @State private var michelNumber: String
    @State private var gibbonsNumber: String

    // Value & Condition
    @State private var estimatedValue: String
    @State private var askingPrice: String
    @State private var condition: String
    @State private var isUsed: Bool
    @State private var centering: String
    @State private var manualHingeCondition: String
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
        reverseImage: UIImage?,
        allowsReversePhotoEditing: Bool = true,
        onSave: @escaping (StampIdentification, StampReverseImageChange) throws -> Void
    ) {
        self.original = identification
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
        _manualHingeCondition = State(initialValue: identification.manualHingeCondition)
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
            .sheet(isPresented: $isChoosingYear) {
                StampYearPicker(year: $year)
                    .presentationDetents([.medium, .large])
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
                    errorMessage = CocoaError(.fileReadCorruptFile).localizedDescription
                }
            }
            .alert("Could Not Complete Action", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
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
            let displayedYear = year.isEmpty ? String(localized: "Not Set") : year
            Button {
                isChoosingYear = true
            } label: {
                HStack {
                    Text("Year").foregroundStyle(.primary)
                    Spacer()
                    Text(displayedYear).monospacedDigit()
                    Image(systemName: "calendar")
                }
            }
            .accessibilityLabel("Year")
            .accessibilityValue(displayedYear)

            conditionField
            labeledTextField("Scott #", text: $scottNumber)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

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
                        choiceIcon
                    }
                    .accessibilityLabel("Choose Country")
                }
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

    private var choiceIcon: some View {
        Image(systemName: "chevron.down.circle")
            .font(.title3)
            .frame(minWidth: 44, minHeight: 44)
    }

    private var conditionField: some View {
        HStack(spacing: 8) {
            labeledTextField("Condition", text: Binding(get: { condition }, set: editConditionText))
            Menu {
                conditionOption(String(localized: "Mint")) {
                    updateCondition(changing: .usage)
                }
                conditionOption(String(localized: "Used"), used: true) {
                    updateCondition(changing: .usage)
                }
                reverseConditionOption(StampTerms.neverHinged)
                Divider()
                Menu("Mint Grades") { conditionGrades(used: false) }
                Menu("Used Grades") { conditionGrades(used: true) }
                Menu("Hinge & Gum") {
                    Section("Hinging") {
                        ForEach(StampTerms.hingeChoices, id: \.value) { reverseConditionOption($0) }
                    }
                    Section("Gum Condition") {
                        ForEach(StampTerms.gumChoices, id: \.value) { reverseConditionOption($0) }
                    }
                    conditionOption(String(localized: "Unused"))
                }
                Divider()
                Button("Clear") { editConditionText("") }
            } label: {
                choiceIcon
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Condition")
            .accessibilityValue(condition)
        }
    }

    private func conditionGrades(used: Bool) -> some View {
        ForEach(StampTerms.grades, id: \.centering) { grade in
            let title = used ? grade.usedTitle : grade.mintTitle
            conditionOption(title, used: used, alternateTitle: used ? grade.usedSummary : nil) {
                centering = grade.centering
            }
        }
    }

    private func reverseConditionOption(_ term: StampTerms.ReverseTerm) -> some View {
        conditionOption(term.condition, used: term.used) {
            manualHingeCondition = StampTerms.setting(term.value, in: manualHingeCondition, assessment: hingeCondition)
        }
    }

    private func conditionOption(_ title: String, used: Bool? = false, alternateTitle: String? = nil,
                                 applyDetails: @escaping () -> Void = {}) -> some View {
        Button {
            condition = title
            if let used { setUsage(used) }
            // Fill the draft only here so subsequent manual edits take precedence.
            applyDetails()
        } label: {
            if condition == title || condition == alternateTitle {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func setUsage(_ used: Bool) {
        if isUsed && !used {
            cancelType = ""
        }
        isUsed = used
    }

    private func editConditionText(_ value: String) {
        condition = value
        // Keep the existing usage for free-form descriptions without a usage term.
        let firstWord = value.lowercased().split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        if ["used", String(localized: "Used").lowercased()].contains(firstWord) {
            setUsage(true)
        } else if ["mint", "unused", "mnh", "mlh", "mh", String(localized: "Mint").lowercased(),
                   String(localized: "Unused").lowercased()].contains(firstWord) {
            setUsage(false)
        } else {
            isUsed = original.isUsed
        }
    }

    private func updateCondition(changing field: StampTerms.GradingField) {
        if let summary = StampTerms.conditionSummary(for: condition, isUsed: isUsed, cancelType: cancelType,
                                                     hingeAndGum: manualHingeCondition, centering: centering,
                                                     changing: field) {
            condition = summary
        }
    }

    private var valueAndConditionSection: some View {
        Section("Value & Condition") {
            labeledTextField("Estimated Value", text: $estimatedValue)
            labeledTextField("Asking Price", text: $askingPrice)
            termField("Centering", text: $centering, onSelection: { updateCondition(changing: .centering) }) {
                termOptions(StampTerms.centering, text: $0)
            }
            termField("Hinge & Gum", text: $manualHingeCondition, prompt: hingeCondition?.localizedTitle,
                      onSelection: { updateCondition(changing: .hingeAndGum) }) { selection in
                Menu("Hinging") {
                    termOptions(StampTerms.hinging, text: selection, mode: .onePerGroup)
                }
                Menu("Gum Condition") {
                    termOptions(StampTerms.gumCondition, text: selection, mode: .onePerGroup)
                }
            }
            termField("Gum Type", text: $gumType) {
                termOptions(StampTerms.gumType, text: $0)
            }
            termField("Faults", text: $faults) {
                termOptions(StampTerms.faults, text: $0, mode: .multiple)
            }
            termField("Cancel Type", text: $cancelType, onSelection: {
                guard !cancelType.isEmpty else { return }
                setUsage(true)
                updateCondition(changing: .usage)
            }) {
                termOptions(StampTerms.cancelType, text: $0)
            }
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
                } else if hingeCheck == .failed && hingeCondition == nil {
                    Text("Couldn’t assess this photo.")
                        .foregroundStyle(.secondary)
                } else if let hingeCondition, manualHingeCondition.isEmpty {
                    HingeConditionView(condition: hingeCondition)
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

    private func termField<Options: View>(
        _ label: LocalizedStringKey,
        text: Binding<String>,
        prompt: String? = nil,
        onSelection: (() -> Void)? = nil,
        @ViewBuilder options: (Binding<String>) -> Options
    ) -> some View {
        // Only menu actions recompute Condition. Typing and forward fills stay independent.
        let selection = Binding(get: { text.wrappedValue }, set: { value in
            text.wrappedValue = value
            onSelection?()
        })
        return HStack(spacing: 8) {
            labeledTextField(label, text: text, axis: .vertical, prompt: prompt.map { Text($0) }, minimumLines: 1)
            Menu {
                options(selection)
                Divider()
                Button("Clear") { selection.wrappedValue = "" }
                    .disabled(text.wrappedValue.isEmpty)
            } label: {
                choiceIcon
            }
            .menuOrder(.fixed)
            .accessibilityLabel(label)
            .accessibilityValue(text.wrappedValue.isEmpty ? prompt ?? "" : text.wrappedValue)
        }
    }

    private enum TermSelection { case single, onePerGroup, multiple }

    private func termOptions(_ options: [String], text: Binding<String>, mode: TermSelection = .single) -> some View {
        let parts = text.wrappedValue.components(separatedBy: ", ").filter { !$0.isEmpty }
        return ForEach(options, id: \.self) { option in
            Button {
                switch mode {
                case .single:
                    text.wrappedValue = option
                case .onePerGroup:
                    text.wrappedValue = StampTerms.setting(option, in: text.wrappedValue,
                                                          assessment: hingeCondition, toggle: true)
                case .multiple:
                    let values = parts.contains(option) ? parts.filter { $0 != option } : parts + [option]
                    text.wrappedValue = values.joined(separator: ", ")
                }
            } label: {
                if parts.contains(option) {
                    Label(option, systemImage: "checkmark")
                } else {
                    Text(option)
                }
            }
        }
    }

    private func labeledTextField(
        _ label: LocalizedStringKey,
        text: Binding<String>,
        axis: Axis = .horizontal,
        prompt: Text? = nil,
        minimumLines: Int = 2
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(label, text: text, prompt: prompt, axis: axis)
                .lineLimit(axis == .vertical ? minimumLines...6 : 1...1)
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
        updated.hingeCondition = hingeCondition
        switch reverseImageChange {
        case .unchanged: break
        case .set, .remove: updated.reverseEvidence = nil
        }
        do {
            try onSave(updated, reverseImageChange)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func editedIdentification() -> StampIdentification {
        var updated = original
        updated.manualHingeCondition = manualHingeCondition.trimmingCharacters(in: .whitespacesAndNewlines)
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

private enum StampTerms {
    struct ReverseTerm {
        let value: String
        let condition: String
        let used: Bool?
        let code: String

        init(_ code: String, _ value: String, condition: String? = nil, used: Bool? = nil) {
            self.code = code
            self.value = value
            self.condition = condition ?? value
            self.used = used
        }

        var mintPrefix: String {
            switch code {
            case "NH", "LH", "H": return "M" + code
            default: return String(localized: "Mint \(code)")
            }
        }
    }

    static let neverHinged = ReverseTerm("NH", String(localized: "Never Hinged (NH)"),
                                        condition: String(localized: "Mint Never Hinged (MNH)"), used: false)
    static let hingeChoices = [
        ReverseTerm("VLH", String(localized: "Very Lightly Hinged (VLH)"), used: false),
        ReverseTerm("LH", String(localized: "Lightly Hinged (LH)"), condition: String(localized: "Mint Lightly Hinged (MLH)"), used: false),
        ReverseTerm("H", String(localized: "Hinged (H)"), condition: String(localized: "Mint Hinged (MH)"), used: false),
        ReverseTerm("HR", String(localized: "Hinge Remnant (HR)")),
        ReverseTerm("HH", String(localized: "Heavily Hinged (HH)"), condition: String(localized: "Mint Heavily Hinged (HH)"), used: false)
    ]
    static let gumChoices = [
        ReverseTerm("OG", String(localized: "Original Gum (OG)")),
        ReverseTerm("DG", String(localized: "Disturbed Gum (DG)")),
        ReverseTerm("POG", String(localized: "Part Original Gum (POG)")),
        ReverseTerm("NG", String(localized: "No Gum (NG)"), condition: String(localized: "Mint No Gum (NG)"), used: false),
        ReverseTerm("NGAI", String(localized: "No Gum as Issued (NGAI)"), used: false),
        ReverseTerm("RG", String(localized: "Regummed (RG)"), condition: String(localized: "Mint Regummed (RG)"), used: false)
    ]

    static let hinging = [neverHinged.value] + hingeChoices.map(\.value) + [
        String(localized: "Partially Hinged"),
        String(localized: "Hinge Mark"),
        String(localized: "Hinge Thin")
    ]

    static let gumCondition = gumChoices.map(\.value) + [
        String(localized: "Full Original Gum"),
        String(localized: "Glazed Gum"),
        String(localized: "Toned Gum"),
        String(localized: "Gum Crease"),
        String(localized: "Gum Skip"),
        String(localized: "Gum Stain"),
        String(localized: "Paper Adherence")
    ]

    // Keep earlier saved labels, common abbreviations and photo findings in
    // the same groups as the current menu choices. Leave free-form notes alone.
    private static let neverHingedNames = Set([
        neverHinged.value, HingeCondition.neverHinged.localizedTitle, "MNH", "NH"
    ].map { $0.lowercased() })
    private static let intactGumNames = Set([
        String(localized: "Original Gum (OG)"), String(localized: "Full Original Gum"), "OG"
    ].map { $0.lowercased() })

    private static let hingeNames = Set((hinging + [
        "VLH", "MLH", "LH", "MH", "H", "HH", "HR", HingeCondition.lightlyHinged.localizedTitle,
        HingeCondition.hinged.localizedTitle, HingeCondition.heavilyHinged.localizedTitle,
        HingeCondition.hingeRemnant.localizedTitle
    ]).map { $0.lowercased() }).union(neverHingedNames)

    private static let gumNames = Set((gumCondition + [
        "OG", "DG", "DOG", "POG", "NG", "NGAI", "RG",
        String(localized: "Partial Original Gum (POG)"), String(localized: "Disturbed Original Gum (DOG)"),
        HingeCondition.partialGum.localizedTitle, HingeCondition.disturbedGum.localizedTitle,
        HingeCondition.noGum.localizedTitle
    ]).map { $0.lowercased() })

    static func setting(_ value: String, in current: String, assessment: HingeCondition?, toggle: Bool = false) -> String {
        var parts = current.components(separatedBy: ", ").filter { !$0.isEmpty }
        if toggle && parts.contains(value) {
            return parts.filter { $0 != value }.joined(separator: ", ")
        }
        if parts.isEmpty, let assessment, assessment != .unclear {
            parts = [assessment.localizedTitle]
        }

        let isHinge = hinging.contains(value)
        let isIntactGum = intactGumNames.contains(value.lowercased())
        // MNH requires intact original gum. OG alone says nothing about hinging.
        parts.removeAll { part in
            let key = part.lowercased()
            if isHinge {
                return hingeNames.contains(key) ||
                    (value == neverHinged.value && gumNames.contains(key) && !intactGumNames.contains(key))
            }
            return gumNames.contains(key) || (!isIntactGum && neverHingedNames.contains(key))
        }
        if isHinge { parts.insert(value, at: 0) } else { parts.append(value) }
        return parts.joined(separator: ", ")
    }

    static let gumType = [
        String(localized: "Water-Activated"),
        String(localized: "Self-Adhesive"),
        String(localized: "Gum Arabic"),
        String(localized: "Dextrin"),
        String(localized: "PVA"),
        String(localized: "Synthetic Gum"),
        String(localized: "Ridged Gum"),
        String(localized: "No Gum as Issued (NGAI)")
    ]

    struct Grade {
        let mint: String
        let used: String
        let centering: String
        let code: String
        var mintTitle: String { String(localized: "Mint \(mint)") }
        var usedTitle: String { String(localized: "Used \(used)") }
        var usedSummary: String { String(localized: "Used \(code)") }

        init(_ name: String, used: String? = nil, centering: String? = nil, code: String? = nil) {
            self.mint = name
            self.used = used ?? name
            self.centering = centering ?? name
            self.code = code ?? name
        }
    }

    static let grades = [
        Grade(String(localized: "Superb"), code: "Sup"),
        Grade("XF", used: String(localized: "Extremely Fine"), centering: String(localized: "Extremely Fine (XF)")),
        Grade("VF–XF", centering: String(localized: "Very Fine to Extremely Fine (VF–XF)")),
        Grade("VF", used: String(localized: "Very Fine"), centering: String(localized: "Very Fine (VF)")),
        Grade("F–VF", centering: String(localized: "Fine to Very Fine (F–VF)")),
        Grade(String(localized: "Fine"), centering: String(localized: "Fine (F)"), code: "F"),
        Grade("VG–F", centering: String(localized: "Very Good to Fine (VG–F)")),
        Grade(String(localized: "Very Good"), centering: String(localized: "Very Good (VG)"), code: "VG"),
        Grade(String(localized: "Good"), code: "G"),
        Grade(String(localized: "Fair")),
        Grade(String(localized: "Poor"))
    ]

    private static let centeringGrades = [Grade(String(localized: "Gem"), code: "Gem")] + grades + [
        Grade(String(localized: "Average (Avg)"), code: "Avg")
    ]

    static let centering = centeringGrades.map(\.centering) + [
        String(localized: "Centered"),
        String(localized: "Off Center"),
        String(localized: "Wide Margins"),
        String(localized: "Jumbo Margins"),
        String(localized: "Four Margins"),
        String(localized: "Cut Into Design")
    ]

    enum GradingField { case usage, hingeAndGum, centering }

    private static func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "–", with: "-")
    }

    // Recognize complete presets and our own summaries, never a substring of a collector's notes.
    private static let mintConditions: [String: (prefix: String, grade: String?)] = {
        var known: [String: (String, String?)] = [:]
        let mint = String(localized: "Mint")
        let unused = String(localized: "Unused")
        let terms = [neverHinged] + hingeChoices + gumChoices
        for prefix in [mint, unused] + terms.map(\.mintPrefix) {
            known[key(prefix)] = (prefix, nil)
            for grade in centeringGrades {
                known[key("\(prefix) \(grade.code)")] = (prefix, grade.code)
            }
        }
        known["mint"] = (mint, nil)
        known["unused"] = (unused, nil)
        for grade in grades {
            known[key(grade.mintTitle)] = (mint, grade.code)
            known[key("Mint \(grade.code)")] = (mint, grade.code)
            known[key("Mint \(grade.used)")] = (mint, grade.code)
        }
        // A standalone observation such as "No Gum as Issued" doesn't establish usage.
        for term in terms where term.used == false && term.condition != term.value {
            known[key(term.condition)] = (term.mintPrefix, nil)
        }
        known["mint never hinged"] = ("MNH", nil)
        known["mint lightly hinged"] = ("MLH", nil)
        known["mint hinged"] = ("MH", nil)
        return known
    }()

    // Include imported grades such as Used-F-VF, but preserve free-form descriptions.
    private static let usedConditions: Set<String> = {
        var known: Set<String> = ["", "used", key(String(localized: "Used"))]
        for grade in centeringGrades {
            known.formUnion([grade.usedTitle, grade.usedSummary, "Used \(grade.code)", "Used-\(grade.code)",
                             grade.centering, grade.used, grade.code].map(key))
        }
        return known
    }()

    static func conditionSummary(for condition: String, isUsed: Bool, cancelType: String,
                                 hingeAndGum: String, centering: String, changing field: GradingField) -> String? {
        let center = key(centering)
        let grade = centeringGrades.first { [key($0.centering), key($0.code), key($0.used)].contains(center) }
        if isUsed {
            // Selecting a cancellation explicitly changes usage, even from a Mint grade.
            guard field == .usage || (field == .centering && usedConditions.contains(key(condition))) else { return nil }
            return grade?.usedSummary ?? String(localized: "Used")
        }

        // Keep the cancellation safeguard when editing only the grading details.
        guard let current = mintConditions[key(condition)],
              field == .usage || ["", "none", "n/a", "no cancellation", "aucune", "sans oblitération"].contains(key(cancelType))
        else { return nil }

        let parts = Set(hingeAndGum.components(separatedBy: ",").map(key))
        let hinge = ([neverHinged] + hingeChoices).first { parts.contains(key($0.value)) || parts.contains(key($0.code)) }
        let gum = gumChoices.first { parts.contains(key($0.value)) || parts.contains(key($0.code)) }

        // Records from identification may only have a summary. Keep its untouched component.
        var prefix = String(localized: "Mint")
        if field == .centering && hingeAndGum.isEmpty {
            prefix = current.prefix
        } else if let gum, gum.code != "OG" {
            prefix = gum.mintPrefix
        } else if let hinge {
            prefix = hinge.mintPrefix
        } else if !parts.isDisjoint(with: neverHingedNames) {
            prefix = neverHinged.mintPrefix
        } else if let gum {
            prefix = gum.mintPrefix
        }
        let code = field == .hingeAndGum && centering.isEmpty ? current.grade : grade?.code
        return [prefix, code].compactMap { $0 }.joined(separator: " ")
    }

    static let faults = [
        String(localized: "Thin Spot"),
        String(localized: "Crease"),
        String(localized: "Light Crease"),
        String(localized: "Tear"),
        String(localized: "Pinhole"),
        String(localized: "Short Perforation"),
        String(localized: "Pulled Perforation"),
        String(localized: "Straight Edge (SE)"),
        String(localized: "Scuff"),
        String(localized: "Stain"),
        String(localized: "Toning"),
        String(localized: "Foxing"),
        String(localized: "Fading"),
        String(localized: "Heavy Cancel"),
        String(localized: "Repaired"),
        String(localized: "Reperforated")
    ]

    static let cancelType = [
        String(localized: "Circular Date Stamp (CDS)"),
        String(localized: "Handstamp"),
        String(localized: "Machine Cancel"),
        String(localized: "Slogan Cancel"),
        String(localized: "Fancy Cancel"),
        String(localized: "Grid Cancel"),
        String(localized: "Barred Cancel"),
        String(localized: "Duplex Cancel"),
        String(localized: "Bullseye (SON)"),
        String(localized: "Cork Cancel"),
        String(localized: "Pen Cancel"),
        String(localized: "Precancel"),
        String(localized: "Cancelled to Order (CTO)"),
        String(localized: "Fiscal Cancel"),
        String(localized: "Light Cancel"),
        String(localized: "Heavy Cancel")
    ]
}

private struct StampYearPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding private var year: String
    @State private var selection: String

    private static let years: [String] = {
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: Date())
        return (1840...currentYear).reversed().map { String($0) }
    }()

    init(year: Binding<String>) {
        _year = year
        _selection = State(initialValue: year.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack {
                    TextField("Year", text: $selection)
                        .font(.title2.monospacedDigit())
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    Button("Clear") { selection = "" }
                        .disabled(selection.isEmpty)
                }
                Picker("Year", selection: $selection) {
                    Text("Not Set").tag("")
                    // Keep ranges and approximate dates intact until a new year is chosen.
                    if !selection.isEmpty && !Self.years.contains(selection) {
                        Text(verbatim: selection).tag(selection)
                    }
                    ForEach(Self.years, id: \.self) { value in
                        Text(verbatim: value).font(.title2.monospacedDigit())
                    }
                }
                .pickerStyle(.wheel)
            }
            .padding(.horizontal, 20)
            .navigationTitle("Year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        year = selection.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                    }
                }
            }
        }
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
