import RingCore
import SwiftUI

/// Draggable, editable child-item row inside `FolderPickerTabView`.
struct FolderItemRowView: View {
    let item: FolderItem
    @Binding var folderItems: [FolderItem]
    let iconProvider: SlotIconProvider
    let isDark: Bool
    let isEditing: Bool
    @Binding var draggedItemID: UUID?
    @Binding var dragStartIndex: Int?
    @Binding var dragTranslationY: CGFloat
    @Binding var hoveredItemID: UUID?
    let coordinateSpaceName: String
    let rowHeight: CGFloat
    let rowStride: CGFloat
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onResetDrag: () -> Void
    @ObservedObject private var localization = AppLocalization.shared

    private var canReorder: Bool { folderItems.count > 1 }
    private var isDragging: Bool { draggedItemID == item.id }
    private var isHovered: Bool { hoveredItemID == item.id }
    private var currentIndex: Int {
        folderItems.firstIndex(where: { $0.id == item.id }) ?? 0
    }

    private var visualOffsetY: CGFloat {
        guard isDragging, let startIndex = dragStartIndex else { return 0 }
        let rawOffset = FolderItemReorder.visualOffsetY(startIndex: startIndex,
                                                        currentIndex: currentIndex,
                                                        translationY: dragTranslationY,
                                                        rowStride: rowStride)
        let minOffset = -CGFloat(currentIndex) * rowStride - rowStride * 0.45
        let maxOffset = CGFloat(max(folderItems.count - 1 - currentIndex, 0)) * rowStride + rowStride * 0.45
        return min(max(rawOffset, minOffset), maxOffset)
    }

    private var rowFill: Color {
        if isDragging { return HTMLSpecs.elevatedSurface }
        if isEditing { return HTMLSpecs.accentBlue.opacity(0.08) }
        if isHovered && canReorder { return HTMLSpecs.hoverBackground }
        return HTMLSpecs.itemSurface
    }

    private var borderColor: Color {
        if isDragging { return HTMLSpecs.accentBlue.opacity(0.45) }
        if isEditing { return HTMLSpecs.accentBlue.opacity(0.55) }
        return Color.clear
    }

    var body: some View {
        let dragGesture = DragGesture(minimumDistance: 4,
                                      coordinateSpace: .named(coordinateSpaceName))
            .onChanged { value in
                guard folderItems.count > 1 else { return }
                if draggedItemID == nil {
                    guard let initialIdx = folderItems.firstIndex(where: { $0.id == item.id }) else { return }
                    draggedItemID = item.id
                    dragStartIndex = initialIdx
                }
                guard draggedItemID == item.id,
                      let startIdx = dragStartIndex,
                      let activeIdx = folderItems.firstIndex(where: { $0.id == item.id }) else {
                    return
                }
                let translationY = value.location.y - value.startLocation.y
                dragTranslationY = translationY
                let targetIdx = FolderItemReorder.targetIndex(startIndex: startIdx,
                                                              translationY: translationY,
                                                              rowStride: rowStride,
                                                              count: folderItems.count)
                if targetIdx != activeIdx {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        FolderItemReorder.move(&folderItems, from: activeIdx, to: targetIdx)
                    }
                }
            }
            .onEnded { _ in
                guard draggedItemID == item.id || draggedItemID == nil else { return }
                withAnimation(.easeOut(duration: 0.14)) {
                    onResetDrag()
                }
            }

        return HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(canReorder ? (isDragging ? HTMLSpecs.textBodyMuted : HTMLSpecs.textTertiary) : HTMLSpecs.textQuaternary)
                .frame(width: 14)

            Image(nsImage: iconProvider.icon(for: item.action,
                                             size: CGSize(width: 22, height: 22),
                                             allowStale: true,
                                             isDark: isDark))
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            Text(item.displayName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(HTMLSpecs.textColor)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(Self.typeLabel(for: item.action))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(HTMLSpecs.badgeBackground)
                )

            if isEditing {
                Text(RingLocalization.text(.folderRowEditing))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(HTMLSpecs.accentBlue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(HTMLSpecs.accentBlue.opacity(0.14))
                    )
            }

            Spacer(minLength: 4)

            if item.action.isEditableInFolder {
                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isEditing ? HTMLSpecs.accentBlue : HTMLSpecs.textTertiary)
                .pointingHandCursor(enabled: draggedItemID == nil)
                .help(RingLocalization.text(.folderRowEditHelp))
            }

            Button {
                onDelete()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(HTMLSpecs.textTertiary)
            .pointingHandCursor(enabled: draggedItemID == nil)
            .help(RingLocalization.text(.folderRowDeleteHelp))
        }
        .padding(.horizontal, 8)
        .frame(height: rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .shadow(color: isDragging ? HTMLSpecs.cardShadowColor : .clear,
                radius: isDragging ? 6 : 0,
                x: 0,
                y: isDragging ? 3 : 0)
        .contentShape(Rectangle())
        .interactiveCursor(isDragging ? .closedHand : .openHand, enabled: canReorder, placement: .background)
        .onHover { inside in
            if inside {
                hoveredItemID = item.id
            } else if hoveredItemID == item.id {
                hoveredItemID = nil
            }
        }
        .offset(y: visualOffsetY)
        .zIndex(isDragging ? 10 : 0)
        .gesture(dragGesture, including: canReorder ? .all : .subviews)
    }

    private static func typeLabel(for action: LeafSlotAction) -> String {
        switch action {
        case .app: return RingLocalization.text(.typeApp)
        case .webURL: return RingLocalization.text(.typeWebURL)
        case .file(let file): return RingLocalization.text(file.isDirectory ? .typeDirectory : .typeFile)
        case .systemAction: return RingLocalization.text(.typeSystemShort)
        case .shortcut: return RingLocalization.text(.typeShortcutShort)
        }
    }
}
