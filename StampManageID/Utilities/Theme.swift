import SwiftUI

extension Color {
    static let stampBlue = Color(red: 0.20, green: 0.54, blue: 0.74)
    static let stampTeal = Color(red: 0.33, green: 0.70, blue: 0.63)
    static let stampInk = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let stampPanel = Color(red: 0.11, green: 0.11, blue: 0.12)
}

extension View {
    func stampCardStyle() -> some View {
        self
            .background(.thinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 8)
    }
}

enum WorldMapColorScale {
    static let uncollected = Color(red: 0.19, green: 0.24, blue: 0.31)
    static let tier1 = Color(red: 0.19, green: 0.54, blue: 0.63) // 1-4
    static let tier2 = Color(red: 0.13, green: 0.70, blue: 0.65) // 5-19
    static let tier3 = Color(red: 0.19, green: 0.82, blue: 0.56) // 20-49
    static let tier4 = Color(red: 0.95, green: 0.75, blue: 0.22) // 50+

    static func color(for stampCount: Int) -> Color {
        switch stampCount {
        case ...0: return uncollected
        case 1...4: return tier1
        case 5...19: return tier2
        case 20...49: return tier3
        default: return tier4
        }
    }

    static func badgeForeground(for stampCount: Int) -> Color {
        switch stampCount {
        case 50...: return Color(red: 0.80, green: 0.56, blue: 0.04)
        default: return Color.stampTeal
        }
    }
}
