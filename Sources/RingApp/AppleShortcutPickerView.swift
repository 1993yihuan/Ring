import AppKit
import RingCore
import SwiftUI

/// Shared Apple Shortcuts picker used by the top-level "快捷功能" tab,
/// the "文件夹" child-item builder, and the folder in-place item editor.
struct AppleShortcutPickerView: View {
    @Binding var draft: ShortcutDraft
    @Binding var searchText: String
    let candidates: [AppleShortcutCandidate]
    let isLoading: Bool
    let hasLoaded: Bool
    let scanError: String?
    let iconProvider: SlotIconProvider
    var compact: Bool = false
    var saveButtonTitle: String? = RingLocalization.text(.commonSave)
    let onRefresh: () -> Void
    let onCommit: (ShortcutReference) -> Void

    @ObservedObject private var localization = AppLocalization.shared
    @State private var hoveredCandidateID: String?
    @State private var isCustomIconExpanded: Bool = false

    private var filteredCandidates: [AppleShortcutCandidate] {
        AppleShortcutFilter.filter(candidates, query: searchText)
    }

    private var isDraftMissingOnMac: Bool {
        hasLoaded && !isLoading && scanError == nil && draft.isValid && draft.isMissingFromInstalled(candidates)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 10) {
            searchHeader

            if isDraftMissingOnMac {
                missingBadgeBanner
            }

            candidateListArea

            if draft.isValid {
                displayNameRow
                CustomIconDisclosureBlock(
                    customIcon: $draft.customIcon,
                    isExpanded: $isCustomIconExpanded,
                    defaultPreviewImage: iconProvider.shortcutIcon(size: CGSize(width: 36, height: 36)),
                    iconProvider: iconProvider,
                    compact: true
                )
            }
        }
        .onChange(of: draft.isValid) { isValid in
            if !isValid {
                isCustomIconExpanded = false
            }
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5))
                .foregroundStyle(HTMLSpecs.textTertiary)

            TextField(
                RingLocalization.text(.shortcutSearchPlaceholder),
                text: $searchText,
                prompt: Text(RingLocalization.text(.shortcutSearchPlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .foregroundColor(HTMLSpecs.textColor)

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(HTMLSpecs.textTertiary)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }

            if !candidates.isEmpty {
                Text(RingLocalization.format(.commonTotalCount, filteredCandidates.count))
                    .font(.system(size: 10.5))
                    .foregroundStyle(HTMLSpecs.textTertiary)
            }

            Button {
                onRefresh()
            } label: {
                HStack(spacing: 3) {
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    Text(RingLocalization.text(.shortcutRefresh))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(HTMLSpecs.accentBlue)
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .disabled(isLoading)
            .help(RingLocalization.text(.shortcutRefreshHelp))
        }
        .padding(.horizontal, 9)
        .frame(height: compact ? 28 : 30)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(HTMLSpecs.elevatedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(HTMLSpecs.popoverBorder, lineWidth: 1)
        )
    }

    private var missingBadgeBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(Color.orange)

            Text(draft.trimmedShortcutName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.textColor)
                .lineLimit(1)
                .truncationMode(.tail)

            Text(RingLocalization.text(.shortcutNotFoundOnMac))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.orange.opacity(0.14))
                )

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var candidateListArea: some View {
        if isLoading && candidates.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(RingLocalization.text(.shortcutLoading))
                    .font(.system(size: 11.5))
                    .foregroundStyle(HTMLSpecs.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 84 : 104)
            .background(emptyBoxBackground)
        } else if let scanError, candidates.isEmpty {
            VStack(spacing: 6) {
                Text(scanError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
                Button(RingLocalization.text(.shortcutRetry)) {
                    onRefresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .background(emptyBoxBackground)
        } else if candidates.isEmpty {
            VStack(spacing: 6) {
                Text(RingLocalization.text(.shortcutEmptyTitle))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(HTMLSpecs.textBodyMuted)
                Text(RingLocalization.text(.shortcutEmptySubtitle))
                    .font(.system(size: 11))
                    .foregroundStyle(HTMLSpecs.textTertiary)
                Button(RingLocalization.text(.shortcutOpenApp)) {
                    openShortcutsApp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .background(emptyBoxBackground)
        } else if filteredCandidates.isEmpty {
            Text(RingLocalization.format(.shortcutNoMatch, searchText))
                .font(.system(size: 11.5))
                .foregroundStyle(HTMLSpecs.textTertiary)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 76 : 92)
                .background(emptyBoxBackground)
        } else {
            let listHeight: CGFloat = compact ? 112 : 132
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 4) {
                    ForEach(filteredCandidates) { candidate in
                        candidateRow(candidate)
                    }
                }
                .padding(4)
            }
            .frame(height: min(listHeight, CGFloat(filteredCandidates.count) * 32 + 8))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(HTMLSpecs.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(HTMLSpecs.hairlineBorder, lineWidth: 1)
            )
        }
    }

    private func candidateRow(_ candidate: AppleShortcutCandidate) -> some View {
        let isSelected = draft.matches(candidate: candidate)
        let isHovered = hoveredCandidateID == candidate.id
        return Button {
            draft.selectCandidate(candidate)
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: iconProvider.shortcutIcon(size: CGSize(width: 18, height: 18)))
                    .resizable()
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Text(candidate.name)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(HTMLSpecs.textColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(HTMLSpecs.accentBlue)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected
                            ? HTMLSpecs.accentBlue.opacity(0.11)
                            : (isHovered ? HTMLSpecs.hoverBackground : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .onHover { inside in
            if inside {
                hoveredCandidateID = candidate.id
            } else if hoveredCandidateID == candidate.id {
                hoveredCandidateID = nil
            }
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                draft.selectCandidate(candidate)
                commitCurrentDraft()
            }
        )
    }

    private var displayNameRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(RingLocalization.text(.commonDisplayName))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(HTMLSpecs.textBodyMuted)

            HStack(spacing: 8) {
                TextField(
                    RingLocalization.text(.shortcutNamePlaceholder),
                    text: Binding(
                        get: { draft.displayName },
                        set: { draft.updateDisplayName($0) }
                    ),
                    prompt: Text(RingLocalization.text(.shortcutNamePlaceholder)).foregroundColor(HTMLSpecs.textTertiary)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundColor(HTMLSpecs.textColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(HTMLSpecs.elevatedSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(HTMLSpecs.controlBorder, lineWidth: 1)
                )
                .onSubmit {
                    commitCurrentDraft()
                }

                if let saveButtonTitle {
                    Button(saveButtonTitle) {
                        commitCurrentDraft()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .disabled(!draft.isValid)
                }
            }
        }
    }

    private var emptyBoxBackground: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(HTMLSpecs.elevatedSurfaceSoft)
    }

    private func commitCurrentDraft() {
        guard let ref = draft.buildReference() else { return }
        onCommit(ref)
    }

    private func openShortcutsApp() {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
            NSWorkspace.shared.open(appURL)
            return
        }
        let fallbackURL = URL(fileURLWithPath: "/System/Applications/Shortcuts.app")
        if FileManager.default.fileExists(atPath: fallbackURL.path) {
            NSWorkspace.shared.open(fallbackURL)
        }
    }
}

