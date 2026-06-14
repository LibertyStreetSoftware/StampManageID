import SwiftUI
#if canImport(RevenueCatUI)
import RevenueCatUI
#endif

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("defaultScanReverse") private var defaultScanReverse = false
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @AppStorage("identificationModel") private var identificationModel = "gemini-3.1-pro-preview"
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    @State private var apiKey = KeychainStore.read("gemini_api_key")
    @State private var savedKeyMessage = ""
    @State private var isAPIKeyStored = !KeychainStore.read("gemini_api_key").isEmpty
    @State private var isShowingResetConfirmation = false
    @State private var resetErrorMessage: String?
    @State private var isRestoringPurchases = false
    @State private var isShowingPaywall = false
    @State private var paywallMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Gemini") {
                    SecureField("API Key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Identification model", text: $identificationModel)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    LabeledContent("API key", value: isAPIKeyStored ? "Stored" : "Missing")

                    Button("Save API Key") {
                        saveAPIKey()
                    }

                    if !savedKeyMessage.isEmpty {
                        Text(savedKeyMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Scanning") {
                    Toggle("Ask for reverse image by default", isOn: $defaultScanReverse)
                    Toggle("Save camera photos to photo library", isOn: $saveCameraCapturesToPhotoLibrary)
                }

                Section("Subscription") {
                    LabeledContent("Status", value: appState.subscriptionState.displayValue)

                    if let message = appState.subscriptionState.message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !appState.hasActiveSubscription {
                        Button {
                            #if canImport(RevenueCatUI)
                            isShowingPaywall = true
                            #else
                            paywallMessage = "RevenueCatUI is not linked to the StampManage ID app target. In Xcode, add the RevenueCatUI package product to the app target, then this button will open the RevenueCat paywall."
                            #endif
                        } label: {
                            Label("Subscribe", systemImage: "crown")
                        }
                        .disabled(appState.subscriptionState == .notConfigured)
                    }

                    Button {
                        Task {
                            await appState.refreshSubscriptionStatus()
                        }
                    } label: {
                        Label("Refresh Subscription Status", systemImage: "arrow.clockwise")
                    }
                    .disabled(appState.subscriptionState == .checking)

                    Button {
                        restorePurchases()
                    } label: {
                        if isRestoringPurchases {
                            Label("Restoring...", systemImage: "hourglass")
                        } else {
                            Label("Restore Purchases", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(isRestoringPurchases || appState.subscriptionState == .notConfigured)
                }

                Section("App") {
                    Button {
                        hasCompletedOnboarding = false
                    } label: {
                        Label("Repeat Onboarding", systemImage: "rectangle.on.rectangle.angled")
                    }
                }

                Section("Database") {
                    LabeledContent("Status", value: appState.databaseStatus)
                    LabeledContent("Saved records", value: "\(appState.savedStamps.count)")
                    LabeledContent("File", value: appState.database.databaseURL.lastPathComponent)
                }

                Section {
                    Button(role: .destructive) {
                        isShowingResetConfirmation = true
                    } label: {
                        Label("Reset Database", systemImage: "trash")
                    }
                    .disabled(appState.savedStamps.isEmpty)
                } footer: {
                    Text("Deletes all saved stamp records from the local stamps table.")
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                apiKey = KeychainStore.read("gemini_api_key")
                isAPIKeyStored = !apiKey.isEmpty
            }
            .confirmationDialog(
                "Reset database?",
                isPresented: $isShowingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete All Saved Stamps", role: .destructive) {
                    resetDatabase()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete all records in the stamps table. The collection UI will be empty afterward.")
            }
            .alert("Reset Failed", isPresented: Binding(
                get: { resetErrorMessage != nil },
                set: { if !$0 { resetErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(resetErrorMessage ?? "")
            }
            .alert("Paywall Unavailable", isPresented: Binding(
                get: { paywallMessage != nil },
                set: { if !$0 { paywallMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(paywallMessage ?? "")
            }
            #if canImport(RevenueCatUI)
            .sheet(isPresented: $isShowingPaywall, onDismiss: {
                Task {
                    await appState.refreshSubscriptionStatus()
                }
            }) {
                PaywallView(displayCloseButton: true)
            }
            #endif
        }
    }

    private func resetDatabase() {
        do {
            try appState.resetDatabase()
        } catch {
            resetErrorMessage = error.localizedDescription
        }
    }

    private func restorePurchases() {
        isRestoringPurchases = true
        Task {
            await appState.restorePurchases()
            isRestoringPurchases = false
        }
    }

    private func saveAPIKey() {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKey = trimmedKey

        guard KeychainStore.save(trimmedKey, for: "gemini_api_key") else {
            isAPIKeyStored = false
            savedKeyMessage = "API key could not be saved."
            return
        }

        let storedKey = KeychainStore.read("gemini_api_key")
        isAPIKeyStored = !storedKey.isEmpty
        savedKeyMessage = isAPIKeyStored ? "API key saved." : "API key removed."
    }
}
