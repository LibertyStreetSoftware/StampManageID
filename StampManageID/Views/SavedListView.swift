import SwiftUI

struct SavedListView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""
    @State private var grouping: StampGrouping = .country

    private var filteredRecords: [StampRecord] {
        guard !searchText.isEmpty else { return appState.savedStamps }
        return appState.savedStamps.filter { record in
            let stamp = record.identification
            return [
                stamp.country,
                stamp.category,
                stamp.designSubject,
                stamp.shortDesc,
                stamp.denomination,
                stamp.year
            ].joined(separator: " ").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var groupedRecords: [(String, [StampRecord])] {
        let dictionary = Dictionary(grouping: filteredRecords) { record in
            switch grouping {
            case .country:
                return record.identification.country.isEmpty ? "Unknown Country" : record.identification.country
            case .countryAndCategory:
                let country = record.identification.country.isEmpty ? "Unknown Country" : record.identification.country
                let category = record.identification.category.isEmpty ? "Uncategorized" : record.identification.category
                return "\(country) - \(category)"
            case .topic:
                return record.identification.designSubject.isEmpty ? "Unknown Topic" : record.identification.designSubject
            }
        }
        return dictionary.keys.sorted().map { ($0, dictionary[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 16) {
                    topBar

                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Search stamps", text: $searchText)
                            .textInputAutocapitalization(.never)
                    }
                    .font(.title2)
                    .padding(.horizontal, 18)
                    .frame(height: 62)
                    .background(Color.stampPanel)
                    .clipShape(Capsule())
                    .padding(.horizontal, 20)

                    Picker("Group By", selection: $grouping) {
                        ForEach(StampGrouping.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)

                    if groupedRecords.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 22) {
                                ForEach(groupedRecords, id: \.0) { title, records in
                                    VStack(alignment: .leading, spacing: 12) {
                                        Text(title)
                                            .font(.headline)
                                            .foregroundStyle(.white.opacity(0.8))
                                            .padding(.horizontal, 6)

                                        VStack(spacing: 0) {
                                            ForEach(records) { record in
                                                NavigationLink {
                                                    StampDetailView(record: record)
                                                } label: {
                                                    SavedStampRow(record: record)
                                                }
                                                .buttonStyle(.plain)

                                                if record.id != records.last?.id {
                                                    Divider()
                                                        .background(.white.opacity(0.18))
                                                        .padding(.leading, 116)
                                                }
                                            }
                                        }
                                        .padding(.vertical, 14)
                                        .background(Color.stampPanel)
                                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                        }
                    }

                    Text("\(filteredRecords.count) stamps - \(grouping.rawValue)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                appState.refreshSavedStamps()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {} label: {
                Image(systemName: "chevron.left")
            }
            .disabled(true)

            Button {} label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .disabled(true)

            Text("Collection")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity)

            NavigationLink {
                ScanView()
            } label: {
                Image(systemName: "plus")
            }
        }
        .font(.system(size: 28, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .background(Color(red: 0.18, green: 0.39, blue: 0.50))
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "postage")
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

private struct SavedStampRow: View {
    let record: StampRecord

    var body: some View {
        HStack(spacing: 18) {
            StampThumbnail(image: ImageStorage.load(path: record.obverseImagePath))

            VStack(alignment: .leading, spacing: 7) {
                Text(record.identification.rowTitle)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Text(record.identification.subtitle)
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)

                Text(record.identification.condition.isEmpty ? "Qty 1" : "Qty 1 - \(record.identification.condition)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white.opacity(0.35))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }
}

private extension StampIdentification {
    var rowTitle: String {
        let yearPrefix = year.isEmpty ? "" : "\(year) "
        let title = shortDesc.isEmpty ? designSubject : shortDesc
        return yearPrefix + (title.isEmpty ? "Unidentified stamp" : title)
    }
}

