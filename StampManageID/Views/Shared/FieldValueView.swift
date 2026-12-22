import SwiftUI

struct HingeConditionView: View {
    let condition: HingeCondition?
    var check: HingeCheckState?
    var onCheck: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Hinge & Gum")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            if case .checking = check {
                ProgressView("Checking the Back…")
            } else {
                if let condition {
                    Text(condition.localizedTitle)
                        .font(.headline)
                }
                if check == .failed {
                    Text("Couldn’t assess this photo.")
                        .foregroundStyle(.secondary)
                } else if condition == .unclear {
                    Text("Try a sharper photo with light from the side.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if condition == .neverHinged || condition == .noGum {
                    Text("Check the gum under angled light to confirm.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let onCheck, condition == nil || condition == .unclear {
                    Button("Check Hinge & Gum", action: onCheck)
                        .buttonStyle(.bordered)
                } else if condition == nil {
                    Text("Not assessed")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

struct FieldValueView: View {
    let row: StampFieldRow

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(LocalizedStringKey(row.label))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            if let rarity = row.rarity, (1...10).contains(rarity) {
                RarityBadge(value: rarity)
            } else if let confidence = row.confidence {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        value
                        ScottConfidenceButton(confidence: confidence)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: 8) {
                        value
                        ScottConfidenceButton(confidence: confidence, compact: true)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 2) {
                        value
                        ScottConfidenceButton(confidence: confidence, compact: true)
                    }
                }
            } else {
                value
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private var value: some View {
        Text(row.value)
            .font(.body)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
    }
}

private extension ScottConfidence.Level {
    var color: Color {
        switch self {
        case .high: return .green
        case .moderate: return .yellow
        case .low: return .red
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .high: return "High confidence"
        case .moderate: return "Moderate confidence"
        case .low: return "Low confidence"
        }
    }

    var shortTitle: LocalizedStringKey {
        switch self {
        case .high: return "High"
        case .moderate: return "Moderate"
        case .low: return "Low"
        }
    }
}

private struct ScottConfidenceButton: View {
    let confidence: ScottConfidence
    var compact = false
    @State private var showingDetails = false

    var body: some View {
        let level = confidence.level
        Button {
            showingDetails = true
        } label: {
            HStack(spacing: 6) {
                Circle().fill(level.color).frame(width: 10, height: 10)
                    .overlay(Circle().stroke(.primary.opacity(0.18), lineWidth: 1))
                Text(compact ? level.shortTitle : level.title)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(level.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(level.title))
        .accessibilityHint("Explains the evidence for this Scott number.")
        .accessibilityIdentifier("scott-confidence")
        .sheet(isPresented: $showingDetails) {
            ScottConfidenceDetails(confidence: confidence)
        }
    }
}

private struct ScottConfidenceDetails: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let confidence: ScottConfidence

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Scott #\(confidence.number)")
                        .font(.title.bold())
                    Label {
                        Text(confidence.level.title)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .foregroundStyle(confidence.level.color)
                    }
                    .font(.headline)
                    explanation
                        .fixedSize(horizontal: false, vertical: true)
                    if let listing = confidence.listing {
                        let details = [listing.year, listing.denomination, listing.perforation]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        if !listing.description.isEmpty || !details.isEmpty {
                            Divider()
                            Text("StampManage catalog").font(.subheadline.bold())
                            VStack(alignment: .leading, spacing: 5) {
                                if !listing.description.isEmpty { Text(verbatim: listing.description) }
                                if !details.isEmpty {
                                    Text(verbatim: details).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Scott number confidence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var explanation: Text {
        switch confidence.reason {
        case .photoAndCatalog:
            Text("The catalog photo matches your stamp, and the catalog lookup recommends this number.")
        case .photoOnly:
            Text("The closest catalog photo supports this number. The other details leave some uncertainty about the exact issue.")
        case .catalogOnly:
            Text("The catalog lookup recommends this number from the stamp details. There is no confirming photo match.")
        case .possible:
            Text("This number is a possible catalog match. The available details do not establish the exact issue.")
        case .checkPerforations:
            Text("Several stamps share this design. Measure the perforations to check which number applies.")
        case .checkPrinting:
            Text("Several printings share this design. Check the printing details to distinguish them.")
        case .similarIssue(let other):
            Text("Scott #\(other) is also a close match. Compare the issue dates, perforations and printing details.")
        case .differentPhoto(let other):
            Text("The closest catalog photo is for Scott #\(other). Compare the designs and any overprints before relying on this number.")
        case .differentRecommendation(let other):
            Text("The catalog lookup recommends Scott #\(other) instead. Check the denomination and issue details.")
        case .valueConflict:
            Text("The value printed on the stamp differs from the catalog denomination for this number.")
        case .uncertainMarking:
            Text("The overprint or surcharge is uncertain for this number. Compare the added lettering and both the original and new values with the catalog.")
        case .insufficient:
            Text("The catalog has too little evidence to support this number. Check the country, denomination and design.")
        }
    }
}
