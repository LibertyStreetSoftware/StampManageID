import SwiftUI

/// Keep short topics together and give long ones the full row before wrapping text.
struct StampTopicLayout: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(subviews, width: bounds.width).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var size = CGSize.zero
        var origin = CGPoint.zero
        for view in subviews {
            var chip = view.sizeThatFits(.unspecified)
            if chip.width > width {
                chip = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if origin.x > 0, origin.x + chip.width > width {
                origin = CGPoint(x: 0, y: size.height + spacing)
            }
            let frame = CGRect(origin: origin, size: chip)
            frames.append(frame)
            size.width = max(size.width, frame.maxX)
            size.height = max(size.height, frame.maxY)
            origin.x = frame.maxX + spacing
        }
        return (size, frames)
    }
}

struct StampTopicLabel: View {
    let topic: String
    var isHighlighted = false

    var body: some View {
        HStack(spacing: 6) {
            Text(TopicIcon.symbol(for: topic))
                .fixedSize()
                .textSelection(.disabled)
                .accessibilityHidden(true)
            Text(localizedTopicName(topic))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isHighlighted ? .white : Color.stampTeal)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.stampTeal.opacity(isHighlighted ? 0.34 : 0.18), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 18).stroke(Color.stampTeal.opacity(0.95), lineWidth: 2)
            }
        }
    }
}
