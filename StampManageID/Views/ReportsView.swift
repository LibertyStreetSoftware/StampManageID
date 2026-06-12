import SwiftUI

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isShowingValueSummary = false

    private var valueSummary: ValueSummary {
        ValueSummary(records: appState.savedStamps)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Collection") {
                    LabeledContent("Saved stamps", value: "\(appState.savedStamps.count)")
                    LabeledContent("Countries", value: "\(Set(appState.savedStamps.map { $0.identification.country }.filter { !$0.isEmpty }).count)")
                    LabeledContent("Categories", value: "\(Set(appState.savedStamps.map { $0.identification.stampCategory }.filter { !$0.isEmpty }).count)")
                }

                Section("Reports") {
                    Button {
                        isShowingValueSummary = true
                    } label: {
                        Label("Value summaries", systemImage: "chart.line.uptrend.xyaxis")
                    }
                }

                Section("Coming Later") {
                    Label("Country reports", systemImage: "globe.americas")
                    Label("Export collection", systemImage: "square.and.arrow.up")
                }
            }
            .navigationTitle("Reports")
            .alert("Value Summary", isPresented: $isShowingValueSummary) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Quantity: \(valueSummary.quantity)\nEstimated value: \(valueSummary.formattedTotal)")
            }
        }
    }
}

private struct ValueSummary {
    let quantity: Int
    let total: Decimal

    init(records: [StampRecord]) {
        quantity = records.count
        total = records.reduce(Decimal.zero) { partialResult, record in
            partialResult + Self.decimalValue(from: record.identification.estimatedValue)
        }
    }

    var formattedTotal: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = .current
        return formatter.string(from: total as NSDecimalNumber) ?? "\(total)"
    }

    private static func decimalValue(from text: String) -> Decimal {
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
