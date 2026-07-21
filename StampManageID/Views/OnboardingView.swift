import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private struct OnboardingSlide: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let message: String
    let imageName: String
    let symbolFallback: String
}

struct OnboardingView: View {
    let onComplete: () -> Void
    @State private var selection = 0

    private let slides = [
        OnboardingSlide(
            title: "Explore stamp values",
            message: "Review estimated market values and track your collection's value.",
            imageName: "onboarding1",
            symbolFallback: "tag"
        ),
        OnboardingSlide(
            title: "Take photos of your stamps",
            message: "Use photos to identify stamp details, country, year, condition, and rarity.",
            imageName: "onboarding7",
            symbolFallback: "camera.viewfinder"
        ),
        OnboardingSlide(
            title: "Identify stamps instantly",
            message: "Use photos to identify stamp details, country, year, condition, and rarity.",
            imageName: "onboarding2",
            symbolFallback: "camera.viewfinder"
        ),
        OnboardingSlide(
            title: "Build your collection",
            message: "Save stamps, organize records, and browse your collection by country, category, and topic.",
            imageName: "onboarding3",
            symbolFallback: "tray.full"
        ),
        OnboardingSlide(
            title: "Build your collection",
            message: "Save stamps, organize records, and browse your collection by country, category, and topic.",
            imageName: "onboarding6",
            symbolFallback: "tray.full"
        ),
        OnboardingSlide(
            title: "Track daily progress",
            message: "Review reports and see how your collection grows over time.",
            imageName: "onboarding4",
            symbolFallback: "chart.bar"
        ),
        OnboardingSlide(
            title: "You're ready",
            message: "Start scanning and managing your stamps with StampManage ID.",
            imageName: "onboarding5",
            symbolFallback: "checkmark.seal"
        )
    ]

    var body: some View {
        ZStack {
            TabView(selection: $selection) {
                ForEach(Array(slides.enumerated()), id: \.offset) { index, slide in
                    ZStack(alignment: .bottomLeading) {
                        slideImage(slide)
                            .ignoresSafeArea()

                        LinearGradient(
                            colors: [Color.black.opacity(0), Color.black.opacity(0.46)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack {
                Spacer()

                HStack(spacing: 8) {
                    ForEach(slides.indices, id: \.self) { index in
                        Capsule()
                            .fill(Color.white.opacity(index == selection ? 1 : 0.42))
                            .frame(width: index == selection ? 20 : 8, height: 8)
                            .animation(.easeInOut(duration: 0.2), value: selection)
                    }
                }
                .padding(.bottom, 82)
            }

            VStack {
                Spacer()

                HStack(spacing: 12) {
                    Button {
                        onComplete()
                    } label: {
                        Text(isLast ? "Done" : "Skip")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .foregroundStyle(.white)

                    Button {
                        goNext()
                    } label: {
                        Text(isLast ? "Get Started" : "Next")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.stampBlue, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .padding(.bottom, 10)
            }
        }
        #if canImport(UIKit)
        .onAppear {
            UIPageControl.appearance().currentPageIndicatorTintColor = UIColor.white
            UIPageControl.appearance().pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.42)
        }
        #endif
    }

    private var isLast: Bool {
        selection >= slides.count - 1
    }

    private func goNext() {
        if isLast {
            onComplete()
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                selection += 1
            }
        }
    }

    @ViewBuilder
    private func slideImage(_ slide: OnboardingSlide) -> some View {
        GeometryReader { geometry in
            let usesFittedPresentation = geometry.size.width / max(geometry.size.height, 1) > 0.62

            #if canImport(UIKit)
            let hasAsset = UIImage(named: slide.imageName) != nil
            Group {
                if hasAsset {
                    if usesFittedPresentation {
                        fittedSlideImage(slide, size: geometry.size)
                    } else {
                        Image(slide.imageName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                    }
                } else {
                    missingImageFallback(slide, size: geometry.size)
                }
            }
            #else
            Image(slide.imageName)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            #endif
        }
    }

    private func fittedSlideImage(_ slide: OnboardingSlide, size: CGSize) -> some View {
        ZStack {
            Image(slide.imageName)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 18)
                .overlay(Color.black.opacity(0.34))
                .clipped()

            Image(slide.imageName)
                .resizable()
                .scaledToFit()
                .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
    }

    private func missingImageFallback(_ slide: OnboardingSlide, size: CGSize) -> some View {
        ZStack {
            Color(.secondarySystemBackground)

            VStack(spacing: 14) {
                Image(systemName: slide.symbolFallback)
                    .symbolRenderingMode(.hierarchical)
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(size.width * 0.32, 160))
                    .foregroundStyle(.tint)

                Text("Missing \(slide.imageName) asset")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
