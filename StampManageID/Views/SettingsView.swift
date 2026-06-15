import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    @State private var isShowingResetConfirmation = false
    @State private var resetErrorMessage: String?
    @State private var isRestoringPurchases = false
    @State private var isShowingPaywall = false

    var body: some View {
        NavigationStack {
            Form {
                if !appState.hasActiveSubscription {
                    Section {
                        Button {
                            isShowingPaywall = true
                        } label: {
                            HStack {
                                Spacer()
                                Text("👑 Subscribe")
                                    .font(.headline.weight(.bold))
                                Spacer()
                            }
                            .foregroundStyle(.white)
                            .padding(.vertical, 12)
                            .background(Color.red, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(appState.subscriptionState == .notConfigured)
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Scanning") {
                    Toggle("Save camera photos to photo library", isOn: $saveCameraCapturesToPhotoLibrary)
                }

                Section("Subscription") {
                    LabeledContent("Status", value: appState.subscriptionState.displayValue)

                    if appState.hasActiveSubscription {
                        LabeledContent("Time left", value: subscriptionTimeLeftText)
                    }

                    if let message = appState.subscriptionState.message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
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
            .subscriptionPaywall(isPresented: $isShowingPaywall)
        }
    }

    private var subscriptionTimeLeftText: String {
        guard let expirationDate = appState.subscriptionExpirationDate else {
            return "No expiration"
        }

        let secondsRemaining = expirationDate.timeIntervalSinceNow
        guard secondsRemaining > 0 else {
            return "Expired"
        }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfExpirationDay = calendar.startOfDay(for: expirationDate)
        let days = calendar.dateComponents([.day], from: startOfToday, to: startOfExpirationDay).day ?? 0

        if days <= 0 {
            return "Less than 1 day"
        }

        return "\(days) day\(days == 1 ? "" : "s")"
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
}
