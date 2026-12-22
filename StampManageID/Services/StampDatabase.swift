import Foundation
import SQLite3
import UIKit

struct StampCollection: Identifiable, Equatable {
    let id: Int
    let name: String
}

struct StampAlbum: Identifiable, Hashable {
    let id: String
    let description: String
    let brandName: String
    let notes: String
    let manufacturer: String
    let image1Path: String
    let image2Path: String

    var displayTitle: String {
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDescription.isEmpty {
            return trimmedDescription
        }

        let trimmedBrand = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedBrand.isEmpty ? String(localized: "Untitled Album") : trimmedBrand
    }
}

enum StampDatabaseError: LocalizedError {
    case bundledDatabaseMissing
    case openFailed
    case executeFailed(String)
    case prepareFailed(String)

    var errorDescription: String? {
        switch self {
        case .bundledDatabaseMissing:
            return String(localized: "The bundled stampdata.db file could not be found.")
        case .openFailed:
            return String(localized: "The stamp database could not be opened.")
        case .executeFailed(let message), .prepareFailed(let message):
            return message
        }
    }
}

final class StampDatabase {
    private var db: OpaquePointer?

    var databaseURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("stampdata.db")
    }

    func prepare() throws {
        if !FileManager.default.fileExists(atPath: databaseURL.path) {
            guard let bundled = Bundle.main.url(forResource: "stampdata", withExtension: "db") else {
                throw StampDatabaseError.bundledDatabaseMissing
            }
            try FileManager.default.copyItem(at: bundled, to: databaseURL)
        }

        if sqlite3_open(databaseURL.path, &db) != SQLITE_OK {
            throw StampDatabaseError.openFailed
        }
        try createStampsTableIfNeeded()
        try createCollectionsTableIfNeeded()
        try createStampAlbumsTableIfNeeded()
        try migrateStampAlbumsTableIfNeeded()
        try ensureDefaultStampCollection()
        try migrateStampsTableIfNeeded()
        try createStampsByDayTableIfNeeded()
    }

    func save(
        identification: StampIdentification,
        collectionID: Int,
        obverse: UIImage?,
        obverseImageURL: URL? = nil,
        reverse: UIImage?,
        rawResponse: String
    ) throws -> Int {
        try ensureOpen()
        let recordGUID = UUID().uuidString
        let obversePath: String
        if let obverseImageURL {
            obversePath = try ImageStorage.saveExistingImageFile(at: obverseImageURL, named: "\(recordGUID)-obverse")
        } else {
            obversePath = try ImageStorage.save(obverse, named: "\(recordGUID)-obverse")
        }
        let reversePath = try ImageStorage.save(reverse, named: "\(recordGUID)-reverse")
        let now = ISO8601DateFormatter().string(from: Date())

        let sql = """
        INSERT INTO stamps (
            record_guid, collectionid, albumID, created_at, updated_at, obverse_image_path, reverse_image_path, raw_ai_response,
            is_postal_stationery, category, stamp_category, country, issuer_type, denomination, year, color,
            design_subject, format, perforation, watermark, printing_method, is_used,
            cancel_type, centering, faults, grading_service, certification_number,
            condition_comments, plate_number, variety, text_on_stamp, asking_price,
            estimated_value, short_desc, rarity, historical_notes, interesting_facts, condition,
            designers, stamp_size_mm, gum_type, topic1, topic2, topic3, AlbumPage, xColumn, yRow, localizations_json, personal_notes,
            scott_number, michel_number, gibbons_number, hinge_condition, manual_hinge_condition
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(recordGUID, to: statement, at: &index)
        bind(collectionID, to: statement, at: &index)
        bind("", to: statement, at: &index)
        bind(now, to: statement, at: &index)
        bind(now, to: statement, at: &index)
        bind(obversePath, to: statement, at: &index)
        bind(reversePath, to: statement, at: &index)
        bind(rawResponse, to: statement, at: &index)
        bind(identification.isPostalStationery, to: statement, at: &index)
        bind(identification.category, to: statement, at: &index)
        bind(identification.stampCategory, to: statement, at: &index)
        bind(identification.country, to: statement, at: &index)
        bind(identification.issuerType, to: statement, at: &index)
        bind(identification.denomination, to: statement, at: &index)
        bind(identification.year, to: statement, at: &index)
        bind(identification.color, to: statement, at: &index)
        bind(identification.designSubject, to: statement, at: &index)
        bind(identification.format, to: statement, at: &index)
        bind(identification.perforation, to: statement, at: &index)
        bind(identification.watermark, to: statement, at: &index)
        bind(identification.printingMethod, to: statement, at: &index)
        bind(identification.isUsed, to: statement, at: &index)
        bind(identification.cancelType, to: statement, at: &index)
        bind(identification.centering, to: statement, at: &index)
        bind(identification.faults, to: statement, at: &index)
        bind(identification.gradingService, to: statement, at: &index)
        bind(identification.certificationNumber, to: statement, at: &index)
        bind(identification.conditionComments, to: statement, at: &index)
        bind(identification.plateNumber, to: statement, at: &index)
        bind(identification.variety, to: statement, at: &index)
        bind(identification.textOnStamp, to: statement, at: &index)
        bind(identification.askingPrice, to: statement, at: &index)
        bind(identification.estimatedValue, to: statement, at: &index)
        bind(identification.shortDesc, to: statement, at: &index)
        bind(identification.rarity, to: statement, at: &index)
        bind(identification.historicalNotes, to: statement, at: &index)
        bind(identification.interestingFacts, to: statement, at: &index)
        bind(identification.condition, to: statement, at: &index)
        bind(identification.designers, to: statement, at: &index)
        bind(identification.stampSizeMM, to: statement, at: &index)
        bind(identification.gumType, to: statement, at: &index)
        bind(identification.topic1, to: statement, at: &index)
        bind(identification.topic2, to: statement, at: &index)
        bind(identification.topic3, to: statement, at: &index)
        bind(1, to: statement, at: &index)
        bind(1, to: statement, at: &index)
        bind(1, to: statement, at: &index)
        bind(Self.localizationJSON(for: identification.localizations), to: statement, at: &index)
        bind(identification.personalNotes, to: statement, at: &index)
        bind(identification.scottNumber ?? "", to: statement, at: &index)
        bind(identification.michelNumber ?? "", to: statement, at: &index)
        bind(identification.gibbonsNumber ?? "", to: statement, at: &index)
        bind(reversePath.isEmpty ? "" : identification.hingeCondition?.rawValue ?? "", to: statement, at: &index)
        bind(identification.manualHingeCondition, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        let insertedID = Int(sqlite3_last_insert_rowid(db))
        try incrementDailyStats(by: CurrencyValueService.decimalValue(from: identification.estimatedValue))
        return insertedID
    }

    func fetchStamps(collectionID: Int) throws -> [StampRecord] {
        try ensureOpen()
        let sql = """
        SELECT id, record_guid, albumID, created_at, updated_at, obverse_image_path, reverse_image_path, raw_ai_response,
               is_postal_stationery, category, stamp_category, country, issuer_type, denomination, year, color,
               design_subject, format, perforation, watermark, printing_method, is_used,
               cancel_type, centering, faults, grading_service, certification_number,
               condition_comments, plate_number, variety, text_on_stamp, asking_price,
               estimated_value, short_desc, rarity, historical_notes, interesting_facts, condition,
               designers, stamp_size_mm, gum_type, topic1, topic2, topic3, AlbumPage, xColumn, yRow, localizations_json, personal_notes,
               scott_number, michel_number, gibbons_number, hinge_condition, manual_hinge_condition
        FROM stamps
        WHERE collectionid = ?
        ORDER BY datetime(created_at) DESC;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(collectionID, to: statement, at: &index)

        var records: [StampRecord] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let identification = StampIdentification(
                isPostalStationery: bool(statement, 8),
                category: text(statement, 9),
                stampCategory: text(statement, 10),
                country: text(statement, 11),
                issuerType: text(statement, 12),
                scottNumber: text(statement, 49).isEmpty ? nil : text(statement, 49),
                michelNumber: text(statement, 50).isEmpty ? nil : text(statement, 50),
                gibbonsNumber: text(statement, 51).isEmpty ? nil : text(statement, 51),
                denomination: text(statement, 13),
                year: text(statement, 14),
                color: text(statement, 15),
                designSubject: text(statement, 16),
                format: text(statement, 17),
                perforation: text(statement, 18),
                watermark: text(statement, 19),
                printingMethod: text(statement, 20),
                isUsed: bool(statement, 21),
                cancelType: text(statement, 22),
                centering: text(statement, 23),
                faults: text(statement, 24),
                gradingService: text(statement, 25),
                certificationNumber: text(statement, 26),
                conditionComments: text(statement, 27),
                plateNumber: text(statement, 28),
                variety: text(statement, 29),
                textOnStamp: text(statement, 30),
                askingPrice: text(statement, 31),
                estimatedValue: text(statement, 32),
                shortDesc: text(statement, 33),
                rarity: Int(sqlite3_column_int(statement, 34)),
                historicalNotes: text(statement, 35),
                interestingFacts: text(statement, 36),
                condition: text(statement, 37),
                designers: text(statement, 38),
                stampSizeMM: text(statement, 39),
                gumType: text(statement, 40),
                hingeCondition: HingeCondition(rawValue: text(statement, 52)),
                manualHingeCondition: text(statement, 53),
                topic1: text(statement, 41),
                topic2: text(statement, 42),
                topic3: text(statement, 43),
                personalNotes: text(statement, 48),
                localizations: Self.decodeLocalizations(from: text(statement, 47))
            )

            records.append(
                StampRecord(
                    id: Int(sqlite3_column_int64(statement, 0)),
                    recordGUID: text(statement, 1),
                    albumID: text(statement, 2),
                    albumPage: Int(sqlite3_column_int(statement, 44)),
                    xColumn: Int(sqlite3_column_int(statement, 45)),
                    yRow: Int(sqlite3_column_int(statement, 46)),
                    createdAt: text(statement, 3),
                    updatedAt: text(statement, 4),
                    obverseImagePath: text(statement, 5),
                    reverseImagePath: text(statement, 6),
                    identification: identification,
                    rawAIResponse: text(statement, 7)
                )
            )
        }

        return records
    }

    func fetchStampCollections() throws -> [StampCollection] {
        try ensureOpen()
        let sql = """
        SELECT CollectionID, CollectionName
        FROM Collections
        WHERE Type = 1
        ORDER BY CollectionName COLLATE NOCASE, CollectionID;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var collections: [StampCollection] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let id = Int(sqlite3_column_int64(statement, 0))
            let name = text(statement, 1).trimmingCharacters(in: .whitespacesAndNewlines)
            collections.append(StampCollection(id: id, name: name.isEmpty ? "Untitled Collection" : name))
        }
        return collections
    }

    func fetchStampAlbums() throws -> [StampAlbum] {
        try ensureOpen()
        try ensureStampAlbumsSchema()
        let sql = """
        SELECT AlbumID, AlbumDescription, AlbumBrandName, Notes, AlbumManufacturer, Image1Path, Image2Path
        FROM StampAlbums
        ORDER BY AlbumDescription COLLATE NOCASE, AlbumBrandName COLLATE NOCASE, AlbumID;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var albums: [StampAlbum] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            albums.append(
                StampAlbum(
                    id: text(statement, 0),
                    description: text(statement, 1),
                    brandName: text(statement, 2),
                    notes: text(statement, 3),
                    manufacturer: text(statement, 4),
                    image1Path: text(statement, 5),
                    image2Path: text(statement, 6)
                )
            )
        }
        return albums
    }

    @discardableResult
    func createStampAlbum(description: String, image1: UIImage?, image2: UIImage?) throws -> StampAlbum {
        try ensureOpen()
        try ensureStampAlbumsSchema()
        let albumID = UUID().uuidString
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let image1Path = try ImageStorage.save(image1, named: "\(albumID)-album-1")
        let image2Path = try ImageStorage.save(image2, named: "\(albumID)-album-2")
        let sql = """
        INSERT INTO StampAlbums (AlbumID, AlbumDescription, AlbumBrandName, Notes, AlbumManufacturer, Image1Path, Image2Path)
        VALUES (?, ?, '', '', '', ?, ?);
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(albumID, to: statement, at: &index)
        bind(trimmedDescription.isEmpty ? "Untitled Album" : trimmedDescription, to: statement, at: &index)
        bind(image1Path, to: statement, at: &index)
        bind(image2Path, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            ImageStorage.delete(path: image1Path)
            ImageStorage.delete(path: image2Path)
            throw StampDatabaseError.executeFailed(lastError)
        }

        return StampAlbum(
            id: albumID,
            description: trimmedDescription.isEmpty ? "Untitled Album" : trimmedDescription,
            brandName: "",
            notes: "",
            manufacturer: "",
            image1Path: image1Path,
            image2Path: image2Path
        )
    }

    @discardableResult
    func createStampCollection(named name: String) throws -> StampCollection {
        try ensureOpen()
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let collectionName = trimmedName.isEmpty ? "New Collection" : trimmedName
        let now = ISO8601DateFormatter().string(from: Date())
        let sql = """
        INSERT INTO Collections (CollectionName, Comments, Type, Author, DateCreated)
        VALUES (?, '', 1, '', ?);
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(collectionName, to: statement, at: &index)
        bind(now, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        return StampCollection(id: Int(sqlite3_last_insert_rowid(db)), name: collectionName)
    }

    func fetchCountryNames() throws -> [String] {
        // App updates can refresh the country picker without replacing the user's collection.
        if let names = StampCatalog.countryNames() { return names }
        try ensureOpen()
        let sql = """
        SELECT CountryName
        FROM Countries
        WHERE CountryName IS NOT NULL AND trim(CountryName) != ''
        ORDER BY CountryName COLLATE NOCASE;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var countries: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            countries.append(text(statement, 0))
        }
        return countries
    }

    func fetchDailyStats() throws -> DailyStampStats {
        try ensureOpen()
        let today = Self.dayString(from: Date())
        try ensureDailyStatsRow(for: today)

        let sql = "SELECT stampsentered, daliyvalue FROM stampsbyday WHERE day = ? LIMIT 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(today, to: statement, at: &index)

        let tableStats: DailyStampStats
        if sqlite3_step(statement) == SQLITE_ROW {
            tableStats = DailyStampStats(
                stampsEntered: Int(sqlite3_column_int(statement, 0)),
                dailyValue: Decimal(sqlite3_column_double(statement, 1))
            )
        } else {
            tableStats = .empty
        }

        let stampStats = try fetchStampEntriesGroupedByDay(startKey: today, endKey: today)[today] ?? .empty
        return bestAvailableStats(tableStats, stampStats)
    }

    func fetchDailyStatsForLastSevenDays() throws -> [DailyStampEntry] {
        try ensureOpen()

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let startDay = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let startKey = Self.dayString(from: startDay)
        let endKey = Self.dayString(from: today)

        let sql = """
        SELECT day, stampsentered, daliyvalue
        FROM stampsbyday
        WHERE day >= ? AND day <= ?
        ORDER BY day ASC;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(startKey, to: statement, at: &index)
        bind(endKey, to: statement, at: &index)

        var storedEntries: [String: DailyStampStats] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let dayKey = text(statement, 0)
            let current = storedEntries[dayKey] ?? .empty
            let rowStats = DailyStampStats(
                stampsEntered: Int(sqlite3_column_int(statement, 1)),
                dailyValue: Decimal(sqlite3_column_double(statement, 2))
            )
            storedEntries[dayKey] = DailyStampStats(
                stampsEntered: current.stampsEntered + rowStats.stampsEntered,
                dailyValue: current.dailyValue + rowStats.dailyValue
            )
        }

        let stampEntries = try fetchStampEntriesGroupedByDay(startKey: startKey, endKey: endKey)

        return (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else {
                return nil
            }
            let dayKey = Self.dayString(from: day)
            let tableStats = storedEntries[dayKey] ?? .empty
            let stampStats = stampEntries[dayKey] ?? .empty
            let stats = bestAvailableStats(tableStats, stampStats)
            return DailyStampEntry(
                day: day,
                stampsEntered: stats.stampsEntered,
                dailyValue: stats.dailyValue
            )
        }
    }

    private func fetchStampEntriesGroupedByDay(startKey: String, endKey: String) throws -> [String: DailyStampStats] {
        let sql = "SELECT created_at, estimated_value FROM stamps;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        let isoFormatter = ISO8601DateFormatter()
        var grouped: [String: DailyStampStats] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            let createdAt = text(statement, 0)
            guard let createdDate = isoFormatter.date(from: createdAt) else { continue }

            let dayKey = Self.dayString(from: createdDate)
            guard dayKey >= startKey && dayKey <= endKey else { continue }

            let current = grouped[dayKey] ?? .empty
            grouped[dayKey] = DailyStampStats(
                stampsEntered: current.stampsEntered + 1,
                dailyValue: current.dailyValue + CurrencyValueService.decimalValue(from: text(statement, 1))
            )
        }

        return grouped
    }

    private func bestAvailableStats(_ tableStats: DailyStampStats, _ stampStats: DailyStampStats) -> DailyStampStats {
        // Recalculate from the stamp records whenever possible so legacy USD
        // values use the device currency instead of stale stored totals.
        if stampStats.stampsEntered > 0 {
            return stampStats
        }
        return tableStats
    }

    func resetDailyStats() throws {
        try ensureOpen()
        let today = Self.dayString(from: Date())
        try ensureDailyStatsRow(for: today)

        let sql = "UPDATE stampsbyday SET stampsentered = 0, daliyvalue = 0 WHERE day = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(today, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func deleteAllDailyStats() throws {
        try ensureOpen()
        let sql = "DELETE FROM stampsbyday;"

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        try ensureDailyStatsRow(for: Self.dayString(from: Date()))
    }

    func updateStamp(
        id: Int,
        identification: StampIdentification,
        reverseImagePath: String? = nil
    ) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let reverseClause = reverseImagePath == nil ? "" : ", reverse_image_path = ?"
        let sql = """
        UPDATE stamps SET
            is_postal_stationery = ?, category = ?, stamp_category = ?, country = ?, issuer_type = ?,
            denomination = ?, year = ?, color = ?, design_subject = ?, format = ?,
            perforation = ?, watermark = ?, printing_method = ?, is_used = ?, cancel_type = ?,
            centering = ?, faults = ?, grading_service = ?, certification_number = ?, condition_comments = ?,
            plate_number = ?, variety = ?, text_on_stamp = ?, asking_price = ?, estimated_value = ?,
            short_desc = ?, rarity = ?, historical_notes = ?, interesting_facts = ?, condition = ?,
            designers = ?, stamp_size_mm = ?, gum_type = ?, topic1 = ?, topic2 = ?, topic3 = ?,
            personal_notes = ?, scott_number = ?, michel_number = ?, gibbons_number = ?, hinge_condition = ?,
            manual_hinge_condition = ?,
            localizations_json = ?, updated_at = ?\(reverseClause)
        WHERE id = ?;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(identification.isPostalStationery, to: statement, at: &index)
        bind(identification.category, to: statement, at: &index)
        bind(identification.stampCategory, to: statement, at: &index)
        bind(identification.country, to: statement, at: &index)
        bind(identification.issuerType, to: statement, at: &index)
        bind(identification.denomination, to: statement, at: &index)
        bind(identification.year, to: statement, at: &index)
        bind(identification.color, to: statement, at: &index)
        bind(identification.designSubject, to: statement, at: &index)
        bind(identification.format, to: statement, at: &index)
        bind(identification.perforation, to: statement, at: &index)
        bind(identification.watermark, to: statement, at: &index)
        bind(identification.printingMethod, to: statement, at: &index)
        bind(identification.isUsed, to: statement, at: &index)
        bind(identification.cancelType, to: statement, at: &index)
        bind(identification.centering, to: statement, at: &index)
        bind(identification.faults, to: statement, at: &index)
        bind(identification.gradingService, to: statement, at: &index)
        bind(identification.certificationNumber, to: statement, at: &index)
        bind(identification.conditionComments, to: statement, at: &index)
        bind(identification.plateNumber, to: statement, at: &index)
        bind(identification.variety, to: statement, at: &index)
        bind(identification.textOnStamp, to: statement, at: &index)
        bind(identification.askingPrice, to: statement, at: &index)
        bind(identification.estimatedValue, to: statement, at: &index)
        bind(identification.shortDesc, to: statement, at: &index)
        bind(identification.rarity, to: statement, at: &index)
        bind(identification.historicalNotes, to: statement, at: &index)
        bind(identification.interestingFacts, to: statement, at: &index)
        bind(identification.condition, to: statement, at: &index)
        bind(identification.designers, to: statement, at: &index)
        bind(identification.stampSizeMM, to: statement, at: &index)
        bind(identification.gumType, to: statement, at: &index)
        bind(identification.topic1, to: statement, at: &index)
        bind(identification.topic2, to: statement, at: &index)
        bind(identification.topic3, to: statement, at: &index)
        bind(identification.personalNotes, to: statement, at: &index)
        bind(identification.scottNumber ?? "", to: statement, at: &index)
        bind(identification.michelNumber ?? "", to: statement, at: &index)
        bind(identification.gibbonsNumber ?? "", to: statement, at: &index)
        bind(reverseImagePath == "" ? "" : identification.hingeCondition?.rawValue ?? "", to: statement, at: &index)
        bind(identification.manualHingeCondition, to: statement, at: &index)
        bind(Self.localizationJSON(for: identification.localizations), to: statement, at: &index)
        bind(now, to: statement, at: &index)
        if let reverseImagePath {
            bind(reverseImagePath, to: statement, at: &index)
        }
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampImagePath(id: Int, side: StampPhotoSide, previousPath: String, newPath: String) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let column = side == .front ? "obverse_image_path" : "reverse_image_path"
        let clearHinge = side == .back ? ", hinge_condition = NULL" : ""
        let sql = """
        UPDATE stamps SET \(column) = ?\(clearHinge), updated_at = ?
        WHERE id = ? AND COALESCE(\(column), '') = ?;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(newPath, to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))
        index += 1
        bind(previousPath, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
        guard sqlite3_changes(db) == 1 else { throw CocoaError(.fileNoSuchFile) }
    }

    func updateHingeCondition(_ condition: HingeCondition, id: Int, reverseImagePath: String) throws {
        try ensureOpen()
        let sql = """
        UPDATE stamps SET hinge_condition = ?, updated_at = ?
        WHERE id = ? AND reverse_image_path = ?;
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(condition.rawValue, to: statement, at: &index)
        bind(ISO8601DateFormatter().string(from: Date()), to: statement, at: &index)
        bind(id, to: statement, at: &index)
        bind(reverseImagePath, to: statement, at: &index)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampPerforation(id: Int, perforation: String) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let sql = "UPDATE stamps SET perforation = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(perforation, to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampCentering(id: Int, centering: String, localizations: [String: [String: String]]) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        var updatedLocalizations = localizations
        for languageCode in updatedLocalizations.keys {
            updatedLocalizations[languageCode]?["centering"] = nil
        }
        let sql = "UPDATE stamps SET centering = ?, localizations_json = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(centering, to: statement, at: &index)
        bind(Self.localizationJSON(for: updatedLocalizations), to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampCountry(id: Int, country: String, localizations: [String: [String: String]]) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        var updatedLocalizations = localizations
        for languageCode in updatedLocalizations.keys {
            updatedLocalizations[languageCode]?["country"] = nil
        }
        let sql = "UPDATE stamps SET country = ?, localizations_json = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(country, to: statement, at: &index)
        bind(Self.localizationJSON(for: updatedLocalizations), to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampAlbumID(id: Int, albumID: String) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let sql = "UPDATE stamps SET albumID = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(albumID, to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampAlbumPosition(id: Int, albumPage: Int, xColumn: Int, yRow: Int) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let sql = "UPDATE stamps SET AlbumPage = ?, xColumn = ?, yRow = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(albumPage, to: statement, at: &index)
        bind(xColumn, to: statement, at: &index)
        bind(yRow, to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func updateStampTopics(id: Int, topics: [String]) throws {
        try ensureOpen()
        let now = ISO8601DateFormatter().string(from: Date())
        let compactTopics = Array(topics.prefix(3))
        let sql = "UPDATE stamps SET topic1 = ?, topic2 = ?, topic3 = ?, updated_at = ? WHERE id = ?;"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(compactTopics.indices.contains(0) ? compactTopics[0] : "", to: statement, at: &index)
        bind(compactTopics.indices.contains(1) ? compactTopics[1] : "", to: statement, at: &index)
        bind(compactTopics.indices.contains(2) ? compactTopics[2] : "", to: statement, at: &index)
        bind(now, to: statement, at: &index)
        sqlite3_bind_int64(statement, index, sqlite3_int64(id))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func deleteAllStamps() throws {
        try ensureOpen()
        let sql = "DELETE FROM stamps;"

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func deleteStamps(ids: Set<Int>) throws {
        try ensureOpen()
        guard !ids.isEmpty else { return }

        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        let sql = "DELETE FROM stamps WHERE id IN (\(placeholders));"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        for (offset, id) in ids.sorted().enumerated() {
            sqlite3_bind_int64(statement, Int32(offset + 1), sqlite3_int64(id))
        }

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    func deleteStamps(records: [StampRecord]) throws {
        try ensureOpen()
        guard !records.isEmpty else { return }

        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        do {
            try deleteStamps(ids: Set(records.map(\.id)))
            try decrementDailyStats(forDeleted: records)

            guard sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else {
                throw StampDatabaseError.executeFailed(lastError)
            }
        } catch {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw error
        }
    }

    func deleteStampCollection(collectionID: Int) throws -> [StampRecord] {
        try ensureOpen()
        let records = try fetchStamps(collectionID: collectionID)

        guard try stampCollectionCount() > 1 else {
            throw StampDatabaseError.executeFailed("At least one stamp collection must remain.")
        }

        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        do {
            try deleteStamps(collectionID: collectionID)
            try decrementDailyStats(forDeleted: records)
            try deleteCollectionRow(collectionID: collectionID)

            guard sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK else {
                throw StampDatabaseError.executeFailed(lastError)
            }

            return records
        } catch {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw error
        }
    }

    private func createStampsTableIfNeeded() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS stamps (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            record_guid TEXT,
            collectionid INTEGER,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            obverse_image_path TEXT,
            reverse_image_path TEXT,
            raw_ai_response TEXT,
            is_postal_stationery INTEGER DEFAULT 0,
            category TEXT,
            stamp_category TEXT,
            country TEXT,
            issuer_type TEXT,
            denomination TEXT,
            year TEXT,
            color TEXT,
            design_subject TEXT,
            format TEXT,
            perforation TEXT,
            watermark TEXT,
            printing_method TEXT,
            is_used INTEGER DEFAULT 0,
            cancel_type TEXT,
            centering TEXT,
            faults TEXT,
            grading_service TEXT,
            certification_number TEXT,
            condition_comments TEXT,
            plate_number TEXT,
            variety TEXT,
            text_on_stamp TEXT,
            asking_price TEXT,
            estimated_value TEXT,
            short_desc TEXT,
            rarity INTEGER DEFAULT 0,
            historical_notes TEXT,
            interesting_facts TEXT,
            condition TEXT,
            designers TEXT,
            stamp_size_mm TEXT,
            gum_type TEXT,
            topic1 TEXT,
            topic2 TEXT,
            topic3 TEXT,
            albumID TEXT,
            AlbumPage INTEGER DEFAULT 1,
            xColumn INTEGER DEFAULT 1,
            yRow INTEGER DEFAULT 1,
            localizations_json TEXT,
            personal_notes TEXT,
            scott_number TEXT,
            michel_number TEXT,
            gibbons_number TEXT,
            hinge_condition TEXT,
            manual_hinge_condition TEXT
        );
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func stampCollectionCount() throws -> Int {
        let sql = "SELECT COUNT(*) FROM Collections WHERE Type = 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    private func deleteStamps(collectionID: Int) throws {
        let sql = "DELETE FROM stamps WHERE collectionid = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int64(statement, 1, sqlite3_int64(collectionID))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func deleteCollectionRow(collectionID: Int) throws {
        let sql = "DELETE FROM Collections WHERE CollectionID = ? AND Type = 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int64(statement, 1, sqlite3_int64(collectionID))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        guard sqlite3_changes(db) > 0 else {
            throw StampDatabaseError.executeFailed("The selected collection could not be deleted.")
        }
    }

    private func createCollectionsTableIfNeeded() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS Collections (
            CollectionName TEXT,
            Comments TEXT,
            Type INTEGER,
            Author TEXT,
            DateCreated DATETIME,
            CollectionID INTEGER PRIMARY KEY
        );
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func createStampAlbumsTableIfNeeded() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS StampAlbums (
            AlbumID TEXT PRIMARY KEY,
            AlbumDescription TEXT,
            AlbumBrandName TEXT,
            Notes TEXT,
            AlbumManufacturer TEXT,
            Image1Path TEXT,
            Image2Path TEXT
        );
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func migrateStampAlbumsTableIfNeeded() throws {
        try migrateStampAlbumIDToTextIfNeeded()
        try addColumnIfNeeded(named: "Image1Path", definition: "TEXT", tableName: "StampAlbums")
        try addColumnIfNeeded(named: "Image2Path", definition: "TEXT", tableName: "StampAlbums")
    }

    private func ensureStampAlbumsSchema() throws {
        try createStampAlbumsTableIfNeeded()
        try migrateStampAlbumsTableIfNeeded()
    }

    private func migrateStampAlbumIDToTextIfNeeded() throws {
        let albumIDType = columnType("AlbumID", in: "StampAlbums").lowercased()
        guard !albumIDType.isEmpty, albumIDType != "text" else { return }

        let legacyTableName = "StampAlbums_legacy_\(UUID().uuidString.replacingOccurrences(of: "-", with: "_"))"
        let hasImage1Path = columnExists("Image1Path", in: "StampAlbums")
        let hasImage2Path = columnExists("Image2Path", in: "StampAlbums")
        let image1Expression = hasImage1Path ? "Image1Path" : "''"
        let image2Expression = hasImage2Path ? "Image2Path" : "''"
        let sql = """
        BEGIN IMMEDIATE TRANSACTION;
        ALTER TABLE StampAlbums RENAME TO \(legacyTableName);
        CREATE TABLE StampAlbums (
            AlbumID TEXT PRIMARY KEY,
            AlbumDescription TEXT,
            AlbumBrandName TEXT,
            Notes TEXT,
            AlbumManufacturer TEXT,
            Image1Path TEXT,
            Image2Path TEXT
        );
        INSERT INTO StampAlbums (AlbumID, AlbumDescription, AlbumBrandName, Notes, AlbumManufacturer, Image1Path, Image2Path)
        SELECT CAST(AlbumID AS TEXT), AlbumDescription, AlbumBrandName, Notes, AlbumManufacturer, \(image1Expression), \(image2Expression)
        FROM \(legacyTableName);
        DROP TABLE \(legacyTableName);
        COMMIT;
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func ensureDefaultStampCollection() throws {
        let countSQL = "SELECT COUNT(*) FROM Collections WHERE Type = 1;"
        var countStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, countSQL, -1, &countStatement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(countStatement) }

        let rowCount: Int
        if sqlite3_step(countStatement) == SQLITE_ROW {
            rowCount = Int(sqlite3_column_int(countStatement, 0))
        } else {
            rowCount = 0
        }

        guard rowCount == 0 else { return }
        _ = try createStampCollection(named: "My Collection")
    }

    private func defaultStampCollectionID() throws -> Int {
        let sql = """
        SELECT CollectionID
        FROM Collections
        WHERE Type = 1
        ORDER BY CollectionID
        LIMIT 1;
        """

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        if sqlite3_step(statement) == SQLITE_ROW {
            return Int(sqlite3_column_int64(statement, 0))
        }

        let collection = try createStampCollection(named: "My Collection")
        return collection.id
    }

    private func createStampsByDayTableIfNeeded() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS stampsbyday (
            day TEXT NOT NULL,
            stampsentered INTEGER NOT NULL DEFAULT 0,
            daliyvalue NUMERIC NOT NULL DEFAULT 0
        );
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }

        try migrateStampsByDayTableIfNeeded()
        try ensureDailyStatsRow(for: Self.dayString(from: Date()))
    }

    private func migrateStampsByDayTableIfNeeded() throws {
        if !columnExists("day", in: "stampsbyday") {
            let sql = "ALTER TABLE stampsbyday ADD COLUMN day TEXT;"
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw StampDatabaseError.executeFailed(lastError)
            }
        }

        let today = Self.dayString(from: Date())
        let sql = "UPDATE stampsbyday SET day = ? WHERE day IS NULL OR trim(day) = '';"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(today, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func ensureDailyStatsRow(for day: String) throws {
        let countSQL = "SELECT COUNT(*) FROM stampsbyday WHERE day = ?;"
        var countStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, countSQL, -1, &countStatement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(countStatement) }

        var countIndex: Int32 = 1
        bind(day, to: countStatement, at: &countIndex)

        let rowCount: Int
        if sqlite3_step(countStatement) == SQLITE_ROW {
            rowCount = Int(sqlite3_column_int(countStatement, 0))
        } else {
            rowCount = 0
        }

        guard rowCount == 0 else { return }

        let insertSQL = "INSERT INTO stampsbyday (day, stampsentered, daliyvalue) VALUES (?, 0, 0);"
        var insertStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStatement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(insertStatement) }

        var insertIndex: Int32 = 1
        bind(day, to: insertStatement, at: &insertIndex)

        guard sqlite3_step(insertStatement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func incrementDailyStats(by value: Decimal) throws {
        let today = Self.dayString(from: Date())
        try ensureDailyStatsRow(for: today)

        let sql = "UPDATE stampsbyday SET stampsentered = stampsentered + 1, daliyvalue = daliyvalue + ? WHERE day = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(value, to: statement, at: &index)
        bind(today, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func decrementDailyStats(forDeleted records: [StampRecord]) throws {
        let isoFormatter = ISO8601DateFormatter()
        var statsByDay: [String: DailyStampStats] = [:]

        for record in records {
            guard let createdDate = isoFormatter.date(from: record.createdAt) else { continue }
            let day = Self.dayString(from: createdDate)
            let current = statsByDay[day] ?? .empty
            statsByDay[day] = DailyStampStats(
                stampsEntered: current.stampsEntered + 1,
                dailyValue: current.dailyValue + CurrencyValueService.decimalValue(from: record.identification.estimatedValue)
            )
        }

        guard !statsByDay.isEmpty else { return }

        let sql = "UPDATE stampsbyday SET stampsentered = MAX(0, stampsentered - ?), daliyvalue = MAX(0, daliyvalue - ?) WHERE day = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        for (day, stats) in statsByDay {
            try ensureDailyStatsRow(for: day)
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)

            var index: Int32 = 1
            bind(stats.stampsEntered, to: statement, at: &index)
            bind(stats.dailyValue, to: statement, at: &index)
            bind(day, to: statement, at: &index)

            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw StampDatabaseError.executeFailed(lastError)
            }
        }
    }

    private func migrateStampsTableIfNeeded() throws {
        try addColumnIfNeeded(named: "record_guid", definition: "TEXT")
        try backfillRecordGUIDsIfNeeded()
        try addColumnIfNeeded(named: "stamp_category", definition: "TEXT")
        try addColumnIfNeeded(named: "topic1", definition: "TEXT")
        try addColumnIfNeeded(named: "topic2", definition: "TEXT")
        try addColumnIfNeeded(named: "topic3", definition: "TEXT")
        try addColumnIfNeeded(named: "designers", definition: "TEXT")
        try addColumnIfNeeded(named: "stamp_size_mm", definition: "TEXT")
        try addColumnIfNeeded(named: "gum_type", definition: "TEXT")
        try addColumnIfNeeded(named: "interesting_facts", definition: "TEXT")
        try addColumnIfNeeded(named: "collectionid", definition: "INTEGER")
        try addColumnIfNeeded(named: "albumID", definition: "TEXT")
        try addColumnIfNeeded(named: "AlbumPage", definition: "INTEGER DEFAULT 1")
        try addColumnIfNeeded(named: "xColumn", definition: "INTEGER DEFAULT 1")
        try addColumnIfNeeded(named: "yRow", definition: "INTEGER DEFAULT 1")
        try addColumnIfNeeded(named: "localizations_json", definition: "TEXT")
        try addColumnIfNeeded(named: "personal_notes", definition: "TEXT")
        try addColumnIfNeeded(named: "scott_number", definition: "TEXT")
        try addColumnIfNeeded(named: "michel_number", definition: "TEXT")
        try addColumnIfNeeded(named: "gibbons_number", definition: "TEXT")
        try addColumnIfNeeded(named: "hinge_condition", definition: "TEXT")
        try addColumnIfNeeded(named: "manual_hinge_condition", definition: "TEXT")
        try backfillAlbumPositionDefaultsIfNeeded()
        try backfillStampCollectionIDsIfNeeded()
    }

    private func backfillAlbumPositionDefaultsIfNeeded() throws {
        let sql = """
        UPDATE stamps
        SET AlbumPage = CASE WHEN AlbumPage IS NULL OR AlbumPage < 1 THEN 1 ELSE AlbumPage END,
            xColumn = CASE WHEN xColumn IS NULL OR xColumn < 1 THEN 1 ELSE xColumn END,
            yRow = CASE WHEN yRow IS NULL OR yRow < 1 THEN 1 ELSE yRow END;
        """

        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func backfillStampCollectionIDsIfNeeded() throws {
        let collectionID = try defaultStampCollectionID()
        let sql = "UPDATE stamps SET collectionid = ? WHERE collectionid IS NULL OR collectionid = 0;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        bind(collectionID, to: statement, at: &index)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func backfillRecordGUIDsIfNeeded() throws {
        let selectSQL = "SELECT id, obverse_image_path FROM stamps WHERE record_guid IS NULL OR trim(record_guid) = '';"
        var selectStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, selectSQL, -1, &selectStatement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(selectStatement) }

        var updates: [(id: Int64, guid: String)] = []
        while sqlite3_step(selectStatement) == SQLITE_ROW {
            let id = sqlite3_column_int64(selectStatement, 0)
            let imagePath = text(selectStatement, 1)
            updates.append((id: id, guid: recordGUID(from: imagePath)))
        }

        guard !updates.isEmpty else { return }

        let updateSQL = "UPDATE stamps SET record_guid = ? WHERE id = ?;"
        var updateStatement: OpaquePointer?
        guard sqlite3_prepare_v2(db, updateSQL, -1, &updateStatement, nil) == SQLITE_OK else {
            throw StampDatabaseError.prepareFailed(lastError)
        }
        defer { sqlite3_finalize(updateStatement) }

        for update in updates {
            sqlite3_reset(updateStatement)
            sqlite3_clear_bindings(updateStatement)
            sqlite3_bind_text(updateStatement, 1, update.guid, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_int64(updateStatement, 2, update.id)

            guard sqlite3_step(updateStatement) == SQLITE_DONE else {
                throw StampDatabaseError.executeFailed(lastError)
            }
        }
    }

    private func recordGUID(from imagePath: String) -> String {
        let fileName = URL(fileURLWithPath: imagePath)
            .deletingPathExtension()
            .lastPathComponent
        let suffix = "-obverse"

        if fileName.hasSuffix(suffix) {
            let candidate = String(fileName.dropLast(suffix.count))
            if UUID(uuidString: candidate) != nil {
                return candidate
            }
        }

        return UUID().uuidString
    }

    private func addColumnIfNeeded(named columnName: String, definition: String) throws {
        try addColumnIfNeeded(named: columnName, definition: definition, tableName: "stamps")
    }

    private func addColumnIfNeeded(named columnName: String, definition: String, tableName: String) throws {
        guard !columnExists(columnName, in: tableName) else { return }
        let sql = "ALTER TABLE \(tableName) ADD COLUMN \(columnName) \(definition);"
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw StampDatabaseError.executeFailed(lastError)
        }
    }

    private func columnExists(_ columnName: String, in tableName: String) -> Bool {
        let sql = "PRAGMA table_info(\(tableName));"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(statement) }

        while sqlite3_step(statement) == SQLITE_ROW {
            if text(statement, 1) == columnName {
                return true
            }
        }

        return false
    }

    private func columnType(_ columnName: String, in tableName: String) -> String {
        let sql = "PRAGMA table_info(\(tableName));"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return ""
        }
        defer { sqlite3_finalize(statement) }

        while sqlite3_step(statement) == SQLITE_ROW {
            if text(statement, 1) == columnName {
                return text(statement, 2)
            }
        }

        return ""
    }

    private func ensureOpen() throws {
        if db == nil {
            try prepare()
        }
    }

    private var lastError: String {
        if let db, let message = sqlite3_errmsg(db) {
            return String(cString: message)
        }
        return "Unknown SQLite error."
    }

    private func bind(_ value: String, to statement: OpaquePointer?, at index: inout Int32) {
        sqlite3_bind_text(statement, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        index += 1
    }

    private static func localizationJSON(for localizations: [String: [String: String]]) -> String {
        guard !localizations.isEmpty,
              let data = try? JSONEncoder().encode(localizations) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func decodeLocalizations(from json: String) -> [String: [String: String]] {
        guard let data = json.data(using: .utf8),
              let localizations = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        return localizations
    }

    private func bind(_ value: Bool, to statement: OpaquePointer?, at index: inout Int32) {
        sqlite3_bind_int(statement, index, value ? 1 : 0)
        index += 1
    }

    private func bind(_ value: Int, to statement: OpaquePointer?, at index: inout Int32) {
        sqlite3_bind_int(statement, index, Int32(value))
        index += 1
    }

    private func bind(_ value: Decimal, to statement: OpaquePointer?, at index: inout Int32) {
        sqlite3_bind_double(statement, index, NSDecimalNumber(decimal: value).doubleValue)
        index += 1
    }

    private func text(_ statement: OpaquePointer?, _ column: Int32) -> String {
        guard let cString = sqlite3_column_text(statement, column) else { return "" }
        return String(cString: cString)
    }

    private func bool(_ statement: OpaquePointer?, _ column: Int32) -> Bool {
        sqlite3_column_int(statement, column) != 0
    }

    private static func dayString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = .current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
