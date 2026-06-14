import RevenueCat
import SwiftUI

struct SubscriptionPaywallView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var offering: Offering?
    @State private var isLoading = true
    @State private var isPurchasing = false
    @State private var errorMessage: String?

    private let subscriptionService = SubscriptionService()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("StampManage ID Pro")
                            .font(.title2.bold())
                        Text("Subscribe to unlock Pro access for StampManage ID.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }

                if isLoading {
                    Section {
                        HStack {
                            ProgressView()
                            Text("Loading subscription options...")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if let packages = offering?.availablePackages, !packages.isEmpty {
                    Section("Plans") {
                        ForEach(packages, id: \.identifier) { package in
                            Button {
                                Task {
                                    await purchase(package)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(package.storeProduct.localizedTitle)
                                            .font(.headline)
                                        Text(package.storeProduct.localizedDescription)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }

                                    Spacer()

                                    Text(package.storeProduct.localizedPriceString)
                                        .font(.headline)
                                }
                                .contentShape(Rectangle())
                            }
                            .disabled(isPurchasing)
                        }
                    }
                } else {
                    Section {
                        Text("No subscription packages are available. Check the current RevenueCat offering and products.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button {
                        Task {
                            await appState.restorePurchases()
                            if appState.hasActiveSubscription {
                                dismiss()
                            }
                        }
                    } label: {
                        Label("Restore Purchases", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(isPurchasing)
                }
            }
            .navigationTitle("Subscribe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadOffering()
            }
            .alert("Subscription Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .overlay {
                if isPurchasing {
                    ProgressView("Purchasing...")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private func loadOffering() async {
        isLoading = true
        defer { isLoading = false }

        do {
            offering = try await subscriptionService.currentOffering()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func purchase(_ package: Package) async {
        isPurchasing = true
        defer { isPurchasing = false }

        do {
            let result = try await subscriptionService.purchase(package: package)
            guard !result.userCancelled else { return }
            await appState.refreshSubscriptionStatus()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
