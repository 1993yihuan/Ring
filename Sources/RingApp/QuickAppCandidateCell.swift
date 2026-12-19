import AppKit
import RingCore
import SwiftUI

/// Isolated grid cell for `QuickAppPickerView` so pointer hover only re-renders a single
/// cell and off-screen icons load asynchronously without blocking the main thread.
struct QuickAppCandidateCell: View {
    let candidate: QuickAppCandidate
    let isSelected: Bool
    let iconProvider: SlotIconProvider
    let onSelect: () -> Void

    @State private var isHovered: Bool = false
    @State private var loadedIcon: NSImage?

    var body: some View {
        let cachedIcon = loadedIcon ?? iconProvider.cachedCandidateIconIfPresent(for: candidate)
        Button(action: onSelect) {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    if let cachedIcon {
                        Image(nsImage: cachedIcon)
                            .resizable()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(HTMLSpecs.badgeBackground)
                            .frame(width: 44, height: 44)
                    }

                    if candidate.isRunning {
                        Circle()
                            .fill(Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255))
                            .frame(width: 7.5, height: 7.5)
                            .overlay(Circle().stroke(HTMLSpecs.avatarDotBorder, lineWidth: 1.5))
                            .offset(x: 2, y: -2)
                    }
                }

                Text(candidate.name)
                    .font(.system(size: 12, weight: .medium))
                    .frame(height: 18)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(HTMLSpecs.textColor)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? HTMLSpecs.accentBlue.opacity(0.07) : (isHovered ? HTMLSpecs.hoverBackground : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(isSelected ? HTMLSpecs.accentBlue.opacity(0.42) : Color.clear, lineWidth: 1)
                    .padding(-1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { inside in
            isHovered = inside
        }
        .task(id: candidate.path) {
            if let existing = iconProvider.cachedCandidateIconIfPresent(for: candidate) {
                loadedIcon = existing
                return
            }
            let image = await iconProvider.loadCandidateIcon(candidate, size: CGSize(width: 44, height: 44))
            guard !Task.isCancelled else { return }
            loadedIcon = image
        }
    }
}
