import SwiftUI
#if canImport(RevenueCatUI)
import RevenueCat
import RevenueCatUI
#endif

struct SubscriptionPaywallPresenter: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Binding var isPresented: Bool
    @State private var isSheetPresented = false
    #if canImport(RevenueCatUI)
    @State private var offering: Offering?
    @State private var isPreparingPaywall = false
    private let subscriptionService = SubscriptionService()
    #endif

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, shouldPresent in
                if shouldPresent {
                    prepareAndPresentPaywall()
                } else {
                    isSheetPresented = false
                }
            }
            .sheet(isPresented: $isSheetPresented, onDismiss: {
                isPresented = false
                Task {
                    await appState.refreshSubscriptionStatus()
                }
            }) {
                paywallContent
                    .paywallSheetSizing(isRegularWidth: horizontalSizeClass == .regular)
            }
    }

    @ViewBuilder
    private var paywallContent: some View {
        #if canImport(RevenueCatUI)
        if let offering {
            PaywallView(offering: offering, displayCloseButton: true)
                .onRequestedDismissal(dismissPaywall)
        } else {
            PaywallView(displayCloseButton: true)
                .onRequestedDismissal(dismissPaywall)
        }
        #else
        SubscriptionPaywallView()
            .environmentObject(appState)
        #endif
    }

    private func dismissPaywall() {
        isPresented = false
        isSheetPresented = false
    }

    private func prepareAndPresentPaywall() {
        #if canImport(RevenueCatUI)
        guard !isPreparingPaywall else { return }
        isPreparingPaywall = true
        Task {
            do {
                offering = try await subscriptionService.currentOffering()
            } catch {
                offering = nil
            }
            isPreparingPaywall = false
            guard isPresented else { return }
            isSheetPresented = true
        }
        #else
        isSheetPresented = true
        #endif
    }
}

extension View {
    func subscriptionPaywall(isPresented: Binding<Bool>) -> some View {
        modifier(SubscriptionPaywallPresenter(isPresented: isPresented))
    }
}
private extension View {
    @ViewBuilder
    func paywallSheetSizing(isRegularWidth: Bool) -> some View {
        if isRegularWidth {
            if #available(iOS 18.0, *) {
                self
                    .frame(width: 560, height: 780)
                    .presentationSizing(.fitted)
            } else {
                self
                    .presentationDetents([.height(780)])
            }
        } else {
            self
                .presentationDetents([.large])
        }
    }
}

