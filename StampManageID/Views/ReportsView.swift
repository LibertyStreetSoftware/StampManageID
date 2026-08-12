import PDFKit
import Charts
import SwiftUI
import UIKit

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var reportPDF: ReportPDF?
    @State private var errorMessage: String?
    @State private var generatingReportTitle: String?
    @State private var selectedReportCollectionIDs: Set<Int> = []
    @State private var rarityChartRecords: [StampRecord] = []

    private var isGeneratingReport: Bool {
        generatingReportTitle != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Reports & Charts")
                        .font(.largeTitle.bold())
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                }
                .listSectionSeparator(.hidden)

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
                    RarityChartView(data: rarityChartData)
                        .frame(height: 240)
                        .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))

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

                Color.clear
                    .frame(height: 150)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .navigationBarHidden(true)
            .contentMargins(.top, 0, for: .scrollContent)
            .listSectionSpacing(.compact)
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
            .fullScreenCover(item: $reportPDF) { report in
                PDFReportPreview(url: report.url, title: report.title)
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
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .current
        return formatter.string(from: filteredDailyStats.dailyValue as NSDecimalNumber) ?? "\(filteredDailyStats.dailyValue)"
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
            partialResult + decimalValue(from: record.identification.estimatedValue)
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
                partialResult + decimalValue(from: record.identification.estimatedValue)
            }

            return RarityChartDataPoint(
                rarity: rarity,
                stampCount: records.count,
                percentage: Double(records.count) / totalCount * 100,
                totalValue: totalValue
            )
        }
    }

    private func createReport(_ kind: ReportKind) {
        guard generatingReportTitle == nil else { return }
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

    private func decimalValue(from text: String) -> Decimal {
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let tokens = text.components(separatedBy: allowed.inverted)
        let numberStrings = tokens
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let firstNumber = numberStrings.first else { return .zero }
        let normalized = firstNumber.replacingOccurrences(of: ",", with: "")
        return Decimal(string: normalized) ?? .zero
    }

    private func date(from text: String) -> Date? {
        ISO8601DateFormatter().date(from: text)
    }
}

private struct RarityChartView: View {
    let data: [RarityChartDataPoint]
    @State private var selectedRarity: Int?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if data.isEmpty {
                Text("No rarity data available.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Chart(data) { item in
                    BarMark(
                        x: .value("Rarity", item.rarity),
                        y: .value("Percentage", item.percentage),
                        width: .fixed(24)
                    )
                    .foregroundStyle(item.rarity == selectedRarity ? Color.stampBlue : .green)
                    .annotation(position: .top) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text("$")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.tertiary)
                            Text(item.formattedTotalValue)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    }
                }
                .chartXScale(domain: 0.5...10.5)
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: Array(1...10)) { value in
                        AxisGridLine()
                        AxisTick()
                        if let rarity = value.as(Int.self) {
                            AxisValueLabel {
                                Text("\(rarity)")
                                    .offset(x: -6)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                        AxisGridLine()
                        AxisTick()
                        if let percentage = value.as(Int.self) {
                            AxisValueLabel {
                                Text("\(percentage)%")
                            }
                        }
                    }
                }
                .chartXAxisLabel("Rarity")
                .chartYAxisLabel("Percentage")
                .chartXSelection(value: $selectedRarity)
            }

            Text("Rarity Chart")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            Text("press chart bar for details")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 4)
                .padding(.bottom, 2)

            if let selectedRarity,
               let selectedData = data.first(where: { $0.rarity == selectedRarity }) {
                RarityChartDetailPopup(data: selectedData) {
                    self.selectedRarity = nil
                }
                .padding(.top, 22)
                .padding(.leading, 2)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                .zIndex(1)
            }
        }
        .animation(.snappy(duration: 0.18), value: selectedRarity)
    }
}

private struct RarityChartDataPoint: Identifiable {
    let rarity: Int
    let stampCount: Int
    let percentage: Double
    let totalValue: Decimal

    var id: Int { rarity }

    var formattedPercentage: String {
        percentage.formatted(.number.precision(.fractionLength(2))) + "%"
    }

    var formattedTotalValue: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        return formatter.string(from: totalValue as NSDecimalNumber) ?? "\(totalValue)"
    }
}

private struct RarityChartDetailPopup: View {
    let data: RarityChartDataPoint
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Rarity \(data.rarity)")
                    .font(.caption.weight(.semibold))
                Spacer(minLength: 8)
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("Stamps")
                    Text("\(data.stampCount)")
                }
                GridRow {
                    Text("Percentage")
                    Text(data.formattedPercentage)
                }
                GridRow {
                    Text("Total Value")
                    Text(data.formattedTotalValue)
                }
            }
            .font(.caption2)
        }
        .padding(10)
        .frame(width: 160)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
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
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String

    var body: some View {
        NavigationStack {
            PDFKitView(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Done") {
                            dismiss()
                        }
                    }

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
        pdfView.document = PDFDocument(url: url)
    }
}
