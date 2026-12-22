import SafariServices
import SwiftUI

struct SavedListView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var batchExitTab: AppTab?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var filterTextHeight: CGFloat = 30
    @State private var searchText = ""
    @State private var grouping: StampGrouping = .country
    @State private var selectedCountry: String?
    @State private var selectedCategoryCountry: String?
    @State private var selectedStampCategory: String?
    @State private var selectedTopic: String?
    @State private var isSelecting = false
    @State private var selectedRecordIDs: Set<Int> = []
    @State private var isShowingDeleteConfirmation = false
    @State private var multiSharePayload: BrowseSelection?
    @State private var cropSelection: BrowseSelection?
    @State private var isShowingAbout = false
    @State private var isShowingSettings = false
    @State private var isShowingStampSeparator = false
    @State private var isShowingWorldMap = false
    @State private var pendingSeparatorBatch: [UIImage]?
    @State private var isShowingPaywall = false
    @State private var isShowingNewCollectionPrompt = false
    @State private var isShowingDeleteCollectionList = false
    @State private var collectionPendingDeletion: StampCollection?
    @State private var newCollectionName = ""
    @State private var selectedRecordID: StampRecord.ID?
    @State private var navigation = StampSplitNavigation()
    @State private var lastHandledBrowseTopicRequestID: UUID?
    @State private var lastHandledBrowseCountryRequestID: UUID?
    @State private var errorMessage: String?

    private var filteredRecords: [StampRecord] {
        let selectedFilterRecords = recordsMatchingSelectedFilter
        guard !searchText.isEmpty else { return selectedFilterRecords }
        return selectedFilterRecords.filter { record in
            let stamp = record.identification
            return [
                stamp.country,
                stamp.displayCountry,
                stamp.category,
                stamp.stampCategory,
                stamp.designSubject,
                stamp.localizedValue(for: "design_subject", fallback: stamp.designSubject),
                stamp.textOnStamp,
                stamp.topic1,
                stamp.topic2,
                stamp.topic3,
                stamp.localizedTopics.joined(separator: " "),
                stamp.shortDesc,
                stamp.displayTitle,
                stamp.interestingFacts,
                stamp.localizedValue(for: "interesting_facts", fallback: stamp.interestingFacts),
                stamp.personalNotes,
                stamp.denomination,
                stamp.year
            ].joined(separator: " ").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var recordsMatchingSelectedFilter: [StampRecord] {
        switch grouping {
        case .country:
            guard let selectedCountry else { return appState.savedStamps }
            return appState.savedStamps.filter { record in
                record.identification.country == selectedCountry
            }
        case .topic:
            guard let selectedTopic else { return appState.savedStamps }
            return appState.savedStamps.filter { record in
                record.identification.topics.contains(selectedTopic)
            }
        case .countryAndCategory:
            guard let selectedCategoryCountry, let selectedStampCategory else { return appState.savedStamps }
            return appState.savedStamps.filter { record in
                record.identification.country == selectedCategoryCountry && record.identification.stampCategory == selectedStampCategory
            }
        }
    }

    private var assignedCountriesWithCounts: [(country: String, count: Int)] {
        let dictionary = Dictionary(grouping: appState.savedStamps.compactMap { record -> String? in
            let country = record.identification.country.trimmingCharacters(in: .whitespacesAndNewlines)
            return country.isEmpty ? nil : country
        }) { country in
            country
        }

        return dictionary.keys.sorted().map { country in
            (country: country, count: dictionary[country]?.count ?? 0)
        }
    }

    private var assignedTopicsWithCounts: [(topic: String, count: Int)] {
        let topics = appState.savedStamps.flatMap { record in
            Set(record.identification.topics.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        }
        let dictionary = Dictionary(grouping: topics) { $0 }

        return dictionary.keys.sorted().map { topic in
            (topic: topic, count: dictionary[topic]?.count ?? 0)
        }
    }

    private var assignedStampCategoriesByCountry: [(country: String, categories: [(category: String, count: Int)])] {
        let pairs = appState.savedStamps.compactMap { record -> (country: String, category: String)? in
            let country = record.identification.country.trimmingCharacters(in: .whitespacesAndNewlines)
            let category = record.identification.stampCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !country.isEmpty, !category.isEmpty else { return nil }
            return (country, category)
        }

        let grouped = Dictionary(grouping: pairs, by: \.country)
        return grouped.keys.sorted().map { country in
            let categoriesForCountry = grouped[country]?.map(\.category) ?? []
            let categoryCounts = Dictionary(grouping: categoriesForCountry) { $0 }
            let categories = categoryCounts.keys.sorted().map { category in
                (category: category, count: categoryCounts[category]?.count ?? 0)
            }
            return (country: country, categories: categories)
        }
        .filter { !$0.categories.isEmpty }
    }

    private var groupedRecords: [(String, [StampRecord])] {
        if grouping == .country, let selectedCountry {
            return [(selectedCountry, filteredRecords)]
        }

        if grouping == .topic {
            guard let selectedTopic else { return [] }
            return [(selectedTopic, filteredRecords)]
        }

        if grouping == .countryAndCategory, let selectedCategoryCountry, let selectedStampCategory {
            return [("\(selectedCategoryCountry) - \(selectedStampCategory)", filteredRecords)]
        }

        let dictionary = Dictionary(grouping: filteredRecords) { record in
            switch grouping {
            case .country:
                return record.identification.country.isEmpty ? "Unknown Country" : record.identification.country
            case .countryAndCategory:
                let country = record.identification.country.isEmpty ? "Unknown Country" : record.identification.country
                let category = record.identification.canonicalDisplayCategory.isEmpty ? "Uncategorized" : record.identification.canonicalDisplayCategory
                return "\(country) - \(category)"
            case .topic:
                return selectedTopic ?? "Topic"
            }
        }
        return dictionary.keys.sorted().map { ($0, dictionary[$0] ?? []) }
    }

    private var usesSidebarLayout: Bool { horizontalSizeClass == .regular }
    private var scrollsHeader: Bool { verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize }

    private func detailRecordIDs(in groups: [(String, [StampRecord])]) -> [StampRecord.ID] {
        if let batchIDs = appState.batchNavigationIDs {
            return appState.availableBatchIDs(batchIDs)
        }
        let browseIDs = groups.flatMap { $0.1.map(\.id) }
        return browseIDs.isEmpty ? appState.savedStamps.map(\.id) : browseIDs
    }

    var body: some View {
        let groups = groupedRecords
        NavigationSplitView(columnVisibility: $navigation.visibility, preferredCompactColumn: $navigation.compactColumn) {
            stampList(groups)
                // Leave the maximum flexible so the system can align the divider with the fold.
                .navigationSplitViewColumnWidth(min: 254, ideal: 305, max: .infinity)
        } detail: {
            if let selectedRecordID,
               let record = appState.savedStamps.first(where: { $0.id == selectedRecordID }) {
                StampDetailView(
                    record: record,
                    parentRecordIDs: detailRecordIDs(in: groups),
                    onSelectRecord: showRecord,
                    onCloseDetail: closeDetail
                )
                .id(record.id)
                .stampDetailNavigation(
                    $navigation, compact: !usesSidebarLayout,
                    title: appState.isBrowsingBatchStamp ? "Bulk Stamp ID" : "Browse",
                    backAction: appState.isBrowsingBatchStamp ? returnToBatch : nil
                )
            } else {
                ContentUnavailableView("Select a Stamp", systemImage: "rectangle.stack")
            }
        }
        .stampSplitNavigation($navigation)
        .onAppear {
            appState.refreshSavedStamps()
            handleSavedStampNavigationRequest()
            handleBrowseTopicSelectionRequest(appState.browseTopicSelectionRequest)
            handleBrowseCountrySelectionRequest(appState.browseCountrySelectionRequest)
        }
        .onChange(of: appState.savedStampNavigationRequestID) {
            handleSavedStampNavigationRequest()
        }
        .onChange(of: batchExitTab) { _, tab in
            guard let tab else { return }
            batchExitTab = nil
            leaveBatchDetail(for: tab)
        }
        .onChange(of: appState.browseTopicSelectionRequest) { _, request in
            handleBrowseTopicSelectionRequest(request)
        }
        .onChange(of: appState.browseCountrySelectionRequest) { _, request in
            handleBrowseCountrySelectionRequest(request)
        }
        .onChange(of: appState.savedStamps) { _, savedStamps in
            if isSelecting { selectedRecordIDs.formIntersection(savedStamps.map(\.id)) }
            if let selectedRecordID, !savedStamps.contains(where: { $0.id == selectedRecordID }) {
                handleRemovedRecord(selectedRecordID)
            }
            handleSavedStampNavigationRequest()
        }
    }

    private func stampList(_ groups: [(String, [StampRecord])]) -> some View {
        // Use the same filtered groups as the list, including rows below the viewport.
        let matchingIDs = Set(groups.lazy.flatMap(\.1).map(\.id))
        return ScrollViewReader { proxy in
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !scrollsHeader { browseHeader(matchingIDs: matchingIDs) }
                    ScrollView {
                        if scrollsHeader { browseHeader(matchingIDs: matchingIDs) }
                        if groups.isEmpty {
                            emptyState
                        } else {
                            recordGroups(groups)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: selectedRecordID) { _, id in
                        if usesSidebarLayout, let id { proxy.scrollTo(id) }
                    }
                    .onChange(of: horizontalSizeClass, initial: true) { _, _ in
                        if let selectedRecordID { proxy.scrollTo(selectedRecordID) }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog(
                "Delete selected stamps?",
                isPresented: $isShowingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete \(selectedRecordIDs.count) Stamp\(selectedRecordIDs.count == 1 ? "" : "s")", role: .destructive) {
                    deleteSelectedRecords()
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Delete Collection",
                isPresented: $isShowingDeleteCollectionList,
                titleVisibility: .visible
            ) {
                ForEach(appState.stampCollections) { collection in
                    Button(collection.name, role: .destructive) {
                        collectionPendingDeletion = collection
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Choose the collection to delete.")
            }
            .alert(
                "Delete Collection?",
                isPresented: Binding(
                    get: { collectionPendingDeletion != nil },
                    set: { if !$0 { collectionPendingDeletion = nil } }
                )
            ) {
                Button("Delete Collection", role: .destructive) {
                    deletePendingCollection()
                }
                Button("Cancel", role: .cancel) {
                    collectionPendingDeletion = nil
                }
            } message: {
                Text(deleteCollectionWarningMessage)
            }
            .alert("Delete Failed", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .alert("New Collection", isPresented: $isShowingNewCollectionPrompt) {
                TextField("Collection Name", text: $newCollectionName)
                Button("OK") {
                    createCollection()
                }
                .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel", role: .cancel) {
                    newCollectionName = ""
                }
            } message: {
                Text("Create a collection for saved stamps.")
            }
            .sheet(isPresented: $isShowingAbout) {
                AboutView()
            }
            .sheet(item: $multiSharePayload) { payload in
                StampInfographicView(records: payload.records)
            }
            .sheet(item: $cropSelection) { selection in
                BatchStampCropView(records: selection.records, collectionID: selection.collectionID,
                                   onSaved: endSelecting)
            }
            .sheet(isPresented: $isShowingStampSeparator, onDismiss: startSeparatorBatch) {
                NavigationStack {
                    StampSeparatorView { images in
                        pendingSeparatorBatch = images
                        isShowingStampSeparator = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { isShowingStampSeparator = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                SettingsView {
                    presentPaywallFromSettings()
                }
                .environmentObject(appState)
            }
            .fullScreenCover(isPresented: $isShowingWorldMap) {
                NavigationStack {
                    WorldMapView(
                        records: appState.savedStamps,
                        showsDoneButton: true
                    ) { country in
                        isShowingWorldMap = false
                        appState.showBrowseCountry(country)
                    }
                }
            }
            .subscriptionPaywall(isPresented: $isShowingPaywall)
        }
    }

    private func browseHeader(matchingIDs: Set<StampRecord.ID>) -> some View {
        VStack(spacing: 12) {
            topBar(matchingIDs: matchingIDs)
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.white.opacity(0.65))
                TextField(
                    "Search stamps",
                    text: $searchText,
                    prompt: Text("Search stamps").foregroundStyle(.white.opacity(0.65))
                )
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)

                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .font(.body)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(Color.stampPanel, in: Capsule())
            .padding(.horizontal, sidebarPadding)

            groupingControl
        }
    }

    private func recordGroups(_ groups: [(String, [StampRecord])]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(groups, id: \.0) { title, records in
                VStack(alignment: .leading, spacing: 8) {
                    groupHeader(title, records: records)
                        .padding(.horizontal, 6)

                    VStack(spacing: 0) {
                        ForEach(records) { record in
                            recordRow(record)
                                .id(record.id)
                            if record.id != records.last?.id {
                                Divider()
                                    .background(.white.opacity(0.18))
                                    .padding(.leading, usesSidebarLayout ? 80 : 116)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .background(Color.stampPanel)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .padding(.horizontal, sidebarPadding)
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private func groupHeader(_ title: String, records: [StampRecord]) -> some View {
        let name = groupHeaderTitle(title)
        let heading = Text(name)
            .font(.headline)
            .foregroundStyle(.white.opacity(0.8))
            .accessibilityAddTraits(.isHeader)

        if grouping == .country, !records.isEmpty {
            let action = countryIsSelected(records) ? String(localized: "Deselect All") : String(localized: "Select All")
            let button = Button {
                toggleCountrySelection(records)
            } label: {
                Text(action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.stampTeal)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(action), \(name)")

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heading.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    button.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    button
                }
            }
        } else {
            heading
        }
    }

    private var sidebarPadding: CGFloat { usesSidebarLayout ? 12 : 20 }

    private func startSeparatorBatch() {
        guard let images = pendingSeparatorBatch else { return }
        pendingSeparatorBatch = nil
        guard appState.hasActiveSubscription else {
            isShowingPaywall = true
            return
        }
        appState.showBulkIdentification(images: images, identifyAll: true)
    }

    private var groupingControl: some View {
        HStack(spacing: 0) {
            Menu {
                if assignedCountriesWithCounts.isEmpty {
                    Text("No countries")
                } else {
                    Button {
                        grouping = .country
                        selectedCountry = nil
                        selectedCategoryCountry = nil
                        selectedStampCategory = nil
                        selectedTopic = nil
                    } label: {
                        let title = "All Countries (\(appState.savedStamps.count))"
                        if grouping == .country && selectedCountry == nil {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }

                    Divider()

                    ForEach(assignedCountriesWithCounts, id: \.country) { item in
                        Button {
                            grouping = .country
                            selectedCountry = item.country
                            selectedCategoryCountry = nil
                            selectedStampCategory = nil
                            selectedTopic = nil
                        } label: {
                            let title = "\(countryDisplayName(item.country)) (\(item.count))"
                            if selectedCountry == item.country {
                                Label(title, systemImage: "checkmark")
                            } else {
                                Text(title)
                            }
                        }
                    }
                }
            } label: {
                filterLabel(
                    selectedCountry.map(countryDisplayName) ?? String(localized: "Country"),
                    isSelected: grouping == .country,
                    showsSelection: selectedCountry != nil
                )
            }
            .disabled(assignedCountriesWithCounts.isEmpty)

            Menu {
                if assignedStampCategoriesByCountry.isEmpty {
                    Text("No categories")
                } else {
                    ForEach(assignedStampCategoriesByCountry, id: \.country) { group in
                        Section(countryDisplayName(group.country)) {
                            ForEach(group.categories, id: \.category) { item in
                                Button {
                                    grouping = .countryAndCategory
                                    selectedCountry = nil
                                    selectedCategoryCountry = group.country
                                    selectedStampCategory = item.category
                                    selectedTopic = nil
                                } label: {
                                    let title = "  \(categoryDisplayName(item.category, country: group.country)) (\(item.count))"
                                    if selectedCategoryCountry == group.country && selectedStampCategory == item.category {
                                        Label(title, systemImage: "checkmark")
                                    } else {
                                        Text(title)
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                filterLabel(
                    String(localized: "Category"),
                    isSelected: grouping == .countryAndCategory
                )
            }
            .disabled(assignedStampCategoriesByCountry.isEmpty)

            Menu {
                if assignedTopicsWithCounts.isEmpty {
                    Text("No topics")
                } else {
                    ForEach(assignedTopicsWithCounts, id: \.topic) { item in
                        let title = "\(localizedTopicName(item.topic)) (\(item.count))"
                        // A menu's system image can appear on the trailing edge. Keep the
                        // topic graphic with the name and reserve that image for selection.
                        let displayTitle = "\(TopicIcon.symbol(for: item.topic))\u{00A0}\(title)"
                        Button {
                            grouping = .topic
                            selectedCountry = nil
                            selectedCategoryCountry = nil
                            selectedStampCategory = nil
                            selectedTopic = item.topic
                        } label: {
                            if selectedTopic == item.topic {
                                Label(displayTitle, systemImage: "checkmark")
                            } else {
                                Text(displayTitle)
                            }
                        }
                        .accessibilityLabel(Text(title))
                        .accessibilityAddTraits(selectedTopic == item.topic ? .isSelected : [])
                    }
                }
            } label: {
                filterLabel(
                    selectedTopic.map(localizedTopicName) ?? String(localized: "Topic"),
                    isSelected: grouping == .topic,
                    showsSelection: selectedTopic != nil
                )
            }
            .disabled(assignedTopicsWithCounts.isEmpty)
        }
        .foregroundStyle(.white)
        .padding(3)
        .background(Color.stampPanel)
        .clipShape(Capsule())
        .padding(.horizontal, sidebarPadding)
    }

    private func groupingButton(_ title: String, grouping targetGrouping: StampGrouping) -> some View {
        Button {
            grouping = targetGrouping
            selectedCountry = nil
            selectedTopic = nil
        } label: {
            filterLabel(
                title,
                isSelected: grouping == targetGrouping
            )
        }
        .buttonStyle(.plain)
    }

    private func filterLabel(_ title: String, isSelected: Bool, showsSelection: Bool = false) -> some View {
        Text(title)
            .font(.headline)
            .lineLimit(showsSelection ? 2 : 1)
            .minimumScaleFactor(showsSelection ? 0.55 : 0.75)
            .allowsTightening(showsSelection)
            .multilineTextAlignment(.center)
            .padding(.horizontal, showsSelection ? 6 : 0)
            .frame(maxWidth: .infinity)
            .frame(height: showsSelection ? filterTextHeight : nil)
            .padding(.vertical, showsSelection ? 5 : 10)
            .background(isSelected ? Color.white.opacity(0.35) : Color.clear)
            .clipShape(Capsule())
    }

    private func groupHeaderTitle(_ title: String) -> String {
        switch grouping {
        case .country:
            return countryDisplayName(title)
        case .topic:
            return localizedTopicName(title)
        case .countryAndCategory:
            let parts = title.components(separatedBy: " - ")
            guard parts.count == 2 else { return title }
            return "\(countryDisplayName(parts[0])) - \(categoryDisplayName(parts[1], country: parts[0]))"
        }
    }

    private func countryDisplayName(_ country: String) -> String {
        let recordName = appState.savedStamps.first(where: { $0.identification.country == country })?.identification.displayCountry
        guard let regionCode = regionCode(for: country) else { return recordName ?? country }
        let localizedName = Locale.autoupdatingCurrent.localizedString(forRegionCode: regionCode) ?? recordName ?? country
        guard let flag = flagEmoji(forRegionCode: regionCode) else { return localizedName }
        return "\(flag) \(localizedName)"
    }

    private func regionCode(for country: String) -> String? {
        let normalizedCountry = normalizedCountryName(country)
        guard normalizedCountry != normalizedCountryName("Unknown Country") else { return nil }

        if let overrideCode = countryCodeOverrides[normalizedCountry] {
            return overrideCode
        }

        for regionCode in Locale.Region.isoRegions.map(\.identifier) {
            let localeName = Locale(identifier: "en_US").localizedString(forRegionCode: regionCode) ?? ""
            if normalizedCountryName(localeName) == normalizedCountry {
                return regionCode
            }
        }

        return nil
    }

    private func categoryDisplayName(_ category: String, country: String) -> String {
        appState.savedStamps.first {
            $0.identification.country == country && $0.identification.canonicalDisplayCategory == category
        }?.identification.displayCategory ?? category
    }

    private func flagEmoji(forRegionCode regionCode: String) -> String? {
        let uppercasedCode = regionCode.uppercased()
        guard uppercasedCode.count == 2 else { return nil }

        let scalars = uppercasedCode.unicodeScalars.compactMap { scalar -> UnicodeScalar? in
            guard scalar.value >= 65, scalar.value <= 90 else { return nil }
            return UnicodeScalar(127397 + Int(scalar.value))
        }

        guard scalars.count == 2 else { return nil }
        return String(String.UnicodeScalarView(scalars))
    }

    private func normalizedCountryName(_ country: String) -> String {
        country
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: "and")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private var countryCodeOverrides: [String: String] {
        [
            normalizedCountryName("Great Britain"): "GB",
            normalizedCountryName("United Kingdom"): "GB",
            normalizedCountryName("England"): "GB",
            normalizedCountryName("Scotland"): "GB",
            normalizedCountryName("Wales"): "GB",
            normalizedCountryName("United States"): "US",
            normalizedCountryName("United States of America"): "US",
            normalizedCountryName("USA"): "US",
            normalizedCountryName("U.S.A."): "US",
            normalizedCountryName("Vatican City"): "VA",
            normalizedCountryName("Vatican"): "VA",
            normalizedCountryName("Russia"): "RU",
            normalizedCountryName("South Korea"): "KR",
            normalizedCountryName("North Korea"): "KP",
            normalizedCountryName("Czech Republic"): "CZ",
            normalizedCountryName("Czechia"): "CZ",
            normalizedCountryName("Iran"): "IR",
            normalizedCountryName("Syria"): "SY",
            normalizedCountryName("Vietnam"): "VN",
            normalizedCountryName("Laos"): "LA",
            normalizedCountryName("Moldova"): "MD",
            normalizedCountryName("Tanzania"): "TZ",
            normalizedCountryName("Venezuela"): "VE",
            normalizedCountryName("Bolivia"): "BO",
            normalizedCountryName("Brunei"): "BN"
        ]
    }

    private func recordRow(_ record: StampRecord) -> some View {
        Group {
            if isSelecting {
                Button {
                    toggleSelection(for: record)
                } label: {
                    SavedStampRow(
                        record: record,
                        isSelecting: true,
                        isSelected: selectedRecordIDs.contains(record.id),
                        isSidebar: usesSidebarLayout
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedRecordIDs.contains(record.id) ? .isSelected : [])
            } else {
                Button {
                    appState.batchNavigationIDs = nil
                    showRecord(record.id)
                } label: {
                    SavedStampRow(
                        record: record,
                        isSidebar: usesSidebarLayout,
                        isCurrentStamp: usesSidebarLayout && record.id == selectedRecordID
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(
                    usesSidebarLayout && record.id == selectedRecordID ? .isSelected : []
                )
            }
        }
    }

    private func toggleSelection(for record: StampRecord) {
        if selectedRecordIDs.contains(record.id) {
            selectedRecordIDs.remove(record.id)
        } else {
            selectedRecordIDs.insert(record.id)
        }
    }

    private func countryIsSelected(_ records: [StampRecord]) -> Bool {
        isSelecting && !records.isEmpty && records.allSatisfy { selectedRecordIDs.contains($0.id) }
    }

    // A country heading changes only that section, including any offscreen matches.
    private func toggleCountrySelection(_ records: [StampRecord]) {
        guard !records.isEmpty else { return }
        let ids = records.lazy.map(\.id)
        if !isSelecting {
            beginSelecting(Set(ids))
        } else if countryIsSelected(records) {
            selectedRecordIDs.subtract(ids)
        } else {
            selectedRecordIDs.formUnion(ids)
        }
    }

    private func beginSelecting(_ ids: Set<StampRecord.ID> = []) {
        isSelecting = true
        // The toolbar's Select All starts a fresh selection for the current filters.
        selectedRecordIDs = ids
    }

    private func endSelecting() {
        isSelecting = false
        selectedRecordIDs.removeAll()
    }

    private func confirmDeleteSelectedRecords() {
        guard !selectedRecordIDs.isEmpty else { return }
        isShowingDeleteConfirmation = true
    }

    private var browseSelection: BrowseSelection? {
        // Preserve the checkmarks that are currently hidden by a search or filter.
        let records = InfographicStamp.selection(selectedRecordIDs, displayed: groupedRecords.flatMap(\.1),
                                                 all: appState.savedStamps)
        guard !records.isEmpty else { return nil }
        return BrowseSelection(records: records, collectionID: appState.selectedCollectionID)
    }

    private struct BrowseSelection: Identifiable {
        let id = UUID()
        let records: [StampRecord]
        let collectionID: Int?
    }

    private func deleteSelectedRecords() {
        let records = appState.savedStamps.filter { selectedRecordIDs.contains($0.id) }

        do {
            try appState.delete(records: records)
            endSelecting()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func showNewCollectionPrompt() {
        newCollectionName = ""
        isShowingNewCollectionPrompt = true
    }

    private func showDeleteCollectionList() {
        guard appState.hasMultipleStampCollections else { return }
        isShowingDeleteCollectionList = true
    }

    private func createCollection() {
        do {
            try appState.createStampCollection(named: newCollectionName)
            resetBrowseFilters()
            newCollectionName = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func presentPaywallFromSettings() {
        isShowingSettings = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            isShowingPaywall = true
        }
    }

    private func selectCollection(_ collection: StampCollection) {
        appState.selectCollection(collection)
        resetBrowseFilters()
        closeDetail()
        endSelecting()
    }

    private var deleteCollectionWarningMessage: String {
        guard let collectionPendingDeletion else {
            return "Deleting this collection will also delete all stamps within the collection."
        }

        return "Deleting \"\(collectionPendingDeletion.name)\" will also delete all stamps within the collection."
    }

    private func deletePendingCollection() {
        guard let collectionPendingDeletion else { return }

        do {
            try appState.deleteStampCollection(collectionPendingDeletion)
            self.collectionPendingDeletion = nil
            closeDetail()
            resetBrowseFilters()
            endSelecting()
        } catch {
            self.collectionPendingDeletion = nil
            errorMessage = error.localizedDescription
        }
    }

    private func resetBrowseFilters() {
        searchText = ""
        grouping = .country
        selectedCountry = nil
        selectedCategoryCountry = nil
        selectedStampCategory = nil
        selectedTopic = nil
    }

    private func handleSavedStampNavigationRequest() {
        guard let requestID = appState.savedStampNavigationRequestID,
              appState.savedStamps.contains(where: { $0.id == requestID }) else { return }

        // Consume the request so the same stamp can be opened again after Back.
        appState.savedStampNavigationRequestID = nil
        resetBrowseFilters()
        endSelecting()
        showRecord(requestID)
    }

    private func handleBrowseTopicSelectionRequest(_ request: BrowseTopicSelectionRequest?) {
        guard let request, request.id != lastHandledBrowseTopicRequestID else { return }
        lastHandledBrowseTopicRequestID = request.id
        searchText = ""
        grouping = .topic
        selectedCountry = nil
        selectedCategoryCountry = nil
        selectedStampCategory = nil
        selectedTopic = request.topic
        closeDetail()
        endSelecting()
    }

    private func handleBrowseCountrySelectionRequest(_ request: BrowseCountrySelectionRequest?) {
        guard let request, request.id != lastHandledBrowseCountryRequestID else { return }
        lastHandledBrowseCountryRequestID = request.id
        searchText = ""
        grouping = .country
        selectedCountry = request.country
        selectedCategoryCountry = nil
        selectedStampCategory = nil
        selectedTopic = nil
        closeDetail()
        endSelecting()
    }

    private func showRecord(_ id: StampRecord.ID) {
        selectedRecordID = id
        // The app may quit in detail, before the collector presses Back.
        if appState.isBrowsingBatchStamp,
           let row = appState.identifiedBatch?.rows.first(where: { $0.recordID == id }) {
            appState.identifiedBatch?.selectedID = row.id
        }
        navigation.showDetail()
    }

    private func handleRemovedRecord(_ id: StampRecord.ID) {
        guard let batch = appState.batchNavigationIDs, let index = batch.firstIndex(of: id) else {
            closeDetail()
            return
        }

        // Keep Back available after a deletion, even across several deletes in a row.
        let remaining = Set(appState.savedStamps.map(\.id))
        if let neighbor = batch[index...].first(where: remaining.contains)
            ?? batch[..<index].last(where: remaining.contains) {
            showRecord(neighbor)
        } else {
            returnToBatch()
        }
    }

    private func returnToBatch() {
        leaveBatchDetail(for: .bulkIdentification)
    }

    private func leaveBatchDetail(for tab: AppTab) {
        appState.selectedTab = tab
        closeDetail()
    }

    private func closeDetail() {
        appState.batchNavigationIDs = nil
        selectedRecordID = nil
        navigation.showSidebar()
    }

    private func topBar(matchingIDs: Set<StampRecord.ID>) -> some View {
        let title = topBarTitle(matchingIDs: matchingIDs)
        let actions = trailingToolbarItems(matchingIDs: matchingIDs)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                leadingToolbarItem
                title
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                actions
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    leadingToolbarItem
                    Spacer()
                    actions
                }
                title
            }
        }
        .font(.title2.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, sidebarPadding)
        .padding(.vertical, 10)
        .background(Color(red: 0.18, green: 0.39, blue: 0.50))
    }

    @ViewBuilder
    private var leadingToolbarItem: some View {
        if isSelecting {
            Button("Cancel") {
                endSelecting()
            }
            .font(.headline)
        } else {
            Menu {
                Button {
                    isShowingWorldMap = true
                } label: {
                    Label("Stamps Around the World", systemImage: "globe.americas.fill")
                }

                Button {
                    isShowingStampSeparator = true
                } label: {
                    Label("Stamp Separator", systemImage: "square.grid.2x2")
                }

                Button {
                    isShowingAbout = true
                } label: {
                    Label("About", systemImage: "info.circle")
                }

                Divider()

                Button {
                    isShowingSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }

                Divider()

                Button {
                    showNewCollectionPrompt()
                } label: {
                    Label("New Collection", systemImage: "plus")
                }
            } label: {
                appIconMenuLabel
            }
            .buttonStyle(.plain)
        }
    }

    private func topBarTitle(matchingIDs: Set<StampRecord.ID>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if isSelecting {
                let allSelected = !matchingIDs.isEmpty && selectedRecordIDs == matchingIDs
                Button {
                    beginSelecting(allSelected ? [] : matchingIDs)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(allSelected ? LocalizedStringKey("Deselect All") : LocalizedStringKey("Select All"))
                            .font(.headline)
                        Text("\(selectedRecordIDs.count) Selected")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .disabled(matchingIDs.isEmpty)
            } else {
                titleView
                Text(collectionSummaryText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func trailingToolbarItems(matchingIDs: Set<StampRecord.ID>) -> some View {
        if isSelecting {
            HStack(spacing: 6) {
                Button {
                    cropSelection = browseSelection
                } label: {
                    Label("Straighten and Crop", systemImage: "wand.and.stars")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .help("Straighten and Crop")

                Button {
                    multiSharePayload = browseSelection
                } label: {
                    Label("Create Infographic", systemImage: "photo.on.rectangle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }

                Button {
                    confirmDeleteSelectedRecords()
                } label: {
                    Label("Delete", systemImage: "trash")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 20, weight: .semibold))
            .disabled(selectedRecordIDs.isEmpty)
        } else {
            HStack(spacing: 8) {
                Menu {
                    Button {
                        beginSelecting()
                    } label: {
                        Label("Select...", systemImage: "checkmark.circle")
                    }

                    Button {
                        beginSelecting(matchingIDs)
                    } label: {
                        Label("Select All", systemImage: "checkmark.circle.fill")
                    }
                    .disabled(matchingIDs.isEmpty)

                    Divider()

                    Button {
                        showNewCollectionPrompt()
                    } label: {
                        Label("New Collection", systemImage: "plus")
                    }

                    Button(role: .destructive) {
                        showDeleteCollectionList()
                    } label: {
                        Label("Delete Collection", systemImage: "trash")
                    }
                    .disabled(!appState.hasMultipleStampCollections)
                } label: {
                    glassToolbarIcon("ellipsis")
                }
                .buttonStyle(.plain)

                Button {
                    if appState.isIdentificationAccessAllowed {
                        appState.selectedTab = .identification
                    } else {
                        isShowingPaywall = true
                    }
                } label: {
                    glassToolbarIcon("plus")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Identify")
            }
        }
    }

    @ViewBuilder
    private var titleView: some View {
        if appState.hasMultipleStampCollections {
            Menu {
                ForEach(appState.stampCollections) { collection in
                    Button {
                        selectCollection(collection)
                    } label: {
                        if collection.id == appState.selectedCollectionID {
                            Label(collection.name, systemImage: "checkmark")
                        } else {
                            Text(collection.name)
                        }
                    }
                }

                Divider()

                Button {
                    showNewCollectionPrompt()
                } label: {
                    Label("Create New Collection", systemImage: "plus")
                }
            } label: {
                HStack(spacing: 5) {
                    Text(appState.collectionTitle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                }
                .font(usesSidebarLayout ? .headline : .title2.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            .buttonStyle(.plain)
        } else {
            Text("StampManage ID")
                .font(usesSidebarLayout ? .headline : .title2.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    @ViewBuilder
    private var appIconMenuLabel: some View {
        Image("AppIconPreview")
            .resizable()
            .scaledToFill()
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(4)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.45), lineWidth: 1.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
            .accessibilityLabel("App menu")
    }

    @ViewBuilder
    private func glassToolbarIcon(_ systemName: String) -> some View {
        let icon = Image(systemName: systemName)
            .font(.system(size: 22, weight: .semibold))
            .frame(width: 44, height: 44)

        if #available(iOS 26.0, *) {
            icon
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            icon
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .stroke(.white.opacity(0.35), lineWidth: 1.5)
                }
                .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
        }
    }

    private var collectionSummaryText: String {
        let count = appState.savedStamps.count
        if count == 1 {
            return String(localized: "1 stamp - \(formattedCollectionValue)")
        }
        return String(localized: "\(count) stamps - \(formattedCollectionValue)")
    }

    private var formattedCollectionValue: String {
        let total = appState.savedStamps.reduce(Decimal.zero) { partialResult, record in
            partialResult + CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
        }
        return CurrencyValueService.formattedCurrency(total)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "envelope.fill")
                .font(.system(size: 54, weight: .semibold))
            Text("No saved stamps yet")
                .font(.title2.bold())
            Text("Identify a stamp, then save it to build your collection.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BatchStampCropView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let records: [StampRecord]
    let collectionID: Int?
    let onSaved: () -> Void

    private enum Sides { case front, back, both }
    private enum Phase { case preparing, review, saving, finished }

    private struct Photo: Identifiable {
        let id = UUID()
        let record: StampRecord
        let back: Bool
        let source: URL?
        var crop: SavedStampCrop?
        var error: String?
        var saved = false
    }

    @State private var sides = Sides.front
    @State private var phase = Phase.preparing
    @State private var photos: [Photo] = []
    @State private var excluded: Set<URL> = []
    @State private var completed = 0
    @State private var total = 0

    private func included(_ photo: Photo) -> Bool {
        guard let source = photo.source, photo.crop != nil else { return false }
        return !excluded.contains(source)
    }

    var body: some View {
        NavigationStack {
            List {
                if phase != .finished && phase != .saving && records.contains(where: { !$0.reverseImagePath.isEmpty }) {
                    Picker("Stamp Side", selection: $sides) {
                        Text("Front").tag(Sides.front)
                        Text("Back").tag(Sides.back)
                        Text("Front and Back").tag(Sides.both)
                    }
                    .pickerStyle(.segmented)
                }
                if phase == .preparing || phase == .saving {
                    ProgressView(value: Double(completed), total: Double(max(1, total))) {
                        if phase == .preparing {
                            Text("Preparing previews…")
                        } else {
                            Text("Saving photos…")
                        }
                    } currentValueLabel: {
                        Text("\(completed) / \(total)")
                            .monospacedDigit()
                    }
                } else {
                    if phase == .finished {
                        let saved = photos.count(where: \.saved)
                        let failed = photos.count(where: { $0.error != nil })
                        Section {
                            LabeledContent("Saved", value: saved.formatted())
                            LabeledContent("Unchanged", value: (photos.count - saved - failed).formatted())
                            if failed > 0 { LabeledContent("Failed", value: failed.formatted()) }
                        }
                    } else if photos.contains(where: { $0.crop != nil }) {
                        Text("Tap a preview to include or exclude it. Saving replaces the checked photos in your collection.")
                            .font(.subheadline)
                    } else {
                        Text("No changes to save. Photos stay unchanged if they’re already framed or the stamp edges are unclear.")
                            .font(.subheadline)
                    }
                    ForEach(photos) { photo in
                        photoRow(photo)
                    }
                }
            }
            .navigationTitle("Straighten and Crop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if phase == .finished {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                } else if phase != .saving {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    if phase == .review {
                        ToolbarItem(placement: .confirmationAction) {
                            let count = photos.count(where: included)
                            Button("Save (\(count))") { phase = .saving }
                                .disabled(count == 0)
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(phase == .saving)
        .task(id: sides) { await prepare(sides) }
        .task(id: phase == .saving) {
            if phase == .saving { await save() }
        }
    }

    @ViewBuilder
    private func photoRow(_ photo: Photo) -> some View {
        let title = photo.record.identification.rowTitle
        let side: LocalizedStringKey = photo.back ? "Back" : "Front"
        if phase == .review, let crop = photo.crop, let source = photo.source {
            let checked = included(photo)
            Button {
                if checked { excluded.insert(source) } else { excluded.remove(source) }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(checked ? Color.stampTeal : .secondary)
                        Text(title).font(.headline)
                        Spacer()
                        Text(side).font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        CropThumbnail(url: source)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        CropThumbnail(url: crop.previewURL)
                    }
                    .opacity(checked ? 1 : 0.55)
                    .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(checked ? .isSelected : [])
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                HStack {
                    Text(side)
                    if let error = photo.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                    } else if photo.saved {
                        Label("Saved", systemImage: "checkmark.circle")
                    } else if photo.source == nil {
                        Text("No photo")
                    } else {
                        Text("Unchanged")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    // Keep only the staged file references. Load thumbnails for visible rows.
    private struct CropThumbnail: View {
        let url: URL

        var body: some View {
            Group {
                if let image = ImageStorage.previewImage(from: url, maxDimension: 320) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Image(systemName: "photo")
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func prepare(_ scope: Sides) async {
        guard phase != .saving, phase != .finished else { return }
        phase = .preparing
        photos = []
        var pending: [Photo] = []
        for record in records {
            if scope != .back {
                pending.append(Photo(record: record, back: false, source: ImageStorage.url(for: record.obverseImagePath)))
            }
            if scope == .back || (scope == .both && !record.reverseImagePath.isEmpty) {
                pending.append(Photo(record: record, back: true, source: ImageStorage.url(for: record.reverseImagePath)))
            }
        }
        completed = 0
        total = pending.count
        for index in pending.indices {
            guard !Task.isCancelled else { return }
            if let source = pending[index].source {
                do {
                    pending[index].crop = try await SavedStampCrop.prepare(at: source)
                } catch {
                    pending[index].error = error.localizedDescription
                }
            }
            guard !Task.isCancelled else { return }
            completed += 1
        }
        photos = pending
        phase = .review
    }

    private func save() async {
        let indices = photos.indices.filter { included(photos[$0]) }
        total = indices.count
        completed = 0
        let positions = Dictionary(uniqueKeysWithValues: appState.savedStamps.enumerated().map { ($0.element.id, $0.offset) })
        for index in indices {
            guard !Task.isCancelled else { break }
            let photo = photos[index]
            do {
                // The collection can refresh while a previous photo is being written.
                let current = appState.savedStamps
                let record = positions[photo.record.id].flatMap {
                    current.indices.contains($0) && current[$0].id == photo.record.id ? current[$0] : nil
                } ?? current.first { $0.id == photo.record.id }
                guard appState.selectedCollectionID == collectionID,
                      let record, record.recordGUID == photo.record.recordGUID,
                      ImageStorage.url(for: photo.back ? record.reverseImagePath : record.obverseImagePath) == photo.source,
                      let crop = photo.crop else { throw CocoaError(.fileNoSuchFile) }
                try await crop.save()
                photos[index].saved = true
            } catch {
                photos[index].error = error.localizedDescription
            }
            completed += 1
        }
        if photos.contains(where: \.saved) {
            appState.refreshSavedStamps()
            onSaved()
        }
        phase = .finished
    }
}

private struct SavedStampRow: View {
    let record: StampRecord
    var isSelecting = false
    var isSelected = false
    var isSidebar = false
    var isCurrentStamp = false

    var body: some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.stampTeal : .white.opacity(0.45))
            }

            StampThumbnail(image: ImageStorage.load(path: record.obverseImagePath))
                .scaleEffect(isSidebar ? 0.625 : 1)
                .frame(width: isSidebar ? 60 : 96, height: isSidebar ? 60 : 96)

            VStack(alignment: .leading, spacing: 3) {
                Text(record.identification.rowTitle)
                    .font(isSidebar ? .headline : .system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Text(record.identification.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)

                if !record.identification.rowDetail.isEmpty {
                    Text(record.identification.rowDetail)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !isSelecting && !isSidebar {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if isCurrentStamp {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.stampBlue.opacity(0.35))
            }
        }
        .contentShape(Rectangle())
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .body) private var logoSize: CGFloat = 24
    @State private var selectedAboutURL: AboutURL?

    var body: some View {
        NavigationStack {
            Form {
                Section("App") {
                    LabeledContent("Name", value: "StampManage Identifier")
                    LabeledContent("Version", value: "2026.4")
                }

                Section("Videos") {
                    Button {
                        openURL(AboutURL.youtube.url)
                    } label: {
                        Label("StampManage Identifier Video Tutorials", systemImage: "play.rectangle.fill")
                    }
                }

                Section("Other Apps") {
                    Button {
                        selectedAboutURL = .assetManageID
                    } label: {
                        Label("AssetManage ID home inventory", systemImage: "house")
                    }
                }

                Section("Legal") {
                    Button {
                        selectedAboutURL = .termsOfUse
                    } label: {
                        Label("Terms of Use", systemImage: "doc.text")
                    }

                    Button {
                        selectedAboutURL = .privacyPolicy
                    } label: {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                }

                Section("Follow Us") {
                    socialLink(.instagram, logo: "InstagramLogo")
                    socialLink(.facebook, logo: "FacebookLogo")
                }
            }
            .navigationTitle("About")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(item: $selectedAboutURL) { aboutURL in
                SafariView(url: aboutURL.url)
                    .ignoresSafeArea()
            }
        }
    }

    private func socialLink(_ page: AboutURL, logo: String) -> some View {
        Link(destination: page.url) {
            Label {
                Text(verbatim: page.title)
            } icon: {
                Image(logo)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: logoSize, height: logoSize)
            }
        }
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

private enum AboutURL: Identifiable {
    case termsOfUse
    case privacyPolicy
    case assetManageID
    case youtube
    case instagram
    case facebook

    var id: String { title }

    var title: String {
        switch self {
        case .termsOfUse:
            return "Terms of Use"
        case .privacyPolicy:
            return "Privacy Policy"
        case .assetManageID:
            return "AssetManage ID home inventory"
        case .youtube:
            return "StampManage Identifier on YouTube"
        case .instagram:
            return "Instagram"
        case .facebook:
            return "Facebook"
        }
    }

    var url: URL {
        switch self {
        case .termsOfUse:
            return URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
        case .privacyPolicy:
            return URL(string: "https://stampmanageidentifier.app/privacy.html")!
        case .assetManageID:
            return URL(string: "https://assetid.app")!
        case .youtube:
            return URL(string: "https://www.youtube.com/@StampManageIdentifier?sub_confirmation=1")!
        case .instagram:
            return URL(string: "https://www.instagram.com/stampmanage/")!
        case .facebook:
            return URL(string: "https://www.facebook.com/stamp.collecting.software")!
        }
    }
}

private extension StampIdentification {
    var rowTitle: String {
        let yearPrefix = year.isEmpty ? "" : "\(year) "
        let title = displayTitle
        return yearPrefix + (title.isEmpty ? String(localized: "Unidentified stamp") : title)
    }

    var rowDetail: String {
        [
            localizedValue(for: "condition", fallback: condition),
            localizedValue(for: "color", fallback: color)
        ].filter { !$0.isEmpty }.joined(separator: " - ")
    }
}
