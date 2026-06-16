import RevenueCat
import SwiftUI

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

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .browse
    @Published var identificationResetRequest = 0
    @Published var bulkPhotoSelectionRequest = 0
    @Published var savedStampNavigationRequestID: Int?
    @Published var browseTopicSelectionRequest: BrowseTopicSelectionRequest?
    @Published var savedStamps: [StampRecord] = []
    @Published var countryNames: [String] = []
    @Published var databaseStatus = "Not loaded"
    @Published var subscriptionState: SubscriptionState = .notConfigured
    @Published var hasActiveSubscription = false
    @Published var subscriptionExpirationDate: Date?
    @Published private(set) var firstUseDate: Date

    let database = StampDatabase()
    private let subscriptionService = SubscriptionService()
    private let firstUseDateKey = "firstUseDate"
    private let lastSubscriptionExpirationDateKey = "lastSubscriptionExpirationDate"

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
            databaseStatus = "Ready"
            refreshSavedStamps()
            refreshCountryNames()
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

    func refreshSubscriptionStatus() async {
        guard subscriptionService.isConfigured else {
            subscriptionState = .notConfigured
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
            return
        }

        subscriptionState = .checking
        do {
            let customerInfo = try await subscriptionService.customerInfo()
            hasActiveSubscription = subscriptionService.hasActiveEntitlement(in: customerInfo)
            updateSubscriptionExpirationDate(from: customerInfo)
            subscriptionState = hasActiveSubscription ? .active : .inactive
        } catch {
            hasActiveSubscription = false
            subscriptionExpirationDate = nil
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
        } else {
            subscriptionExpirationDate = UserDefaults.standard.object(forKey: lastSubscriptionExpirationDateKey) as? Date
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
    func save(
        identification: StampIdentification,
        obverse: UIImage?,
        obverseImageURL: URL? = nil,
        reverse: UIImage?,
        rawResponse: String,
        refreshAfterSave: Bool = true
    ) throws -> Int {
        let recordID = try database.save(
            identification: identification,
            obverse: obverse,
            obverseImageURL: obverseImageURL,
            reverse: reverse,
            rawResponse: rawResponse
        )
        if refreshAfterSave {
            refreshSavedStamps()
        }
        return recordID
    }

    func showSavedStamp(id: Int) {
        selectedTab = .browse
        savedStampNavigationRequestID = id
    }

    func showBrowseTopic(_ topic: String) {
        selectedTab = .browse
        browseTopicSelectionRequest = BrowseTopicSelectionRequest(topic: topic)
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
