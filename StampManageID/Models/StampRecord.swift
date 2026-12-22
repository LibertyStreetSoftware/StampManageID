import Foundation

enum StampPhotoSide {
    case front, back
}

struct StampRecord: Identifiable, Hashable {
    let id: Int
    let recordGUID: String
    let albumID: String
    let albumPage: Int
    let xColumn: Int
    let yRow: Int
    let createdAt: String
    let updatedAt: String
    let obverseImagePath: String
    let reverseImagePath: String
    let identification: StampIdentification
    let rawAIResponse: String

    func imagePath(for side: StampPhotoSide) -> String {
        side == .front ? obverseImagePath : reverseImagePath
    }
}

// Keep the queue order independent of the collection's sort order. A review keeps
// its row ID when the collector saves it and it gains a database record ID.
struct IdentifiedBatch: Codable, Equatable {
    struct Row: Codable, Equatable {
        let id: UUID
        let recordID: StampRecord.ID?
    }

    let collectionID: Int
    var rows: [Row]
    var selectedID: UUID?

    private static func key(for collectionID: Int) -> String {
        "identifiedBatch.v2.\(collectionID)"
    }

    // Move the previous single batch without changing row IDs or copying review photos.
    static func migrateLegacyBatch() -> Int? {
        let defaults = UserDefaults.standard
        let legacyKey = "identifiedBatch.v1"
        guard let data = defaults.data(forKey: legacyKey),
              let batch = try? PropertyListDecoder().decode(Self.self, from: data) else { return nil }
        let destination = key(for: batch.collectionID)
        if defaults.data(forKey: destination) == nil {
            defaults.set(data, forKey: destination)
        }
        defaults.removeObject(forKey: legacyKey)
        return batch.collectionID
    }

    static func load(for collectionID: Int) -> Self? {
        guard let data = UserDefaults.standard.data(forKey: key(for: collectionID)),
              let batch = try? PropertyListDecoder().decode(Self.self, from: data),
              batch.collectionID == collectionID else { return nil }
        return batch
    }

    static func reviewURL(for id: UUID) -> URL {
        URL.applicationSupportDirectory.appending(path: "BatchReviews/\(id.uuidString).plist")
    }

    static func store(_ batch: Self?, replacing previous: Self?) {
        guard batch != previous, let id = batch?.collectionID ?? previous?.collectionID else { return }
        if let batch {
            guard let data = try? PropertyListEncoder().encode(batch) else { return }
            UserDefaults.standard.set(data, forKey: key(for: id))
        } else {
            UserDefaults.standard.removeObject(forKey: key(for: id))
        }

        // Only unsaved reviews own files. Never remove a collection photo here.
        guard let previous, previous.collectionID == id, previous.rows != batch?.rows else { return }
        let retained = Set(batch?.rows.filter { $0.recordID == nil }.map(\.id) ?? [])
        for row in previous.rows where row.recordID == nil && !retained.contains(row.id) {
            try? FileManager.default.removeItem(at: reviewURL(for: row.id))
        }
    }

    mutating func removeMissingRecords(available: Set<StampRecord.ID>) {
        let index = rows.firstIndex { $0.id == selectedID }
        rows.removeAll { row in row.recordID.map { !available.contains($0) } ?? false }
        if let index, !rows.contains(where: { $0.id == selectedID }) {
            selectedID = rows.isEmpty ? nil : rows[min(index, rows.count - 1)].id
        }
    }
}

struct DailyStampStats: Equatable {
    let stampsEntered: Int
    let dailyValue: Decimal

    static let empty = DailyStampStats(stampsEntered: 0, dailyValue: .zero)
}

struct DailyStampEntry: Identifiable, Equatable {
    let day: Date
    let stampsEntered: Int
    let dailyValue: Decimal

    var id: Date { day }
}

enum StampGrouping: String, CaseIterable, Identifiable {
    case country = "Country"
    case countryAndCategory = "Category"
    case topic = "Topic"

    var id: String { rawValue }
}
