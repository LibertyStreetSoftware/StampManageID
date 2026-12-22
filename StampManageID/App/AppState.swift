import RevenueCat
import SwiftUI
import UIKit

enum AppTab: Hashable {
    case browse
    case identification
    case bulkIdentification
    case reports
    case settings
}

struct BrowseTopicSelectionRequest: Equatable {
    let id = UUID()
    let topic: String

    static func == (lhs: BrowseTopicSelectionRequest, rhs: BrowseTopicSelectionRequest) -> Bool {
        lhs.id == rhs.id
    }
}

struct BrowseCountrySelectionRequest: Equatable {
    let id = UUID()
    let country: String

    static func == (lhs: BrowseCountrySelectionRequest, rhs: BrowseCountrySelectionRequest) -> Bool {
        lhs.id == rhs.id
    }
}

enum StampReverseImageChange {
    case unchanged
    case set(UIImage)
    case remove
}

enum HingeCheckState: Equatable {
    case checking(UUID)
    case failed
}

struct BulkCapturedImagesRequest: Equatable {
    let id = UUID()
    let images: [UIImage]
    let identifyAll: Bool

    static func == (lhs: BulkCapturedImagesRequest, rhs: BulkCapturedImagesRequest) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .browse {
        didSet {
            if selectedTab != .browse, isBrowsingBatchStamp {
                batchNavigationIDs = nil
            }
        }
    }
    @Published var batchNavigationIDs: [StampRecord.ID]?
    private var activeBatch: IdentifiedBatch?
    var identifiedBatch: IdentifiedBatch? {
        get { activeBatch }
        set {
            guard newValue == nil || newValue?.collectionID == selectedCollectionID else { return }
            IdentifiedBatch.store(newValue, replacing: activeBatch)
            activeBatch = newValue
        }
    }
    var isBrowsingBatchStamp: Bool { batchNavigationIDs != nil }
    @Published var bulkCapturedImagesRequest: BulkCapturedImagesRequest?
    @Published var savedStampNavigationRequestID: Int?
    @Published var browseTopicSelectionRequest: BrowseTopicSelectionRequest?
    @Published var browseCountrySelectionRequest: BrowseCountrySelectionRequest?
    @Published var savedStamps: [StampRecord] = []
    @Published private(set) var hingeChecks: [Int: HingeCheckState] = [:]
    @Published var stampCollections: [StampCollection] = []
    @Published var stampAlbums: [StampAlbum] = []
    @Published var selectedCollectionID: Int? {
        didSet {
            guard selectedCollectionID != oldValue else { return }
            // Loading another collection must not replace or discard the previous batch.
            activeBatch = selectedCollectionID.flatMap { IdentifiedBatch.load(for: $0) }
            batchNavigationIDs = nil
            savedStampNavigationRequestID = nil
            UserDefaults.standard.set(selectedCollectionID, forKey: lastCollectionKey)
        }
    }
    @Published var dailyStampStats: DailyStampStats = .empty
    @Published var countryNames: [String] = []
    @Published var databaseStatus = String(localized: "Not loaded")
    @Published var subscriptionState: SubscriptionState = .notConfigured
    @Published var hasActiveSubscription = false
    @Published var subscriptionExpirationDate: Date?
    @Published private(set) var firstUseDate: Date
    @Published private(set) var currencyRatesRevision = 0

    let database = StampDatabase()
    private let subscriptionService = SubscriptionService()
    private let lastCollectionKey = "lastStampCollectionID"
    private let firstUseDateKey = "firstUseDate"
    private let lastSubscriptionExpirationDateKey = "lastSubscriptionExpirationDate"
    private let dailyStatsDateKey = "dailyStatsDate"
    private var dailyStatsResetTimer: Timer?
    private lazy var dailyStatsDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = .current
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    init() {
        let defaults = UserDefaults.standard
        if let storedFirstUseDate = defaults.object(forKey: firstUseDateKey) as? Date {
            firstUseDate = storedFirstUseDate
        } else {
            let now = Date()
            firstUseDate = now
            defaults.set(now, forKey: firstUseDateKey)
        }

        subscriptionExpirationDate = defaults.object(forKey: lastSubscriptionExpirationDateKey) as? Date
    }

