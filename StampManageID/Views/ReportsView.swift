import PDFKit
import SwiftUI
import UIKit

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var reportPDF: ReportPDF?
    @State private var isShowingWorldMap = false
    @State private var navigation = StampSplitNavigation()
    @State private var errorMessage: String?
    @State private var generatingReportTitle: String?
    @State private var selectedReportCollectionIDs: Set<Int> = []
    @State private var rarityChartRecords: [StampRecord] = []

    private var isGeneratingReport: Bool {
        generatingReportTitle != nil
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $navigation.visibility, preferredCompactColumn: $navigation.compactColumn) {
            reportList
                .navigationTitle("Reports & Charts")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(horizontalSizeClass == .regular ? .visible : .hidden, for: .navigationBar)
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: .infinity)
        } detail: {
            if isShowingWorldMap {
                WorldMapView(records: rarityChartRecords) { country in
                    appState.showBrowseCountry(country)
                }
                .stampDetailNavigation($navigation, compact: horizontalSizeClass == .compact, title: "Reports")
            } else if let reportPDF {
                PDFReportPreview(url: reportPDF.url, title: reportPDF.title)
                    .id(reportPDF.id)
                    .stampDetailNavigation($navigation, compact: horizontalSizeClass == .compact, title: "Reports")
            } else {
                ContentUnavailableView("Select a Report", systemImage: "doc.text.magnifyingglass")
                    .navigationTitle("Report Preview")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .stampSplitNavigation($navigation)
        .overlay {
            if let generatingReportTitle {
                ReportGenerationOverlay(title: generatingReportTitle)
            }
        }
        .alert("Could Not Create Report", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            appState.refreshStampCollections()
            appState.refreshStampAlbums()
            appState.refreshDailyStats()
            pruneReportCollectionSelection()
            loadRarityChartRecords()
        }
        .onChange(of: appState.stampCollections) { _, _ in
            pruneReportCollectionSelection()
            loadRarityChartRecords()
        }
        .onChange(of: selectedReportCollectionIDs) { _, _ in
            loadRarityChartRecords()
        }
    }

    private var reportList: some View {
        List {
            if horizontalSizeClass != .regular {
                Section {
                    Text("Reports & Charts")
                        .font(.largeTitle.bold())
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                }
                .listSectionSeparator(.hidden)
            }

            Section {
                LabeledContent {
                    Text("\(filteredStampCount) / \(filteredCountryCount)")
                        .font(.body)
                } label: {
                    Text("Stamps/Countries")
                        .font(.body)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))

                LabeledContent {
                    HStack(spacing: 6) {
                        Text("\(filteredDailyStats.stampsEntered)")
                            .foregroundStyle(.green)
                        Text("- \(formattedFilteredDailyValue)")
                    }
                    .font(.body)
                } label: {
                    Text("Entered Today")
                        .font(.body)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            }

            if appState.hasMultipleStampCollections {
                Section {
                    LabeledContent("Use:") {
                        reportCollectionMenu
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                }
            }

            Section {
                Button {
                    createReport(.mostValuable)
                } label: {
                    Label("Most Valuable 25 Stamps", systemImage: "chart.line.uptrend.xyaxis")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.countryCategory)
                } label: {
                    Label("Stamps - Country & Category", systemImage: "list.bullet.rectangle")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.valueBreakdown)
                } label: {
                    Label("Stamp value breakdown", systemImage: "dollarsign.circle")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.album)
                } label: {
                    Label("Stamps by Album", systemImage: "book.closed")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.topic)
                } label: {
                    Label("Stamps by Topic", systemImage: "tag")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.era)
                } label: {
                    Label("Stamps by Era", systemImage: "calendar")
                }
                .disabled(!hasReportCollections || isGeneratingReport)

                Button {
                    createReport(.decade)
                } label: {
                    Label("Stamps by Decade", systemImage: "calendar.badge.clock")
                }
                .disabled(!hasReportCollections || isGeneratingReport)
            }

            Section {
                Button {
                    reportPDF = nil
                    isShowingWorldMap = true
                    navigation.showDetail()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "globe.americas.fill")
                            .font(.title3)
                            .foregroundStyle(Color.stampTeal)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            ViewThatFits(in: .horizontal) {
                                Text("Stamps Around the World")
                                    .font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: true, vertical: false)
                                Text("Stamps Around the World")
                                    .font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(.primary)
                            Text(worldMapRowSubtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!hasReportCollections)
            }

            Section {
                RarityChartView(data: rarityChartData)
                    .padding(.vertical, 10)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .listSectionSpacing(.compact)
    }

    private var reportCollectionMenu: some View {
        Menu {
            Button {
                selectedReportCollectionIDs = []
            } label: {
                if selectedReportCollectionIDs.isEmpty {
                    Label("All Collections", systemImage: "checkmark")
                } else {
                    Text("All Collections")
                }
            }

            Divider()

            ForEach(appState.stampCollections) { collection in
                Button {
                    toggleReportCollection(collection)
                } label: {
                    if selectedReportCollectionIDs.contains(collection.id) {
                        Label(collection.name, systemImage: "checkmark")
                    } else {
                        Text(collection.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(reportCollectionSelectionTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
            }
        }
        .disabled(isGeneratingReport)
    }

    private var formattedFilteredDailyValue: String {
        CurrencyValueService.formattedCurrency(filteredDailyStats.dailyValue)
    }

    private var filteredStampCount: Int {
        rarityChartRecords.count
    }

    private var filteredCountryCount: Int {
        Set(rarityChartRecords.map { $0.identification.country }.filter { !$0.isEmpty }).count
    }

    private var filteredDailyStats: DailyStampStats {
        let todayRecords = rarityChartRecords.filter { record in
            guard let createdAt = date(from: record.createdAt) else { return false }
            return Calendar.current.isDateInToday(createdAt)
        }
        let dailyValue = todayRecords.reduce(Decimal.zero) { partialResult, record in
            partialResult + CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
        }
        return DailyStampStats(stampsEntered: todayRecords.count, dailyValue: dailyValue)
    }

    private var hasReportCollections: Bool {
        !appState.stampCollections.isEmpty
    }

    private var selectedReportCollections: [StampCollection] {
        if appState.stampCollections.count == 1 {
            return appState.stampCollections
        }

        guard !selectedReportCollectionIDs.isEmpty else {
            return appState.stampCollections
        }

        return appState.stampCollections.filter { selectedReportCollectionIDs.contains($0.id) }
    }

    private var reportCollectionSelectionTitle: String {
        guard !selectedReportCollectionIDs.isEmpty else {
            return String(localized: "All Collections")
        }

        if selectedReportCollectionIDs.count == 1,
           let collection = appState.stampCollections.first(where: { selectedReportCollectionIDs.contains($0.id) }) {
            return collection.name
        }

        return String(localized: "\(selectedReportCollectionIDs.count) Collections")
    }

    private var rarityChartData: [RarityChartDataPoint] {
        let validRecords = rarityChartRecords.filter { (1...10).contains($0.identification.rarity) }
        guard !validRecords.isEmpty else { return [] }

        let totalCount = Double(validRecords.count)
        let groupedRecords = Dictionary(grouping: validRecords) { $0.identification.rarity }

        return (1...10).compactMap { rarity in
            guard let records = groupedRecords[rarity], !records.isEmpty else { return nil }
            let totalValue = records.reduce(Decimal.zero) { partialResult, record in
                partialResult + CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
            }

            return RarityChartDataPoint(
                rarity: rarity,
                stampCount: records.count,
                percentage: Double(records.count) / totalCount * 100,
                totalValue: totalValue
            )
        }
    }

    private var worldMapSnapshot: WorldMapSnapshot {
        WorldMapSnapshot.build(from: rarityChartRecords)
    }

    private var worldMapRowSubtitle: String {
        let snapshot = worldMapSnapshot
        let base = String(localized: "\(snapshot.collectedUNCountryCount) of \(snapshot.totalUNCountries) countries")
        if snapshot.historicalEntities.isEmpty {
            return base
        }
        return "\(base) • \(String(localized: "\(snapshot.historicalEntities.count) historical"))"
    }

    private func createReport(_ kind: ReportKind) {
        guard generatingReportTitle == nil else { return }
        isShowingWorldMap = false
        generatingReportTitle = kind.title

        Task {
            do {
                try await Task.sleep(nanoseconds: 80_000_000)
                appState.refreshStampAlbums()
                let records = try selectedReportCollections.flatMap { collection in
                    try appState.database.fetchStamps(collectionID: collection.id)
                }
                let url = try kind.export(records: records, albums: appState.stampAlbums)
                reportPDF = ReportPDF(url: url, title: kind.title)
                navigation.showDetail()
            } catch {
                errorMessage = error.localizedDescription
            }
            generatingReportTitle = nil
        }
    }

    private func toggleReportCollection(_ collection: StampCollection) {
        if selectedReportCollectionIDs.isEmpty {
            selectedReportCollectionIDs = [collection.id]
            return
        }

        if selectedReportCollectionIDs.contains(collection.id) {
            selectedReportCollectionIDs.remove(collection.id)
        } else {
            selectedReportCollectionIDs.insert(collection.id)
        }

        if selectedReportCollectionIDs.isEmpty {
            selectedReportCollectionIDs = []
        }
    }

    private func pruneReportCollectionSelection() {
        let availableCollectionIDs = Set(appState.stampCollections.map(\.id))
        selectedReportCollectionIDs = selectedReportCollectionIDs.intersection(availableCollectionIDs)
    }

    private func loadRarityChartRecords() {
        do {
            rarityChartRecords = try selectedReportCollections.flatMap { collection in
                try appState.database.fetchStamps(collectionID: collection.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func date(from text: String) -> Date? {
        ISO8601DateFormatter().date(from: text)
    }
}

private struct RarityChartView: View {
    let data: [RarityChartDataPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rarity Chart")
                .font(.headline)

            if data.isEmpty {
                Text("No rarity data available.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    columns
                    stackedRows
                }
                .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Keep each amount in its own column. With long currency amounts or
    // large type, switch the entire chart to labelled rows before truncating.
    private var columns: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 14) {
            GridRow {
                Text("Rarity")
                Text("Stamps")
                Text("Percentage")
                    .gridColumnAlignment(.leading)
                Text("Total Value")
                    .gridColumnAlignment(.trailing)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            ForEach(data) { item in
                GridRow {
                    RarityBadge(value: item.rarity)
                    Text("\(item.stampCount)")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.formattedPercentage)
                            .font(.caption)
                        bar(item)
                    }
                    Text(item.formattedTotalValue)
                }
                .font(.subheadline)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Rarity \(item.rarity)"))
                .accessibilityValue("\(Text("Stamps")) \(item.stampCount), \(item.formattedPercentage), \(Text("Total Value")) \(item.formattedTotalValue)")
            }
        }
        .lineLimit(1)
    }

    private var stackedRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(data) { item in
                if item.id != data.first?.id { Divider() }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Rarity")
                            .font(.subheadline.weight(.semibold))
                        RarityBadge(value: item.rarity)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Rarity \(item.rarity)"))
                    LabeledContent("Stamps", value: item.stampCount.formatted())
                    LabeledContent("Percentage", value: item.formattedPercentage)
                    bar(item)
                    LabeledContent("Total Value", value: item.formattedTotalValue)
                }
                .font(.footnote)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func bar(_ item: RarityChartDataPoint) -> some View {
        let fraction = CGFloat(min(max(item.percentage / 100, 0), 1))
        return Capsule()
            .fill(.secondary.opacity(0.18))
            .overlay(alignment: .leading) {
                GeometryReader { bounds in
                    Capsule()
                        .fill(Color.stampTeal)
                        .frame(width: bounds.size.width * fraction)
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
    }
}

private struct RarityChartDataPoint: Identifiable {
    let rarity: Int
    let stampCount: Int
    let percentage: Double
    let totalValue: Decimal

    var id: Int { rarity }

    var formattedPercentage: String {
        (percentage / 100).formatted(.percent.precision(.fractionLength(2)))
    }

    var formattedTotalValue: String {
        CurrencyValueService.formattedCurrency(totalValue)
    }
}

private enum ReportKind {
    case mostValuable
    case countryCategory
    case valueBreakdown
    case album
    case topic
    case era
    case decade

    var title: String {
        switch self {
        case .mostValuable:
            return String(localized: "Most Valuable 25 Stamps")
        case .countryCategory:
            return String(localized: "Stamps - Country & Category")
        case .valueBreakdown:
            return String(localized: "Stamp value breakdown")
        case .album:
            return String(localized: "Stamps by Album")
        case .topic:
            return String(localized: "Stamps by Topic")
        case .era:
            return String(localized: "Stamps by Era")
        case .decade:
            return String(localized: "Stamps by Decade")
        }
    }

    func export(records: [StampRecord], albums: [StampAlbum]) throws -> URL {
        switch self {
        case .mostValuable:
            return try PDFExporter.exportMostValuableStampsReport(records: records)
        case .countryCategory:
            return try PDFExporter.exportCountryCategoryReport(records: records)
        case .valueBreakdown:
            return try PDFExporter.exportStampValueBreakdownReport(records: records)
        case .album:
            return try PDFExporter.exportAlbumReport(records: records, albums: albums)
        case .topic:
            return try PDFExporter.exportTopicReport(records: records)
        case .era:
            return try PDFExporter.exportEraReport(records: records)
        case .decade:
            return try PDFExporter.exportDecadeReport(records: records)
        }
    }
}

private struct ReportGenerationOverlay: View {
    let title: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text("Generating Report")
                    .font(.headline)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 280)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(radius: 18)
            .padding()
        }
        .transition(.opacity)
    }
}

private struct ReportPDF: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
}

private struct PDFReportPreview: View {
    let url: URL
    let title: String

    var body: some View {
        PDFKitView(url: url)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        printPDF()
                    } label: {
                        Image(systemName: "printer")
                    }

                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
    }

    private func printPDF() {
        let printController = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = title
        printController.printInfo = info
        printController.printingItem = url
        printController.present(animated: true)
    }
}

private struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .systemBackground
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        if pdfView.document?.documentURL != url {
            pdfView.document = PDFDocument(url: url)
        }
    }
}
