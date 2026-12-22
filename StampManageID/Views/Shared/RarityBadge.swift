import SwiftUI

struct RarityBadge: View {
    let value: Int
    @ScaledMetric(relativeTo: .callout) private var diameter: CGFloat = 31

    // Keep each level the same shade from pale gold (#FFF3D3) to gold (#FFB400).
    private var gold: Color {
        let intensity = Double(value - 1) / 9
        return Color(red: 1, green: (243 - 63 * intensity) / 255, blue: 211 * (1 - intensity) / 255)
    }

    var body: some View {
        Text("\(value)")
            .font(.callout.bold())
            .monospacedDigit()
            .foregroundStyle(Color.stampInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: diameter, height: diameter)
            .background(gold, in: Circle())
            .accessibilityLabel(Text("\(value) out of 10"))
    }
}
