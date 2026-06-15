import SwiftUI
#if canImport(RevenueCatUI)
import RevenueCatUI
#endif

struct SubscriptionPaywallPresenter: ViewModifier {
    @EnvironmentObject private var appState: AppState
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: {
            Task {
                await appState.refreshSubscriptionStatus()
            }
        }) {
            #if canImport(RevenueCatUI)
            PaywallView(displayCloseButton: true)
            #else
            SubscriptionPaywallView()
                .environmentObject(appState)
            #endif
        }
    }
}

extension View {
    func subscriptionPaywall(isPresented: Binding<Bool>) -> some View {
        modifier(SubscriptionPaywallPresenter(isPresented: isPresented))
    }
}
