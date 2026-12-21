import SwiftUI

enum StampScanPhase {
    case idle, scanning, identified, failed

    var isBusy: Bool { self == .scanning || self == .identified }
}

extension Binding where Value == StampScanPhase {
    @MainActor
    func confirmIdentification(title: String) async throws {
        try Task.checkCancellation()
        // The decoder can supply an empty placeholder when no stamps were returned.
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StampIdentificationError.invalidResponse
        }
        wrappedValue = .identified
        try await Task.sleep(for: .milliseconds(750))
    }
}

// The fold can run through either axis. Stay in a single coordinate
// system so the camera preview, crop handles and touch targets agree.
struct StampPhotoPanels {
    let photo: CGRect
    let controls: CGRect

    init?(bounds: CGRect, division: CGRect) {
        guard bounds.contains(CGPoint(x: division.midX, y: division.midY)) else { return nil }
        if division.height > division.width {
            photo = CGRect(x: bounds.minX, y: bounds.minY, width: division.minX - bounds.minX, height: bounds.height)
            controls = CGRect(x: division.maxX, y: bounds.minY, width: bounds.maxX - division.maxX, height: bounds.height)
        } else {
            photo = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: division.minY - bounds.minY)
            controls = CGRect(x: bounds.minX, y: division.maxY, width: bounds.width, height: bounds.maxY - division.maxY)
        }
        guard min(photo.width, controls.width) >= 300,
              min(photo.height, controls.height) >= 300 else { return nil }
    }
}

extension GeometryProxy {
    var stampPhotoPanels: StampPhotoPanels? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), let fold = reservedRegions(kind: .division).first {
            return StampPhotoPanels(bounds: CGRect(origin: .zero, size: size), division: fold.frame)
        }
        #endif
        return nil
    }
}

// Only the content moves. Pickers, tasks and the result stay attached to
// the same parent when the window changes between compact and regular.
struct StampPanelLayout<Preview: View, Controls: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var splitsWhenFlat = true
    var spacing: CGFloat = 18
    @ViewBuilder var preview: (Bool) -> Preview
    @ViewBuilder var controls: (Bool) -> Controls

    var body: some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            GeometryReader { proxy in
                // A split navigation column already fits on its own side
                // in book mode. Only split it again if it spans a fold.
                if proxy.stampPhotoPanels != nil || (splitsWhenFlat && horizontalSizeClass == .regular) {
                    ArrangementView {
                        panel { preview(true) }
                    } secondary: {
                        panel { controls(true) }
                    }
                    .arrangementViewStyle(.split)
                } else {
                    combined
                }
            }
        } else {
            combined
        }
        #else
        combined
        #endif
    }

    private var combined: some View {
        panel {
            preview(false)
            controls(false)
        }
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
    }
}

struct SelectedImageView: View {
    let title: String
    let image: UIImage?
    var showsTitle = true
    var showsAdjustmentHint = false
    var scanPhase: StampScanPhase = .idle
    var fillsPanel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .layoutPriority(1)

                    if showsAdjustmentHint, image != nil {
                        Spacer(minLength: 4)

                        Text("Touch and hold to adjust")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .multilineTextAlignment(.trailing)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
                if let image {
                    ScannableStampImage(image: image, scanPhase: scanPhase)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "photo")
                            .font(.system(size: 32, weight: .semibold))
                        Text("Add a stamp image")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .containerRelativeFrame(.vertical) { height, _ in
                if fillsPanel {
                    return max(170, height - 40 - (showsTitle ? 42 : 0))
                }
                return min(300, max(170, height * 0.39))
            }
        }
    }
}

private struct ScannableStampImage: View {
    let image: UIImage
    let scanPhase: StampScanPhase

    var body: some View {
        GeometryReader { proxy in
            let rect = imageRect(for: image, in: proxy.size, padding: 8)

            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { StampScanOverlay(phase: scanPhase) }
                .position(x: rect.midX, y: rect.midY)
        }
        .padding(8)
    }

