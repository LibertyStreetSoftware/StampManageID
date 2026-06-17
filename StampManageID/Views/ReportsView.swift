import PDFKit
import SwiftUI
import UIKit

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var reportPDF: ReportPDF?
    @State private var errorMessage: String?
    @State private var generatingReportTitle: String?

    private var isGeneratingReport: Bool {
        generatingReportTitle != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Stamps/Countries", value: "\(appState.savedStamps.count) / \(countryCount)")
                    LabeledContent {
                        HStack(spacing: 6) {
                            Text("\(appState.dailyStampStats.stampsEntered)")
                                .foregroundStyle(.green)
                            Text("- \(formattedDailyValue)")
                        }
                    } label: {
                        Text("Entered Today")
                    }
                }

                Section {
                    Button {
                        createReport(.mostValuable)
                    } label: {
                        Label("Most Valuable 25 Stamps", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)

                    Button {
                        createReport(.countryCategory)
                    } label: {
                        Label("Stamps by country and category", systemImage: "list.bullet.rectangle")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)

                    Button {
                        createReport(.valueBreakdown)
                    } label: {
                        Label("Stamp value breakdown", systemImage: "dollarsign.circle")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)

                    Button {
                        createReport(.topic)
                    } label: {
                        Label("Stamps by Topic", systemImage: "tag")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)

                    Button {
                        createReport(.era)
                    } label: {
                        Label("Stamps by Era", systemImage: "calendar")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)

                    Button {
                        createReport(.decade)
                    } label: {
                        Label("Stamps by Decade", systemImage: "calendar.badge.clock")
                    }
                    .disabled(appState.savedStamps.isEmpty || isGeneratingReport)
                }
            }
            .navigationTitle("Reports")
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
                appState.refreshDailyStats()
            }
        }
    }

    private var formattedDailyValue: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .current
        return formatter.string(from: appState.dailyStampStats.dailyValue as NSDecimalNumber) ?? "\(appState.dailyStampStats.dailyValue)"
    }

    private var countryCount: Int {
        Set(appState.savedStamps.map { $0.identification.country }.filter { !$0.isEmpty }).count
    }

    private func createReport(_ kind: ReportKind) {
        guard generatingReportTitle == nil else { return }
        generatingReportTitle = kind.title
        let records = appState.savedStamps

        Task {
            do {
                try await Task.sleep(nanoseconds: 80_000_000)
                let url = try kind.export(records: records)
                reportPDF = ReportPDF(url: url, title: kind.title)
            } catch {
                errorMessage = error.localizedDescription
            }
            generatingReportTitle = nil
        }
    }
}

private enum ReportKind {
    case mostValuable
    case countryCategory
    case valueBreakdown
    case topic
    case era
    case decade

    var title: String {
        switch self {
        case .mostValuable:
            return "Most Valuable 25 Stamps"
        case .countryCategory:
            return "Stamps by Country and Category"
        case .valueBreakdown:
            return "Stamp Value Breakdown"
        case .topic:
            return "Stamps by Topic"
        case .era:
            return "Stamps by Era"
        case .decade:
            return "Stamps by Decade"
        }
    }

    func export(records: [StampRecord]) throws -> URL {
        switch self {
        case .mostValuable:
            return try PDFExporter.exportMostValuableStampsReport(records: records)
        case .countryCategory:
            return try PDFExporter.exportCountryCategoryReport(records: records)
        case .valueBreakdown:
            return try PDFExporter.exportStampValueBreakdownReport(records: records)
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
