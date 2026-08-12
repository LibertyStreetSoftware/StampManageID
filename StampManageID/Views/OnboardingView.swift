import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private struct OnboardingSlide {
    let title: String
    let message: String
    let imageName: String?
    let symbolFallback: String
}

struct OnboardingView: View {
    let onComplete: () -> Void
    @State private var selection = 0

    private static let englishSlides = [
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

    private static let frenchSlides = [
        OnboardingSlide(
            title: "Découvrez vos timbres",
            message: "Identifiez les timbres de votre collection et retrouvez leurs principales caractéristiques.",
            imageName: nil,
            symbolFallback: "magnifyingglass"
        ),
        OnboardingSlide(
            title: "Identifiez-les en photo",
            message: "Photographiez un timbre pour obtenir son pays, son année, son état et sa rareté.",
            imageName: nil,
            symbolFallback: "camera.viewfinder"
        ),
        OnboardingSlide(
            title: "Estimez leur valeur",
            message: "Consultez une estimation de la valeur marchande de vos timbres.",
            imageName: nil,
            symbolFallback: "tag"
        ),
        OnboardingSlide(
            title: "Organisez votre collection",
            message: "Enregistrez vos timbres et parcourez votre collection par pays, catégorie ou thème.",
            imageName: nil,
            symbolFallback: "tray.full"
        ),
        OnboardingSlide(
            title: "Votre collection vous attend",
            message: "Commencez à numériser et à gérer vos timbres avec StampManage ID.",
            imageName: nil,
            symbolFallback: "checkmark.seal"
        )
    ]

    private var slides: [OnboardingSlide] {
        isFrenchOnboarding ? Self.frenchSlides : Self.englishSlides
    }

    private var isFrenchOnboarding: Bool {
        guard let preferredLanguage = Locale.preferredLanguages.first else { return false }
        return Locale(identifier: preferredLanguage).language.languageCode?.identifier == "fr"
    }

    var body: some View {
        ZStack {
            TabView(selection: $selection) {
                ForEach(Array(slides.enumerated()), id: \.offset) { index, slide in
                    ZStack(alignment: .bottomLeading) {
                        slideImage(slide)
                            .ignoresSafeArea()

                        LinearGradient(
                            colors: [Color.black.opacity(0.70), Color.black.opacity(0.82)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()

                        VStack(alignment: .leading, spacing: 12) {
                            Text(LocalizedStringKey(slide.title))
                                .font(.largeTitle.bold())
                                .foregroundStyle(.white)

                            Text(LocalizedStringKey(slide.message))
                                .font(.title3)
                                .foregroundStyle(.white.opacity(0.88))
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 142)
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
                        Text(LocalizedStringKey(isLast ? "Done" : "Skip"))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .foregroundStyle(.white)

                    Button {
                        goNext()
                    } label: {
                        Text(LocalizedStringKey(isLast ? "Get Started" : "Next"))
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
            #if canImport(UIKit)
            if let imageName = slide.imageName {
                if UIImage(named: imageName) != nil {
                    fittedSlideImage(imageName, size: geometry.size)
                } else {
                    missingImageFallback(imageName, symbolName: slide.symbolFallback, size: geometry.size)
                }
            } else {
                frenchPlaceholderArtwork(for: slide, size: geometry.size)
            }
            #else
            if let imageName = slide.imageName {
                fittedSlideImage(imageName, size: geometry.size)
            } else {
                frenchPlaceholderArtwork(for: slide, size: geometry.size)
            }
            #endif
        }
    }

    private func fittedSlideImage(_ imageName: String, size: CGSize) -> some View {
        ZStack {
            Image(imageName)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        }
        .frame(width: size.width, height: size.height)
    }

    private func frenchPlaceholderArtwork(for slide: OnboardingSlide, size: CGSize) -> some View {
        ZStack {
            LinearGradient(
                colors: placeholderColors(for: slide.symbolFallback),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(.white.opacity(0.12))
                .frame(width: min(size.width * 0.82, 380))
                .offset(x: size.width * 0.22, y: -size.height * 0.25)

            VStack(spacing: 22) {
                Image(systemName: slide.symbolFallback)
                    .symbolRenderingMode(.hierarchical)
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(size.width * 0.34, 150))
                    .foregroundStyle(.white)

                Text("Illustration à venir")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.16), in: Capsule())
            }
            .offset(y: -size.height * 0.13)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityHidden(true)
    }

    private func placeholderColors(for symbolName: String) -> [Color] {
        switch symbolName {
        case "camera.viewfinder":
            return [Color(red: 0.10, green: 0.39, blue: 0.58), Color(red: 0.05, green: 0.18, blue: 0.30)]
        case "tag":
            return [Color(red: 0.16, green: 0.49, blue: 0.42), Color(red: 0.04, green: 0.24, blue: 0.23)]
        case "tray.full":
            return [Color(red: 0.39, green: 0.31, blue: 0.61), Color(red: 0.16, green: 0.12, blue: 0.31)]
        case "checkmark.seal":
            return [Color(red: 0.63, green: 0.37, blue: 0.18), Color(red: 0.29, green: 0.14, blue: 0.08)]
        default:
            return [Color(red: 0.18, green: 0.43, blue: 0.67), Color(red: 0.07, green: 0.20, blue: 0.36)]
        }
    }

    private func missingImageFallback(_ imageName: String, symbolName: String, size: CGSize) -> some View {
        ZStack {
            Color(.secondarySystemBackground)

            VStack(spacing: 14) {
                Image(systemName: symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(size.width * 0.32, 160))
                    .foregroundStyle(.tint)

                Text("Missing \(imageName) asset")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