/// Compact 2-column grid displaying all 6 permission-free macOS system actions.
struct SystemActionGridView: View {
    let iconProvider: SlotIconProvider
    let selectedKind: SystemActionKind?
    var compact: Bool = false
    let onSelect: (SystemActionKind) -> Void

    @ObservedObject private var localization = AppLocalization.shared
    @State private var hoveredKind: SystemActionKind?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(SystemActionKind.allCases, id: \.self) { kind in
                let isSelected = (selectedKind == kind)
                let isHovered = (hoveredKind == kind)
                Button {
                    onSelect(kind)
                } label: {
                    HStack(spacing: compact ? 8 : 10) {
                        let iconSide: CGFloat = compact ? 28 : 34
                        Image(nsImage: iconProvider.systemActionIcon(for: kind, size: CGSize(width: iconSide, height: iconSide)))
                            .resizable()
                            .frame(width: iconSide, height: iconSide)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.defaultDisplayName)
                                .font(.system(size: compact ? 12 : 12.5, weight: .semibold))
                                .foregroundStyle(HTMLSpecs.textColor)
                                .lineLimit(1)

                            Text(kind.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(HTMLSpecs.textSecondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 2)

                        Text(isSelected ? RingLocalization.text(.shortcutSelected) : (compact ? RingLocalization.text(.commonAdd) : RingLocalization.text(.shortcutUse)))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(isSelected ? .white : HTMLSpecs.accentBlue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(isSelected ? HTMLSpecs.accentBlue : HTMLSpecs.accentBlue.opacity(0.10))
                            )
                    }
                    .padding(.horizontal, compact ? 9 : 11)
                    .padding(.vertical, compact ? 8 : 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                isSelected
                                    ? HTMLSpecs.accentBlue.opacity(isHovered ? 0.09 : 0.06)
                                    : (isHovered ? HTMLSpecs.hoverBackground : HTMLSpecs.itemSurface)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isSelected
                                    ? HTMLSpecs.accentBlue.opacity(0.45)
                                    : (isHovered ? HTMLSpecs.controlBorder : HTMLSpecs.footerBorder),
                                lineWidth: 1
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .onHover { inside in
                    if inside {
                        hoveredKind = kind
                    } else if hoveredKind == kind {
                        hoveredKind = nil
                    }
                }
            }
        }
    }
}
