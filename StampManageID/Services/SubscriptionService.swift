import Foundation
import RevenueCat

enum SubscriptionConfiguration {
    //static let revenueCatAPIKey = "test_yxAxnqUkppBKWraWCqjERrzkvLX"
#if DEBUG
static let revenueCatAPIKey = "test_yxAxnqUkppBKWraWCqjERrzkvLX"
#else
static let revenueCatAPIKey = "appl_GvgswAsSsqgXFtmIrGmesByMetx"
#endif
    //static let entitlementIdentifier = "premium"
    static let entitlementIdentifier = "StampManage ID Pro"

    static var isConfigured: Bool {
        !revenueCatAPIKey.isEmpty && !revenueCatAPIKey.contains("REPLACE_WITH")
    }
}

enum SubscriptionState: Equatable {
    case notConfigured
    case checking
    case active
    case inactive
    case failed(String)

    var displayValue: String {
        switch self {
        case .notConfigured:
            return String(localized: "Not configured")
        case .checking:
            return String(localized: "Checking...")
        case .active:
            return String(localized: "Active")
        case .inactive:
            return String(localized: "Inactive")
        case .failed:
            return String(localized: "Error")
        }
    }

    var message: String? {
        switch self {
        case .notConfigured:
            return String(localized: "Add your RevenueCat public SDK key and entitlement identifier in SubscriptionService.swift.")
        case .failed(let message):
            return message
        default:
            return nil
        }
    }
}

struct SubscriptionService {
    private static var hasConfiguredPurchases = false

    var isConfigured: Bool {
        SubscriptionConfiguration.isConfigured
    }

    func configure() {
        guard isConfigured, !Self.hasConfiguredPurchases else { return }

        Purchases.logLevel = .debug
        Purchases.configure(
            with: Configuration.Builder(withAPIKey: SubscriptionConfiguration.revenueCatAPIKey)
                .with(storeKitVersion: .storeKit2)
                .build()
        )
        Self.hasConfiguredPurchases = true
    }

    func customerInfo(fetchPolicy: CacheFetchPolicy = .default) async throws -> CustomerInfo {
        try await Purchases.shared.customerInfo(fetchPolicy: fetchPolicy)
    }

    func currentOffering() async throws -> Offering? {
        try await Purchases.shared.offerings().current
    }

    func purchase(package: Package) async throws -> PurchaseResultData {
        try await Purchases.shared.purchase(package: package)
    }

    func restorePurchases() async throws -> CustomerInfo {
        try await Purchases.shared.restorePurchases()
    }

    func hasActiveEntitlement(in customerInfo: CustomerInfo) -> Bool {
        customerInfo.entitlements[SubscriptionConfiguration.entitlementIdentifier]?.isActive == true
    }

    func expirationDate(in customerInfo: CustomerInfo) -> Date? {
        customerInfo.entitlements[SubscriptionConfiguration.entitlementIdentifier]?.expirationDate
    }
}
