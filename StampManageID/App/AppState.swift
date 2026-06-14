import SwiftUI

enum AppTab: Hashable {
    case browse
    case identification
    case bulkIdentification
    case reports
    case settings
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .browse
    @Published var identificationResetRequest = 0
    @Published var bulkPhotoSelectionRequest = 0
    @Published var savedStampNavigationRequestID: Int?
    @Published var savedStamps: [StampRecord] = []
    @Published var countryNames: [String] = []
    @Published var databaseStatus = "Not loaded"

    let database = StampDatabase()

    func prepareDatabase() {
        do {
            try database.prepare()
            databaseStatus = "Ready"
            refreshSavedStamps()
            refreshCountryNames()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func refreshSavedStamps() {
        do {
            savedStamps = try database.fetchStamps()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func refreshCountryNames() {
        do {
            countryNames = try database.fetchCountryNames()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func updateCountry(for record: StampRecord, to country: String) throws {
        try database.updateStampCountry(id: record.id, country: country)
        refreshSavedStamps()
    }

    func updateTopics(for record: StampRecord, to topics: [String]) throws {
        try database.updateStampTopics(id: record.id, topics: topics)
        refreshSavedStamps()
    }

    @discardableResult
    func save(identification: StampIdentification, obverse: UIImage?, reverse: UIImage?, rawResponse: String) throws -> Int {
        let recordID = try database.save(identification: identification, obverse: obverse, reverse: reverse, rawResponse: rawResponse)
        refreshSavedStamps()
        return recordID
    }

    func showSavedStamp(id: Int) {
        selectedTab = .browse
        savedStampNavigationRequestID = id
    }

    func resetIdentificationForNewCapture() {
        identificationResetRequest += 1
    }

    func requestBulkPhotoSelection() {
        bulkPhotoSelectionRequest += 1
    }

    func delete(records: [StampRecord]) throws {
        let ids = Set(records.map(\.id))
        try database.deleteStamps(ids: ids)

        for record in records {
            ImageStorage.delete(path: record.obverseImagePath)
            ImageStorage.delete(path: record.reverseImagePath)
        }

        refreshSavedStamps()
    }

    func resetDatabase() throws {
        let recordsToDelete = savedStamps
        try database.deleteAllStamps()

        for record in recordsToDelete {
            ImageStorage.delete(path: record.obverseImagePath)
            ImageStorage.delete(path: record.reverseImagePath)
        }

        refreshSavedStamps()
    }
}
