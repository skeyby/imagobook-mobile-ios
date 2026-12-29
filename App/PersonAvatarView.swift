import SwiftUI

/// Public media loading stays separate from the authenticated API transport.
struct PersonAvatarView: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        RemoteImage(url: url, pixelBudget: .icon) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary) }
        }
        .modifier(FeedCircleFrame(diameter: size))
    }
}
