import PDFKit
import SwiftUI
import UIKit

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isShowingValueSummary = false
    @State private var reportPDF: ReportPDF?
    @State private var errorMessage: String?

    private var valueSummary: ValueSummary {
        ValueSummary(records: appState.savedStamps)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Collection") {
                    LabeledContent("Saved stamps", value: "\(appState.savedStamps.count)")
                    LabeledContent("Countries", value: "\(Set(appState.savedStamps.map { $0.identification.country }.filter { !$0.isEmpty }).count)")
                }

                Section("Reports") {
                    Button {
                        isShowingValueSummary = true
                    } label: {
                        Label("Value summaries", systemImage: "chart.line.uptrend.xyaxis")
                    }

                    Button {
                        createCountryCategoryReport()
                    } label: {
                        Label("Stamps by country and category", systemImage: "list.bullet.rectangle")
                    }
                    .disabled(appState.savedStamps.isEmpty)

                    Button {
                        createValueBreakdownReport()
                    } label: {
                        Label("Stamp value breakdown", systemImage: "dollarsign.circle")
                    }
                    .disabled(appState.savedStamps.isEmpty)

                    Button {
                        createTopicReport()
                    } label: {
                        Label("Stamps by Topic", systemImage: "tag")
                    }
                    .disabled(appState.savedStamps.isEmpty)

                    Button {
                        createEraReport()
                    } label: {
                        Label("Stamps by Era", systemImage: "calendar")
                    }
                    .disabled(appState.savedStamps.isEmpty)

                    Button {
                        createDecadeReport()
                    } label: {
                        Label("Stamps by Decade", systemImage: "calendar.badge.clock")
                    }
                    .disabled(appState.savedStamps.isEmpty)
                }
            }
            .navigationTitle("Reports")
            .alert("Value Summary", isPresented: $isShowingValueSummary) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Quantity: \(valueSummary.quantity)\nEstimated value: \(valueSummary.formattedTotal)")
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
        }
    }

    private func createCountryCategoryReport() {
        do {
            let url = try PDFExporter.exportCountryCategoryReport(records: appState.savedStamps)
            reportPDF = ReportPDF(url: url, title: "Stamps by Country and Category")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createTopicReport() {
        do {
            let url = try PDFExporter.exportTopicReport(records: appState.savedStamps)
            reportPDF = ReportPDF(url: url, title: "Stamps by Topic")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createValueBreakdownReport() {
        do {
            let url = try PDFExporter.exportStampValueBreakdownReport(records: appState.savedStamps)
            reportPDF = ReportPDF(url: url, title: "Stamp Value Breakdown")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createEraReport() {
        do {
            let url = try PDFExporter.exportEraReport(records: appState.savedStamps)
            reportPDF = ReportPDF(url: url, title: "Stamps by Era")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func createDecadeReport() {
        do {
            let url = try PDFExporter.exportDecadeReport(records: appState.savedStamps)
            reportPDF = ReportPDF(url: url, title: "Stamps by Decade")
        } catch {
            errorMessage = error.localizedDescription
        }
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

private struct ValueSummary {
    let quantity: Int
    let total: Decimal

    init(records: [StampRecord]) {
        quantity = records.count
        total = StampReportValue.total(for: records)
    }

    var formattedTotal: String {
        StampReportValue.formatted(total)
    }
}

enum StampReportValue {
    static func total(for records: [StampRecord]) -> Decimal {
        records.reduce(Decimal.zero) { partialResult, record in
            partialResult + decimalValue(from: record.identification.estimatedValue)
        }
    }

    static func formatted(_ total: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .current
        return formatter.string(from: total as NSDecimalNumber) ?? "\(total)"
    }

    static func decimalValue(from text: String) -> Decimal {
        let allowed = CharacterSet(charactersIn: "0123456789.,")
        let tokens = text.components(separatedBy: allowed.inverted)
        let numberStrings = tokens
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let firstNumber = numberStrings.first else { return .zero }
        let normalized = firstNumber.replacingOccurrences(of: ",", with: "")
        return Decimal(string: normalized) ?? .zero
    }
}
