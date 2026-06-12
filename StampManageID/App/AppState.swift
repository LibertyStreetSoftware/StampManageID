import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var savedStamps: [StampRecord] = []
    @Published var databaseStatus = "Not loaded"

    let database = StampDatabase()

    func prepareDatabase() {
        do {
            try database.prepare()
            databaseStatus = "Ready"
            refreshSavedStamps()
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

    func save(identification: StampIdentification, obverse: UIImage?, reverse: UIImage?, rawResponse: String) throws {
        try database.save(identification: identification, obverse: obverse, reverse: reverse, rawResponse: rawResponse)
        refreshSavedStamps()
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
}
