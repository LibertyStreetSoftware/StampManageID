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
            title: "What’s Hidden in Your Album?",
            message: "Behind every stamp is a story—and potentially surprising value. Stamp Manage ID helps you uncover the finer points that make a stamp valuable.",
            imageName: "onboardingEN1",
            symbolFallback: "magnifyingglass"
        ),
       
        OnboardingSlide(
            title: "Snap & Identify Instantly",
            message: "Just take a photo to automatically uncover the country, year, value, condition, and rarity.",
            imageName: "onboardingENIdentify",
            symbolFallback: "camera.viewfinder"
        ),
        OnboardingSlide(
            title: "Explore stamp values",
            message: "Review estimated market values and track your collection's value.",
            imageName: "onboardingENValue",
            symbolFallback: "tag"
        ),
        OnboardingSlide(
            title: "Identify stamps in batches",
            message: "Process multiple stamps at once and add them to your collection together.",
            imageName: "onboardingENBulk",
            symbolFallback: "rectangle.stack.badge.plus"
        ),
        OnboardingSlide(
            title: "Understand your collection",
            message: "Explore reports, compare stamp values, and follow how your collection grows.",
            imageName: "onboardingENReports",
            symbolFallback: "chart.bar"
        ),
        OnboardingSlide(
            title: "Build your collection",
            message: "Save stamps, organize records, and browse your collection by country, category, and topic.",
            imageName: "onboardingENCollection",
            symbolFallback: "tray.full"
        ),
        OnboardingSlide(
            title: "Perfect for topical collectors",
            message: "Topics are assigned automatically by analyzing the stamp design",
            imageName: "onboardingENTopics",
            symbolFallback: "tag"
        ),
        OnboardingSlide(
            title: "Protect Your Investment",
            message: "Instantly export clean, professional reports to safeguard your collection for insurance or estate planning.",
            imageName: "onboardingENPDF",
            symbolFallback: "doc.richtext"
        ),
        OnboardingSlide(
            title: "Trusted Since 2001",
            message: "We've been building desktop stamp collecting apps since 2001 to help you track, organize, and grow your collection.",
            imageName: "onboardingENHistory",
            symbolFallback: "chart.bar"
        )
    ]

    private static let frenchSlides = [
        OnboardingSlide(
            title: "Découvrez vos timbres",
            message: "Identifiez les timbres de votre collection et retrouvez leurs principales caractéristiques.",
            imageName: "onboardingFR1",
            symbolFallback: "magnifyingglass"
        ),
        OnboardingSlide(
            title: "Identifiez-les en photo",
            message: "Photographiez un timbre pour obtenir son pays, son année, son état et sa rareté.",
            imageName: "onboardingFR2",
            symbolFallback: "camera.viewfinder"
        ),
        OnboardingSlide(
            title: "Estimez leur valeur",
            message: "Consultez une estimation de la valeur marchande de vos timbres.",
            imageName: "onboardingFR3",
            symbolFallback: "tag"
        ),
        OnboardingSlide(
            title: "Organisez votre collection",
            message: "Enregistrez vos timbres et parcourez votre collection par pays, catégorie ou thème.",
            imageName: "onboardingFR4",
            symbolFallback: "tray.full"
        ),
        OnboardingSlide(
            title: "Nous développons des applications de philatélie depuis 2001 !",
            message: "Consultez vos rapports et suivez l’évolution de votre collection.",
            imageName: "onboardingFR5",
            symbolFallback: "chart.bar"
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
                            gradient: dimmingGradient(for: slide),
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

    private func dimmingGradient(for slide: OnboardingSlide) -> Gradient {
        if slide.imageName == "onboardingFR3"
            || slide.imageName == "onboardingFR4"
            || slide.imageName == "onboardingFR5"
            || slide.imageName == "onboardingENHistory"
            || slide.imageName == "onboardingENValue"
            || slide.imageName == "onboardingENIdentify"
            || slide.imageName == "onboardingENBulk"
            || slide.imageName == "onboardingENCollection"
            || slide.imageName == "onboardingENReports"
            || slide.imageName == "onboardingENTopics"
            || slide.imageName == "onboardingENPDF" {
            return Gradient(stops: [
                .init(color: Color.black.opacity(0.10), location: 0.00),
                .init(color: Color.black.opacity(0.16), location: 0.48),
                .init(color: Color.black.opacity(0.58), location: 0.68),
                .init(color: Color.black.opacity(0.94), location: 1.00)
            ])
        }

        if slide.imageName == "onboardingEN1"
            || slide.imageName == "onboardingFR1"
            || slide.imageName == "onboardingFR2" {
            return Gradient(colors: [Color.black.opacity(0.10), Color.black.opacity(0.30)])
        }

        return Gradient(colors: [Color.black.opacity(0.70), Color.black.opacity(0.82)])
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
                if imageName == "onboardingENHistory"
                    || imageName == "onboardingENValue"
                    || imageName == "onboardingENIdentify"
                    || imageName == "onboardingENBulk"
                    || imageName == "onboardingENCollection"
                    || imageName == "onboardingENReports"
                    || imageName == "onboardingENTopics"
                    || imageName == "onboardingENPDF"
                    || imageName == "onboardingFR5"
                    || UIImage(named: imageName) != nil {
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
            Color.black

            if imageName == "onboardingENHistory" {
                frenchHistorySlideArtwork(size: size)
            } else if imageName == "onboardingENValue" {
                englishValueSlideArtwork(size: size)
            } else if imageName == "onboardingENIdentify" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENIdentifyPhone",
                    size: size
                )
            } else if imageName == "onboardingENBulk" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENBulkPhone",
                    size: size
                )
            } else if imageName == "onboardingENCollection" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENCollectionPhone",
                    size: size
                )
            } else if imageName == "onboardingENReports" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENReportsPhone",
                    size: size
                )
            } else if imageName == "onboardingENTopics" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENTopicsPhone",
                    size: size
                )
            } else if imageName == "onboardingENPDF" {
                englishPhoneCollageSlideArtwork(
                    phoneImageName: "onboardingENPDFPhone",
                    size: size
                )
            } else if imageName == "onboardingFR5" {
                frenchHistorySlideArtwork(size: size)
            } else if imageName == "onboardingFR3" || imageName == "onboardingFR4" {
                frenchPhoneSlideArtwork(
                    backgroundName: imageName,
                    phoneImageName: "\(imageName)Phone",
                    size: size
                )
            } else {
                if imageName == "onboardingFR2" {
                    Image(imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .accessibilityHidden(true)
                }

                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .offset(y: imageName == "onboardingFR2" ? -56 : 0)

                if imageName == "onboardingFR2" {
                    Circle()
                        .fill(Color(red: 0.35, green: 0.72, blue: 0.91))
                        .frame(width: size.width * 0.11, height: size.width * 0.11)
                        .position(
                            x: size.width * 0.537,
                            y: size.height * 0.694 - 56
                        )
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func englishValueSlideArtwork(size: CGSize) -> some View {
        let phoneWidth = min(size.width * 0.66, 285)
        let phoneHeight = phoneWidth * 2.17
        let phoneCornerRadius = phoneWidth * 0.14
        let calloutWidth = min(size.width * 0.82, 350)

        return ZStack {
            englishStampCollage(size: size)

            onboardingPhone(
                imageName: "onboardingENValuePhone",
                width: phoneWidth,
                height: phoneHeight,
                cornerRadius: phoneCornerRadius
            )
            .offset(y: -size.height * 0.095)

            Image("onboardingENValueCallout")
                .resizable()
                .scaledToFill()
                .frame(width: calloutWidth, height: calloutWidth * 0.221)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.stampBlue, lineWidth: 4)
                }
                .shadow(color: .black.opacity(0.72), radius: 18, x: 4, y: 12)
                .offset(x: size.width * 0.035, y: -size.height * 0.135)
                .zIndex(2)
        }
        .accessibilityHidden(true)
    }

    private func englishPhoneCollageSlideArtwork(
        phoneImageName: String,
        size: CGSize
    ) -> some View {
        let phoneWidth = min(size.width * 0.62, 270)
        let phoneHeight = phoneWidth * 2.17
        let phoneCornerRadius = phoneWidth * 0.14

        return ZStack {
            Color(red: 0.80, green: 0.76, blue: 0.67)

            onboardingStamp(
                "onboardingFR5Stamp1",
                width: size.width * 0.72,
                rotation: -12,
                x: -size.width * 0.30,
                y: -size.height * 0.34,
                opacity: 0.58
            )

            onboardingStamp(
                "onboardingFR5Stamp2",
                width: size.width * 0.50,
                rotation: 9,
                x: size.width * 0.32,
                y: -size.height * 0.31,
                opacity: 0.54
            )

            onboardingStamp(
                "onboardingFR5Stamp3",
                width: size.width * 0.62,
                rotation: 7,
                x: size.width * 0.35,
                y: -size.height * 0.02,
                opacity: 0.42
            )

            onboardingStamp(
                "onboardingFR5Stamp4",
                width: size.width * 0.50,
                rotation: -8,
                x: -size.width * 0.37,
                y: size.height * 0.03,
                opacity: 0.44
            )

            onboardingStamp(
                "onboardingFR5Stamp5",
                width: size.width * 0.44,
                rotation: 11,
                x: size.width * 0.34,
                y: size.height * 0.35,
                opacity: 0.50
            )

            onboardingStamp(
                "onboardingFR5Stamp6",
                width: size.width * 0.40,
                rotation: -10,
                x: -size.width * 0.35,
                y: size.height * 0.36,
                opacity: 0.52
            )

            Color(red: 0.10, green: 0.12, blue: 0.15).opacity(0.18)

            ZStack {
                RoundedRectangle(cornerRadius: phoneCornerRadius, style: .continuous)
                    .fill(Color.black)

                Image(phoneImageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: phoneWidth - 12, height: phoneHeight - 12)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: phoneCornerRadius - 6,
                            style: .continuous
                        )
                    )

                Capsule()
                    .fill(Color.black)
                    .frame(width: phoneWidth * 0.31, height: phoneWidth * 0.085)
                    .offset(y: -phoneHeight * 0.455)

                RoundedRectangle(cornerRadius: phoneCornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            }
            .frame(width: phoneWidth, height: phoneHeight)
            .shadow(color: .black.opacity(0.52), radius: 20, y: 13)
            .offset(y: -size.height * 0.115)
        }
        .accessibilityHidden(true)
    }

    private func englishStampCollage(size: CGSize) -> some View {
        ZStack {
            Color(red: 0.80, green: 0.76, blue: 0.67)

            onboardingStamp(
                "onboardingFR5Stamp1",
                width: size.width * 0.72,
                rotation: -12,
                x: -size.width * 0.30,
                y: -size.height * 0.34,
                opacity: 0.58
            )

            onboardingStamp(
                "onboardingFR5Stamp2",
                width: size.width * 0.50,
                rotation: 9,
                x: size.width * 0.32,
                y: -size.height * 0.31,
                opacity: 0.54
            )

            onboardingStamp(
                "onboardingFR5Stamp3",
                width: size.width * 0.62,
                rotation: 7,
                x: size.width * 0.35,
                y: -size.height * 0.02,
                opacity: 0.42
            )

            onboardingStamp(
                "onboardingFR5Stamp4",
                width: size.width * 0.50,
                rotation: -8,
                x: -size.width * 0.37,
                y: size.height * 0.03,
                opacity: 0.44
            )

            onboardingStamp(
                "onboardingFR5Stamp5",
                width: size.width * 0.44,
                rotation: 11,
                x: size.width * 0.34,
                y: size.height * 0.35,
                opacity: 0.50
            )

            onboardingStamp(
                "onboardingFR5Stamp6",
                width: size.width * 0.40,
                rotation: -10,
                x: -size.width * 0.35,
                y: size.height * 0.36,
                opacity: 0.52
            )

            Color(red: 0.10, green: 0.12, blue: 0.15).opacity(0.18)
        }
    }

    private func onboardingPhone(
        imageName: String,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.black)

            Image(imageName)
                .resizable()
                .scaledToFill()
                .frame(width: width - 12, height: height - 12)
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: cornerRadius - 6,
                        style: .continuous
                    )
                )

            Capsule()
                .fill(Color.black)
                .frame(width: width * 0.31, height: width * 0.085)
                .offset(y: -height * 0.455)

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.52), radius: 20, y: 13)
    }

    private func onboardingStamp(
        _ imageName: String,
        width: CGFloat,
        rotation: Double,
        x: CGFloat,
        y: CGFloat,
        opacity: Double
    ) -> some View {
        Image(imageName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: width)
            .rotationEffect(.degrees(rotation))
            .offset(x: x, y: y)
            .opacity(opacity)
            .blendMode(.multiply)
    }

    private func frenchHistorySlideArtwork(size: CGSize) -> some View {
        let panelWidth = min(size.width * 0.86, 360)

        return ZStack {
            Color(red: 0.95, green: 0.95, blue: 0.92)

            Image("onboardingFR5Stamp1")
                .resizable()
                .scaledToFit()
                .frame(width: size.width * 0.72)
                .rotationEffect(.degrees(-12))
                .offset(x: -size.width * 0.30, y: -size.height * 0.34)

            Image("onboardingFR5Stamp2")
                .resizable()
                .scaledToFit()
                .frame(width: size.width * 0.50)
                .rotationEffect(.degrees(9))
                .offset(x: size.width * 0.32, y: -size.height * 0.32)

            Image("onboardingFR5Stamp3")
                .resizable()
                .scaledToFit()
                .frame(width: size.width * 0.66)
                .rotationEffect(.degrees(7))
                .offset(x: size.width * 0.36, y: size.height * 0.01)

            Image("onboardingFR5Stamp4")
                .resizable()
                .scaledToFit()
                .frame(width: size.width * 0.52)
                .rotationEffect(.degrees(-8))
                .offset(x: -size.width * 0.36, y: size.height * 0.05)

            Image("onboardingFR5Stamp5")
                .resizable()
                .scaledToFit()
                .frame(width: size.width * 0.42)
                .rotationEffect(.degrees(11))
                .offset(x: size.width * 0.34, y: size.height * 0.35)

            Image("onboardingFR5Stamp6")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size.width * 0.40)
                .rotationEffect(.degrees(-10))
                .offset(x: -size.width * 0.35, y: size.height * 0.36)

            Color.white.opacity(0.62)

            VStack(spacing: -18) {
                framedHistoryImage(
                    "onboardingFR5Web",
                    width: panelWidth,
                    height: size.height * 0.30,
                    fitEntireImage: true
                )

                polaroidHistoryImage(
                    width: panelWidth * 0.88,
                    height: size.height * 0.225
                )
                .rotationEffect(.degrees(-2.2))
                .offset(x: -4)
                .zIndex(1)
            }
            .offset(y: -size.height * 0.18)
        }
        .accessibilityHidden(true)
    }

    private func framedHistoryImage(
        _ imageName: String,
        width: CGFloat,
        height: CGFloat,
        fitEntireImage: Bool = false
    ) -> some View {
        ZStack {
            Color.white

            if fitEntireImage {
                Image(imageName)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
            }
        }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.black.opacity(0.14), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
    }

    private func polaroidHistoryImage(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Image("onboardingFR5Computer")
                .resizable()
                .scaledToFill()
                .frame(width: width - 22, height: height * 0.72)
                .clipped()
                .padding(.top, 11)

            ZStack {
                Color(red: 0.96, green: 0.95, blue: 0.90)

                Text("2001")
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .italic()
                    .foregroundStyle(Color.black.opacity(0.62))
                    .rotationEffect(.degrees(-3))
                    .offset(x: 5, y: -1)
            }
            .frame(height: height * 0.28 - 11)
        }
        .frame(width: width, height: height)
        .background(Color(red: 0.97, green: 0.96, blue: 0.91))
        .overlay {
            Rectangle()
                .stroke(Color.black.opacity(0.24), lineWidth: 1.5)
        }
        .shadow(color: .black.opacity(0.20), radius: 3, x: 1, y: 3)
        .shadow(color: .black.opacity(0.52), radius: 18, x: 5, y: 15)
    }

    private func frenchPhoneSlideArtwork(
        backgroundName: String,
        phoneImageName: String,
        size: CGSize
    ) -> some View {
        let phoneWidth = min(size.width * 0.70, 310)
        let phoneHeight = phoneWidth * 2.17
        let phoneCornerRadius = phoneWidth * 0.14

        return ZStack {
            Image(backgroundName)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()

            ZStack {
                RoundedRectangle(cornerRadius: phoneCornerRadius, style: .continuous)
                    .fill(Color.black)

                Image(phoneImageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: phoneWidth - 12, height: phoneHeight - 12)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: phoneCornerRadius - 6,
                            style: .continuous
                        )
                    )

                Capsule()
                    .fill(Color.black)
                    .frame(width: phoneWidth * 0.31, height: phoneWidth * 0.085)
                    .offset(y: -phoneHeight * 0.455)

                RoundedRectangle(cornerRadius: phoneCornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.20), lineWidth: 1)
            }
            .frame(width: phoneWidth, height: phoneHeight)
            .shadow(color: .black.opacity(0.48), radius: 18, y: 12)
            .offset(y: -size.height * 0.075)
        }
        .accessibilityHidden(true)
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

                Text("Illustration coming soon")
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
