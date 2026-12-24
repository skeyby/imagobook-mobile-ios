import OpenBookCore
import SwiftUI

/// Only the first preview is loaded before consent. Its image is always blurred;
/// the carousel, author, alt text and reaction actions are not created here.
struct PhotoContentWarningView: View {
    let photo: Media?
    let warning: String?
    var preferredHeight: CGFloat? = nil
    let onReveal: () -> Void
    @State private var width: CGFloat = 0
    @State private var loadedAspectRatio: CGFloat?

    private var aspectRatio: CGFloat {
        if let loadedAspectRatio { return loadedAspectRatio }
        if let photo, let width = photo.mediaWidth, let height = photo.mediaHeight, width > 0, height > 0 {
            return CGFloat(width) / CGFloat(height)
        }
        return 1
    }

    private var warningText: String? {
        warning.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    var body: some View {
        Button(action: onReveal) {
            VStack(spacing: 12) {
                Label(L10n.text("warning.title"), systemImage: "eye.slash")
                    .font(.subheadline.weight(.medium))
                if let warningText {
                    Text(warningText).font(.headline)
                }
                #if os(macOS)
                Text(L10n.text("warning.click")).font(.subheadline)
                #else
                Text(L10n.text("warning.tap")).font(.subheadline)
                #endif
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.primary)
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(24)
            .frame(maxWidth: .infinity)
            .frame(minHeight: preferredHeight ?? (width > 0 ? width / aspectRatio : 240))
            .background {
                GeometryReader { geometry in
                    Rectangle().fill(.quaternary)
                        .overlay {
                            if let photo, let preview = photo.imagePreviewURL {
                                AsyncImage(url: preview) { phase in
                                    if let image = phase.image {
                                        FullWidthPhoto(image: image, width: geometry.size.width) { ratio in
                                            guard ratio.isFinite, ratio > 0, loadedAspectRatio != ratio else { return }
                                            loadedAspectRatio = ratio
                                        }
                                        // Overscan keeps blur edges out of the card. Text can
                                        // expand its height for large type or long warnings.
                                        .scaleEffect(max(1.15, geometry.size.height / max(1, geometry.size.width / aspectRatio) * 1.15))
                                        .frame(width: geometry.size.width, height: geometry.size.height)
                                        .blur(radius: max(40, geometry.size.width * 0.14), opaque: true)
                                    }
                                }
                            }
                        }
                        .clipped()
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(warningText.map { L10n.text("warning.description", $0) } ?? L10n.text("warning.title"))
        .accessibilityHint(L10n.text("warning.showMedia"))
        .accessibilityIdentifier("content-warning-reveal")
    }
}
