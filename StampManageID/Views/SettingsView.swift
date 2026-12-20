import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    var onSubscribe: (() -> Void)? = nil
    @AppStorage(StampIdentificationMode.storageKey) private var identificationMode = StampIdentificationMode.defaultMode
    @AppStorage("saveCameraCapturesToPhotoLibrary") private var saveCameraCapturesToPhotoLibrary = false
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    @State private var isShowingResetConfirmation = false
    @State private var resetErrorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !appState.hasActiveSubscription {
                    Section {
                        Button {
                            if let onSubscribe {
                                dismiss()
                                onSubscribe()
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text("Subscribe")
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

                Section {
                    Picker("Identification Mode", selection: $identificationMode) {
                        Text("Fast").tag(StampIdentificationMode.fast)
                        Text("Medium").tag(StampIdentificationMode.medium)
                        Text("High").tag(StampIdentificationMode.high)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Identification Mode")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fast — Everyday identification and bulk scanning.")
                        Text("Medium (default) — More detailed analysis.")
                        Text("High — Difficult or unusual stamps.")
                    }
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

                }

                Section("App") {
                    Button {
                        hasCompletedOnboarding = false
                    } label: {
                        Label("Repeat Onboarding", systemImage: "rectangle.on.rectangle.angled")
                    }
                }

                Section {
                    if let websiteURL {
                        Link("StampManage Identifier Website", destination: websiteURL)
                    }
                }

                Section("Database") {
                    LabeledContent("Status", value: appState.databaseStatus)
                    LabeledContent("Saved records", value: "\(appState.savedStamps.count)")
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
        }
    }

    private var subscriptionTimeLeftText: String {
        guard let expirationDate = appState.subscriptionExpirationDate else {
            return String(localized: "No expiration")
        }

        let secondsRemaining = expirationDate.timeIntervalSinceNow
        guard secondsRemaining > 0 else {
            return String(localized: "Expired")
        }

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())
        let startOfExpirationDay = calendar.startOfDay(for: expirationDate)
        let days = calendar.dateComponents([.day], from: startOfToday, to: startOfExpirationDay).day ?? 0

        if days <= 0 {
            return String(localized: "Less than 1 day")
        }

        if days == 1 {
            return String(localized: "1 day remaining")
        }
        return String(localized: "\(days) days remaining")
    }

    private var websiteURL: URL? {
        URL(string: "https://stampmanageidentifier.app")
    }

    private func resetDatabase() {
        do {
            try appState.resetDatabase()
        } catch {
            resetErrorMessage = error.localizedDescription
        }
    }

}