    private func imageRect(for image: UIImage, in size: CGSize, padding: CGFloat) -> CGRect {
        guard image.size.width > 0, image.size.height > 0 else {
            return CGRect(origin: CGPoint(x: padding, y: padding), size: size)
        }

        let availableSize = CGSize(
            width: max(size.width - padding * 2, 1),
            height: max(size.height - padding * 2, 1)
        )
        let scale = min(availableSize.width / image.size.width, availableSize.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        return CGRect(
            x: (size.width - drawSize.width) / 2,
            y: (size.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
    }
}

struct StampScanOverlay: View {
    let phase: StampScanPhase
    var isThumbnail = false
    @State private var sawScan = false

    var body: some View {
        GeometryReader { proxy in
            let cornerRadius: CGFloat = isThumbnail ? 10 : 14
            let badgeSize: CGFloat = isThumbnail ? min(26, proxy.size.width * 0.42) : 50
            let inset = badgeSize * 0.32

            ZStack {
                if phase == .scanning {
                    StampScanLine(cornerRadius: cornerRadius, isThumbnail: isThumbnail)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .onAppear { sawScan = true }
                        .transition(.opacity)
                } else if phase == .identified || phase == .failed {
                    StampScanBadge(failed: phase == .failed, animate: !isThumbnail || sawScan)
                        .id(phase)
                        .scaleEffect(badgeSize / 50)
                        .position(x: proxy.size.width - inset, y: proxy.size.height - inset)
                        .zIndex(1)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: phase)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StampScanBadge: View {
    let failed: Bool
    let animate: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    private var complete: Bool { appeared || reduceMotion || !animate }

    var body: some View {
        ZStack {
            Circle()
                .fill(failed ? Color(red: 0.82, green: 0.1, blue: 0.14) : Color(red: 0, green: 0.54, blue: 0.275))
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)

            Path { path in
                if failed {
                    path.move(to: CGPoint(x: 16, y: 16))
                    path.addLine(to: CGPoint(x: 34, y: 34))
                    path.move(to: CGPoint(x: 34, y: 16))
                    path.addLine(to: CGPoint(x: 16, y: 34))
                } else {
                    path.move(to: CGPoint(x: 14, y: 25))
                    path.addLine(to: CGPoint(x: 22, y: 33))
                    path.addLine(to: CGPoint(x: 37, y: 17))
                }
            }
            .trim(from: 0, to: complete ? 1 : 0)
            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.24).delay(0.1), value: appeared)
        }
        .frame(width: 50, height: 50)
        .scaleEffect(complete ? 1 : 0.55)
        .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.35), value: appeared)
        .onAppear { appeared = true }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct StampScanLine: View {
    let cornerRadius: CGFloat
    let isThumbnail: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let blue = Color(red: 0, green: 0.55, blue: 1)
    private let cyan = Color(red: 0, green: 0.9, blue: 1)

    var body: some View {
        GeometryReader { proxy in
            if reduceMotion {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(cyan, lineWidth: isThumbnail ? 2 : 3)
            } else {
                beam
                    .scaleEffect(y: isThumbnail ? 0.5 : 1)
                    .keyframeAnimator(initialValue: CGFloat.zero) { content, progress in
                        // Fade at both edges so the return to the top is invisible.
                        content
                            .opacity(Double(min(1, progress * 10, (1 - progress) * 10)))
                            .position(x: proxy.size.width / 2, y: proxy.size.height * progress)
                    } keyframes: { _ in
                        LinearKeyframe(1, duration: 2.05)
                        MoveKeyframe(0)
                        LinearKeyframe(0, duration: 0.15)
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var beam: some View {
        ZStack {
            // A longer trail above the bright core emphasizes the downward sweep.
            LinearGradient(
                stops: [
                    .init(color: blue.opacity(0), location: 0),
                    .init(color: blue.opacity(0.22), location: 0.48),
                    .init(color: cyan.opacity(0.65), location: 0.72),
                    .init(color: blue.opacity(0.28), location: 0.8),
                    .init(color: blue.opacity(0), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 72)
            .offset(y: -16)

            Capsule()
                .fill(blue)
                .frame(height: 7)
                .shadow(color: blue, radius: 9)
                .shadow(color: cyan, radius: 4)
            Capsule()
                .fill(Color(red: 0.76, green: 1, blue: 1))
                .frame(height: 3)
                .shadow(color: cyan, radius: 2)
        }
    }
}
