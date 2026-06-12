import SwiftUI

struct StampThumbnail: View {
    let image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.tertiarySystemFill))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Image(systemName: "postage")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 84, height: 62)
        .clipped()
    }
}

