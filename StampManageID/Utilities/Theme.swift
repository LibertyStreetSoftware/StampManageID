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

