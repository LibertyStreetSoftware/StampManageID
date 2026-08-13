import SwiftUI

struct SelectedImageView: View {
    let title: String
    let image: UIImage?
    var showsTitle = true
    var showsAdjustmentHint = false
    var isScanning = false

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
                    ScannableStampImage(image: image, isScanning: isScanning)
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
            .frame(height: 300)
        }
    }
}

private struct ScannableStampImage: View {
    let image: UIImage
    let isScanning: Bool

    var body: some View {
        GeometryReader { proxy in
            let rect = imageRect(for: image, in: proxy.size, padding: 8)

            ZStack {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .position(x: rect.midX, y: rect.midY)

                if isScanning {
                    StampScanLine()
                        .frame(width: rect.width, height: rect.height)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .position(x: rect.midX, y: rect.midY)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: isScanning)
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

private struct StampScanLine: View {
    @State private var isAtBottom = false

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)

            ZStack {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.stampTeal.opacity(0),
                                Color.stampTeal.opacity(0.24),
                                Color.stampTeal.opacity(0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 32)

                Rectangle()
                    .fill(Color.white.opacity(0.95))
                    .frame(height: 2)
                    .shadow(color: Color.stampTeal.opacity(0.9), radius: 8, y: 0)
                    .overlay(
                        Rectangle()
                            .fill(Color.stampTeal.opacity(0.9))
                            .frame(height: 1)
                            .offset(y: 2)
                    )
            }
            .position(x: proxy.size.width / 2, y: isAtBottom ? height - 4 : 4)
            .onAppear {
                isAtBottom = false
                withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                    isAtBottom = true
                }
            }
            .onDisappear {
                isAtBottom = false
            }
        }
        .allowsHitTesting(false)
    }
}