    deinit {
        dailyStatsResetTimer?.invalidate()
    }

    var isIdentificationAccessAllowed: Bool {
        if hasActiveSubscription {
            return true
        }

        if let subscriptionExpirationDate {
            return Date() < subscriptionExpirationDate.addingTimeInterval(5 * 24 * 60 * 60)
        }

        return Date() < firstUseDate.addingTimeInterval(7 * 24 * 60 * 60)
    }

    func prepareDatabase() {
        do {
            try database.prepare()
            databaseStatus = String(localized: "Ready")
            refreshStampCollections()
            resetDailyStatsIfNeeded()
            refreshStampAlbums()
            refreshSavedStamps()
            refreshDailyStats()
            refreshCountryNames()
            scheduleDailyStatsReset()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func prepareSubscriptions() {
        guard subscriptionService.isConfigured else {
            subscriptionState = .notConfigured
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
            return
        }

        subscriptionService.configure()
        Task {
            await refreshSubscriptionStatus()
        }
    }

    func prepareCurrencyRates() {
        Task {
            do {
                try await CurrencyValueService.refreshExchangeRatesIfNeeded()
                currencyRatesRevision += 1
                refreshDailyStats()
            } catch {
                // Preserve original currency text when rates are unavailable.
            }
        }
    }

    func refreshSubscriptionStatus(forceRefresh: Bool = false) async {
        guard subscriptionService.isConfigured else {
            subscriptionState = .notConfigured
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
            return
        }

        subscriptionState = .checking
        do {
            let customerInfo = try await subscriptionService.customerInfo(
                fetchPolicy: forceRefresh ? .fetchCurrent : .default
            )
            hasActiveSubscription = subscriptionService.hasActiveEntitlement(in: customerInfo)
            updateSubscriptionExpirationDate(from: customerInfo)
            subscriptionState = hasActiveSubscription ? .active : .inactive
        } catch {
            // A failed manual refresh isn't evidence that the user's access ended.
            if !forceRefresh {
                hasActiveSubscription = false
                subscriptionExpirationDate = nil
            }
            subscriptionState = .failed(error.localizedDescription)
        }
    }

    func restorePurchases() async {
        guard subscriptionService.isConfigured else {
            subscriptionState = .notConfigured
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
            return
        }

        subscriptionState = .checking
        do {
            let customerInfo = try await subscriptionService.restorePurchases()
            hasActiveSubscription = subscriptionService.hasActiveEntitlement(in: customerInfo)
            subscriptionExpirationDate = hasActiveSubscription ? subscriptionService.expirationDate(in: customerInfo) : nil
            subscriptionState = hasActiveSubscription ? .active : .inactive
        } catch {
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
            subscriptionState = .failed(error.localizedDescription)
        }
    }

    private func updateSubscriptionExpirationDate(from customerInfo: CustomerInfo) {
        if let expirationDate = subscriptionService.expirationDate(in: customerInfo) {
            subscriptionExpirationDate = expirationDate
            UserDefaults.standard.set(expirationDate, forKey: lastSubscriptionExpirationDateKey)
        } else if hasActiveSubscription {
            // A non-expiring entitlement must not inherit a prior subscription's date.
            subscriptionExpirationDate = nil
        } else {
            subscriptionExpirationDate = UserDefaults.standard.object(forKey: lastSubscriptionExpirationDateKey) as? Date
        }
    }

    func refreshSavedStamps() {
        do {
            guard let selectedCollectionID else {
                savedStamps = []
                return
            }
            savedStamps = try database.fetchStamps(collectionID: selectedCollectionID)
            if var batch = identifiedBatch {
                batch.removeMissingRecords(available: Set(savedStamps.map(\.id)))
                identifiedBatch = batch.rows.isEmpty ? nil : batch
            }
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func refreshStampCollections() {
        do {
            stampCollections = try database.fetchStampCollections()
            if let selectedCollectionID, stampCollections.contains(where: { $0.id == selectedCollectionID }) {
                return
            }
            let legacyID = IdentifiedBatch.migrateLegacyBatch()
            let lastID = UserDefaults.standard.object(forKey: lastCollectionKey) as? Int ?? legacyID
            selectedCollectionID = stampCollections.first { $0.id == lastID }?.id
                ?? stampCollections.first?.id
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func refreshStampAlbums() {
        do {
            stampAlbums = try database.fetchStampAlbums()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    var selectedCollection: StampCollection? {
        guard let selectedCollectionID else { return nil }
        return stampCollections.first { $0.id == selectedCollectionID }
    }

    var collectionTitle: String {
        selectedCollection?.name ?? "StampManage ID"
    }

    var hasMultipleStampCollections: Bool {
        stampCollections.count > 1
    }

    func selectCollection(_ collection: StampCollection) {
        guard selectedCollectionID != collection.id else { return }
        selectedCollectionID = collection.id
        refreshSavedStamps()
    }

    @discardableResult
    func createStampCollection(named name: String) throws -> StampCollection {
        let collection = try database.createStampCollection(named: name)
        refreshStampCollections()
        selectedCollectionID = collection.id
        refreshSavedStamps()
        return collection
    }

    func deleteStampCollection(_ collection: StampCollection) throws {
        guard stampCollections.count > 1 else {
            throw StampDatabaseError.executeFailed(String(localized: "At least one stamp collection must remain."))
        }

        let deletedRecords = try database.deleteStampCollection(collectionID: collection.id)
        discardBatch(for: collection.id)

        for record in deletedRecords {
            if hingeChecks[record.id] != nil { hingeChecks[record.id] = nil }
            ImageStorage.delete(path: record.obverseImagePath)
            ImageStorage.delete(path: record.reverseImagePath)
        }

        if selectedCollectionID == collection.id {
            selectedCollectionID = nil
        }

        refreshStampCollections()
        refreshSavedStamps()
        refreshDailyStats()
    }

    func refreshCountryNames() {
        do {
            countryNames = try database.fetchCountryNames()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func refreshDailyStats() {
        resetDailyStatsIfNeeded()
        do {
            dailyStampStats = try database.fetchDailyStats()
        } catch {
            databaseStatus = error.localizedDescription
        }
    }

    func fetchDailyStampEntriesForLastSevenDays() throws -> [DailyStampEntry] {
        resetDailyStatsIfNeeded()
        return try database.fetchDailyStatsForLastSevenDays()
    }

    func updateCountry(for record: StampRecord, to country: String) throws {
        try database.updateStampCountry(
            id: record.id,
            country: country,
            localizations: record.identification.localizations
        )
        refreshSavedStamps()
    }

    func updateAlbum(for record: StampRecord, to albumID: String) throws {
        try database.updateStampAlbumID(id: record.id, albumID: albumID)
        refreshSavedStamps()
    }

    func updateAlbumPosition(for record: StampRecord, albumPage: Int, xColumn: Int, yRow: Int) throws {
        try database.updateStampAlbumPosition(id: record.id, albumPage: albumPage, xColumn: xColumn, yRow: yRow)
        refreshSavedStamps()
    }

    @discardableResult
    func createStampAlbum(description: String, image1: UIImage?, image2: UIImage?) throws -> StampAlbum {
        let album = try database.createStampAlbum(description: description, image1: image1, image2: image2)
        refreshStampAlbums()
        return album
    }

    func updateTopics(for record: StampRecord, to topics: [String]) throws {
        try database.updateStampTopics(id: record.id, topics: topics)
        refreshSavedStamps()
    }

    func updatePerforation(for record: StampRecord, to perforation: String) throws {
        try database.updateStampPerforation(id: record.id, perforation: perforation)
        refreshSavedStamps()
    }

    func updateCentering(for record: StampRecord, to centering: String) throws {
        try database.updateStampCentering(
            id: record.id,
            centering: centering,
            localizations: record.identification.localizations
        )
        refreshSavedStamps()
    }

    func updateStamp(
        record: StampRecord,
        identification: StampIdentification,
        reverseImageChange: StampReverseImageChange = .unchanged
    ) throws {
        var identification = identification
        let updatedReversePath: String?
        let previousReversePath = record.reverseImagePath
        let imagePrefix = record.recordGUID.isEmpty ? UUID().uuidString : record.recordGUID

        switch reverseImageChange {
        case .unchanged:
            updatedReversePath = nil
            // A check may have finished while the edit sheet was open.
            if identification.hingeCondition == nil {
                identification.hingeCondition = record.identification.hingeCondition
            }
        case .set(let image):
            if previousReversePath.isEmpty {
                updatedReversePath = try ImageStorage.save(image, named: "\(imagePrefix)-reverse")
            } else {
                try ImageStorage.replaceImage(path: previousReversePath, with: image)
                updatedReversePath = previousReversePath
            }
        case .remove:
            updatedReversePath = ""
        }

        do {
            try database.updateStamp(
                id: record.id,
                identification: identification,
                reverseImagePath: updatedReversePath
            )
        } catch {
            if case .set = reverseImageChange, previousReversePath.isEmpty, let updatedReversePath {
                ImageStorage.delete(path: updatedReversePath)
            }
            throw error
        }

        if case .remove = reverseImageChange, !previousReversePath.isEmpty {
            ImageStorage.delete(path: previousReversePath)
        }
        if updatedReversePath != nil || identification.hingeCondition != record.identification.hingeCondition {
            hingeChecks[record.id] = nil
        }

        refreshSavedStamps()
        refreshDailyStats()
    }

    func updatePhoto(for record: StampRecord, side: StampPhotoSide, to image: UIImage?) throws {
        let previousPath = record.imagePath(for: side)
        let otherPath = record.imagePath(for: side == .front ? .back : .front)
        let suffix = side == .front ? "obverse" : "reverse"
        // Keep the old photo intact until the database accepts the replacement.
        // ImageStorage returns an empty path for removal.
        let savedPath = try ImageStorage.save(image, named: "\(UUID().uuidString)-\(suffix)")

        do {
            try database.updateStampImagePath(id: record.id, side: side, previousPath: previousPath, newPath: savedPath)
        } catch {
            ImageStorage.delete(path: savedPath)
            throw error
        }

        if side == .back { hingeChecks[record.id] = nil }
        if previousPath != otherPath {
            ImageStorage.delete(path: previousPath)
        }
        refreshSavedStamps()
        if side == .back, let image {
            checkHinge(for: record.id, path: savedPath, image: image)
        }
    }

    // Let the check follow the saved stamp across navigation. Replacing a photo
    // can reuse its file path, so invalidate older requests by token as well.
    func checkHinge(for id: Int, path: String, image: UIImage) {
        guard isIdentificationAccessAllowed else {
            hingeChecks[id] = nil
            return
        }
        let request = HingeCheckState.checking(UUID())
        hingeChecks[id] = request
        Task {
            do {
                let condition = try await GeminiStampIdentifier().assessHinge(in: image)
                guard hingeChecks[id] == request else { return }
                try database.updateHingeCondition(condition, id: id, reverseImagePath: path)
                hingeChecks[id] = nil
                refreshSavedStamps()
            } catch {
                if hingeChecks[id] == request { hingeChecks[id] = .failed }
            }
        }
    }

    @discardableResult
    func save(
        identification: StampIdentification,
        obverse: UIImage?,
        obverseImageURL: URL? = nil,
        reverse: UIImage?,
        rawResponse: String,
        refreshAfterSave: Bool = true
    ) throws -> Int {
        resetDailyStatsIfNeeded()
        refreshStampCollections()
        guard let selectedCollectionID else {
            throw StampDatabaseError.executeFailed(String(localized: "No stamp collection is available."))
        }
        let recordID = try database.save(
            identification: identification,
            collectionID: selectedCollectionID,
            obverse: obverse,
            obverseImageURL: obverseImageURL,
            reverse: reverse,
            rawResponse: rawResponse
        )
        if refreshAfterSave {
            refreshSavedStamps()
        }
        refreshDailyStats()
        return recordID
    }

    func showSavedStamp(id: StampRecord.ID, batchIDs: [StampRecord.ID]? = nil) {
        batchNavigationIDs = batchIDs
        selectedTab = .browse
        savedStampNavigationRequestID = id
    }

    func availableBatchIDs(_ ids: [StampRecord.ID]) -> [StampRecord.ID] {
        // Keep queue order after edits and skip records that have been deleted.
        let available = Set(savedStamps.map(\.id))
        return ids.filter(available.contains)
    }

    func showBrowseTopic(_ topic: String) {
        selectedTab = .browse
        browseTopicSelectionRequest = BrowseTopicSelectionRequest(topic: topic)
    }

    func showBrowseCountry(_ country: String) {
        if !savedStamps.contains(where: { $0.identification.country == country }) {
            for collection in stampCollections where collection.id != selectedCollectionID {
                if let records = try? database.fetchStamps(collectionID: collection.id),
                   records.contains(where: { $0.identification.country == country }) {
                    selectedCollectionID = collection.id
                    savedStamps = records
                    break
                }
            }
        }
        selectedTab = .browse
        browseCountrySelectionRequest = BrowseCountrySelectionRequest(country: country)
    }

    func showBulkIdentification(images: [UIImage], identifyAll: Bool = false) {
        guard !identifyAll || hasActiveSubscription else { return }
        bulkCapturedImagesRequest = BulkCapturedImagesRequest(images: images, identifyAll: identifyAll)
        selectedTab = .bulkIdentification
    }

    func delete(records: [StampRecord]) throws {
        try database.deleteStamps(records: records)

        for record in records {
            if hingeChecks[record.id] != nil { hingeChecks[record.id] = nil }
            ImageStorage.delete(path: record.obverseImagePath)
            ImageStorage.delete(path: record.reverseImagePath)
        }

        refreshSavedStamps()
        refreshDailyStats()
    }

    func resetDatabase() throws {
        let recordsToDelete = savedStamps
        try database.deleteAllStamps()
        for collection in stampCollections { discardBatch(for: collection.id) }
        hingeChecks.removeAll()

        for record in recordsToDelete {
            ImageStorage.delete(path: record.obverseImagePath)
            ImageStorage.delete(path: record.reverseImagePath)
        }

        try database.deleteAllDailyStats()
        refreshSavedStamps()
        refreshDailyStats()
    }

    private func discardBatch(for collectionID: Int) {
        if collectionID == selectedCollectionID {
            identifiedBatch = nil
        } else {
            IdentifiedBatch.store(nil, replacing: IdentifiedBatch.load(for: collectionID))
        }
    }

    private func resetDailyStatsIfNeeded() {
        let today = dailyStatsDayFormatter.string(from: Date())
        guard UserDefaults.standard.string(forKey: dailyStatsDateKey) != today else { return }

        UserDefaults.standard.set(today, forKey: dailyStatsDateKey)
        dailyStampStats = .empty
    }

    private func scheduleDailyStatsReset() {
        dailyStatsResetTimer?.invalidate()

        let now = Date()
        guard let nextMidnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        ) else {
            return
        }

        dailyStatsResetTimer = Timer.scheduledTimer(withTimeInterval: nextMidnight.timeIntervalSince(now), repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.handleMidnightDailyStatsReset()
            }
        }
    }

    private func handleMidnightDailyStatsReset() {
        resetDailyStatsIfNeeded()
        refreshDailyStats()
        scheduleDailyStatsReset()
    }
}
