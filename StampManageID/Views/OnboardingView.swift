import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void
    @State private var page = 0

    private let pages = [
        OnboardingPage(imageName: "onboarding3", title: "Welcome to StampManage ID", subtitle: "Discover and identify stamps from around the world instantly."),
        OnboardingPage(imageName: "onboarding4", title: "Explore the World of Stamps", subtitle: "Use a global identification prompt tuned for collectors."),
        OnboardingPage(imageName: "onboarding2", title: "Manage your collection", subtitle: "Save, organize, showcase, and export your identified stamps.")
    ]

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                ZStack(alignment: .bottom) {
                    Image(item.imageName)
                        .resizable()
                        .scaledToFill()
                        .ignoresSafeArea()
                        .overlay(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.78)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea()
                        )

                    VStack(spacing: 18) {
                        Text(item.title)
                            .font(.system(size: 36, weight: .bold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .minimumScaleFactor(0.75)

                        Text(item.subtitle)
                            .font(.title3)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 18)

                        Button {
                            if page == pages.count - 1 {
                                onComplete()
                            } else {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                                    page += 1
                                }
                            }
                        } label: {
                            Text(page == pages.count - 1 ? "Start Identifying" : "Continue")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 18)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.stampBlue)
                        .clipShape(Capsule())
                        .padding(.top, 18)
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 74)
                }
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
    }
}

private struct OnboardingPage {
    let imageName: String
    let title: String
    let subtitle: String
}

