import OpenBookCore
import SwiftUI

/// Only the first preview is loaded before consent. Its image is always blurred;
/// the carousel, author, alt text and reaction actions are not created here.
struct PhotoContentWarningView: View {
    let photo: Media?
    let warning: String?
    var preferredHeight: CGFloat? = nil
    let onReveal: () -> Void

    private var placeholderRatio: CGFloat {
        if let photo, let width = photo.mediaWidth, let height = photo.mediaHeight, width > 0, height > 0 {
            return CGFloat(width) / CGFloat(height)
        }
        return 1
    }

    private var warningText: String? {
        mediaWarningText(warning)
    }

    var body: some View {
        Button(action: onReveal) {
            RemoteImage(url: photo?.imagePreviewURL, pixelBudget: .thumbnail) { phase in
                ZStack {
                    // Let SwiftUI measure the preview and the label in the same pass.
                    // Writing the measured ratio back to state can cycle during scrolling.
                    if let preferredHeight {
                        Color.clear.frame(height: preferredHeight)
                    } else if let image = phase.image {
                        image.resizable().scaledToFit()
                            .fixedSize(horizontal: false, vertical: true)
                            .hidden()
                    } else {
                        Color.clear.aspectRatio(placeholderRatio, contentMode: .fit)
                    }
                    warningLabel
                }
                .background {
                    SensitiveMediaBackdrop(image: phase.image)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(warningText.map { L10n.text("warning.description", $0) } ?? L10n.text("warning.title"))
        .accessibilityHint(L10n.text("warning.showMedia"))
        .accessibilityIdentifier("content-warning-reveal")
    }

    private var warningLabel: some View {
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
    }
}

func mediaWarningText(_ warning: String?) -> String? {
    warning.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
}

/// The caller supplies only the first preview, never a clear-image fallback or player.
struct SensitiveMediaBackdrop: View {
    let image: Image?

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    GeometryReader { geometry in
                        image.resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .scaleEffect(1.15)
                            .blur(radius: max(40, geometry.size.width * 0.14), opaque: true)
                    }
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
