import AppKit
import RingCore
import SwiftUI

/// HTML 原型标准设计规范与动态浅/深色语义令牌
enum HTMLSpecs {
    private struct RGBA: Sendable {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) {
            self.r = r
            self.g = g
            self.b = b
            self.a = a
        }

        static func byte(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1.0) -> RGBA {
            RGBA(CGFloat(r) / 255.0, CGFloat(g) / 255.0, CGFloat(b) / 255.0, a)
        }

        var nsColor: NSColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
    }

    private static func dynamicNSColor(name: String, light: RGBA, dark: RGBA) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            appearance.ringIsDark ? dark.nsColor : light.nsColor
        }
    }

    private static func dynamicColor(name: String, light: RGBA, dark: RGBA) -> Color {
        Color(nsColor: dynamicNSColor(name: name, light: light, dark: dark))
    }

    // 窗口与画布
    static let windowBackgroundNS = dynamicNSColor(
        name: "RingWindowBackground",
        light: .byte(246, 246, 248),
        dark: .byte(28, 28, 30)
    )
    static let windowBackground = Color(nsColor: windowBackgroundNS)

    static let sidebarBackground = dynamicColor(
        name: "RingSidebarBackground",
        light: .byte(242, 243, 245),
        dark: .byte(36, 36, 38)
    )
    static let sidebarSelectedBackground = dynamicColor(
        name: "RingSidebarSelectedBackground",
        light: .byte(223, 223, 225),
        dark: RGBA(1, 1, 1, 0.11)
    )
    static let sidebarBorder = dynamicColor(
        name: "RingSidebarBorder",
        light: RGBA(0, 0, 0, 0.07),
        dark: RGBA(1, 1, 1, 0.08)
    )

    // 文本层级
    static let textColorNS = dynamicNSColor(
        name: "RingTextPrimary",
        light: .byte(29, 29, 31),
        dark: .byte(245, 245, 247)
    )
    static let textColor = Color(nsColor: textColorNS)
    static let textPrimaryMuted = dynamicColor(
        name: "RingTextPrimaryMuted",
        light: RGBA(0, 0, 0, 0.78),
        dark: RGBA(1, 1, 1, 0.88)
    )
    static let textBodyMuted = dynamicColor(
        name: "RingTextBodyMuted",
        light: RGBA(0, 0, 0, 0.65),
        dark: RGBA(1, 1, 1, 0.72)
    )
    static let textSecondary = dynamicColor(
        name: "RingTextSecondary",
        light: RGBA(0, 0, 0, 0.50),
        dark: RGBA(1, 1, 1, 0.56)
    )
    static let textTertiary = dynamicColor(
        name: "RingTextTertiary",
        light: RGBA(0, 0, 0, 0.42),
        dark: RGBA(1, 1, 1, 0.44)
    )
    static let textQuaternary = dynamicColor(
        name: "RingTextQuaternary",
        light: RGBA(0, 0, 0, 0.30),
        dark: RGBA(1, 1, 1, 0.32)
    )

    // 强调色与状态色
    static let accentBlueNS = dynamicNSColor(
        name: "RingAccentBlue",
        light: .byte(0, 122, 255),
        dark: .byte(10, 132, 255)
    )
    static let accentBlue = Color(nsColor: accentBlueNS)
    static let warningText = dynamicColor(
        name: "RingWarningText",
        light: .byte(180, 83, 9),
        dark: .byte(251, 191, 36)
    )
    static let successText = dynamicColor(
        name: "RingSuccessText",
        light: .byte(16, 145, 95),
        dark: .byte(52, 211, 153)
    )

    // 控件卡片与表层 (.mac-card)
    static let cardBackground = dynamicColor(
        name: "RingCardBackground",
        light: RGBA(1, 1, 1, 0.92),
        dark: .byte(40, 40, 43, 0.94)
    )
    static let cardBorder = dynamicColor(
        name: "RingCardBorder",
        light: RGBA(0, 0, 0, 0.06),
        dark: RGBA(1, 1, 1, 0.09)
    )
    static let cardCorner: CGFloat = 12
    static let cardHeight: CGFloat = 60
    static let cardShadowColor = dynamicColor(
        name: "RingCardShadow",
        light: RGBA(0, 0, 0, 0.03),
        dark: RGBA(0, 0, 0, 0.25)
    )

    // 弹窗 / 控件底色与描边
    static let popoverBackground = dynamicColor(
        name: "RingPopoverBackground",
        light: RGBA(1, 1, 1, 0.95),
        dark: .byte(35, 35, 38, 0.96)
    )
    static let popoverBorder = dynamicColor(
        name: "RingPopoverBorder",
        light: RGBA(0, 0, 0, 0.10),
        dark: RGBA(1, 1, 1, 0.12)
    )
    static let popoverFadeBottom = dynamicColor(
        name: "RingPopoverFadeBottom",
        light: RGBA(1, 1, 1, 0.92),
        dark: .byte(35, 35, 38, 0.94)
    )
    static let popoverFadeTop = dynamicColor(
        name: "RingPopoverFadeTop",
        light: RGBA(1, 1, 1, 0.0),
        dark: .byte(35, 35, 38, 0.0)
    )
    static let elevatedSurface = dynamicColor(
        name: "RingElevatedSurface",
        light: RGBA(1, 1, 1, 1.0),
        dark: .byte(54, 54, 58)
    )
    static let elevatedSurfaceSoft = dynamicColor(
        name: "RingElevatedSurfaceSoft",
        light: RGBA(1, 1, 1, 0.85),
        dark: .byte(54, 54, 58, 0.90)
    )
    static let inputBackground = dynamicColor(
        name: "RingInputBackground",
        light: RGBA(0, 0, 0, 0.04),
        dark: RGBA(1, 1, 1, 0.07)
    )
    static let subtleSurface = dynamicColor(
        name: "RingSubtleSurface",
        light: RGBA(0, 0, 0, 0.015),
        dark: RGBA(1, 1, 1, 0.025)
    )
    static let nestedSurface = dynamicColor(
        name: "RingNestedSurface",
        light: RGBA(0, 0, 0, 0.025),
        dark: RGBA(1, 1, 1, 0.045)
    )
    static let itemSurface = dynamicColor(
        name: "RingItemSurface",
        light: RGBA(0, 0, 0, 0.035),
        dark: RGBA(1, 1, 1, 0.055)
    )
    static let controlTrackBackground = dynamicColor(
        name: "RingControlTrackBackground",
        light: RGBA(0, 0, 0, 0.06),
        dark: RGBA(1, 1, 1, 0.08)
    )
    static let controlTrackBorder = dynamicColor(
        name: "RingControlTrackBorder",
        light: RGBA(0, 0, 0, 0.04),
        dark: RGBA(1, 1, 1, 0.07)
    )
    static let hoverBackground = dynamicColor(
        name: "RingHoverBackground",
        light: RGBA(0, 0, 0, 0.05),
        dark: RGBA(1, 1, 1, 0.09)
    )
    static let badgeBackground = dynamicColor(
        name: "RingBadgeBackground",
        light: RGBA(0, 0, 0, 0.06),
        dark: RGBA(1, 1, 1, 0.10)
    )
    static let divider = dynamicColor(
        name: "RingDivider",
        light: RGBA(0, 0, 0, 0.06),
        dark: RGBA(1, 1, 1, 0.09)
    )
    static let hairlineBorder = dynamicColor(
        name: "RingHairlineBorder",
        light: RGBA(0, 0, 0, 0.08),
        dark: RGBA(1, 1, 1, 0.11)
    )
    static let controlBorder = dynamicColor(
        name: "RingControlBorder",
        light: RGBA(0, 0, 0, 0.12),
        dark: RGBA(1, 1, 1, 0.15)
    )
    static let toastBackground = dynamicColor(
        name: "RingToastBackground",
        light: .byte(24, 24, 27, 0.92),
        dark: .byte(54, 54, 58, 0.95)
    )
    static let avatarDotBorder = dynamicColor(
        name: "RingAvatarDotBorder",
        light: RGBA(1, 1, 1, 1.0),
        dark: .byte(35, 35, 38)
    )

    // 外环与内孔 (#ringOuter & .ring-hole)
    static let ringDiameter: CGFloat = 324
    static let holeDiameter: CGFloat = 152
    static let sectorInnerRadius: CGFloat = 76
    static let sectorOuterRadius: CGFloat = 160
    static let slotRadiusPercent: CGFloat = 0.362 // 324 * 0.362 = 117.288pt
    static let sectorLineColor = dynamicColor(
        name: "RingSectorLine",
        light: RGBA(0, 0, 0, 0.06),
        dark: RGBA(1, 1, 1, 0.08)
    )

    // 底栏 (footer) - 精准对齐 HTML computed #F9F9FA
    static let footerHeight: CGFloat = 54
    static let footerBackground = dynamicColor(
        name: "RingFooterBackground",
        light: .byte(249, 249, 250),
        dark: .byte(32, 32, 34)
    )
    static let footerBorder = dynamicColor(
        name: "RingFooterBorder",
        light: RGBA(0, 0, 0, 0.07),
        dark: RGBA(1, 1, 1, 0.08)
    )
}

/// 设置页共享分段胶囊选择器：统一封装轨道/选中态视觉规范与无障碍标签/选中语义，避免各页面重复复制漂移。
struct SettingsSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let itemWidth: CGFloat
    let trackWidth: CGFloat
    let label: (Option) -> String
    let accessibilityLabel: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button(action: {
                    onSelect(option)
                }) {
                    Text(label(option))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(isSelected ? .white : HTMLSpecs.textBodyMuted)
                        .frame(width: itemWidth, height: 24)
                        .background(
                            Group {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 6, style: .circular)
                                        .fill(HTMLSpecs.accentBlue)
                                } else {
                                    Color.clear
                                }
                            }
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilityLabel(option))
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(2)
        .frame(width: trackWidth, height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(HTMLSpecs.controlTrackBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(HTMLSpecs.controlTrackBorder, lineWidth: 1)
        )
    }
}

/// 设置页共享开关行：统一封装标题、副标题、Switch 样式与无障碍标签，确保三处文案始终同源不漂移。
struct SettingsToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    var isDisabled: Bool = false

    init(title: String,
         subtitle: String,
         isOn: Binding<Bool>,
         isDisabled: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.isDisabled = isDisabled
    }

    init(titleKey: RingSettingsStringKey,
         subtitleKey: RingSettingsStringKey,
         isOn: Binding<Bool>,
         isDisabled: Bool = false) {
        self.title = RingLocalization.text(titleKey)
        self.subtitle = RingLocalization.text(subtitleKey)
        self._isOn = isOn
        self.isDisabled = isDisabled
    }

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(HTMLSpecs.textColor)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(HTMLSpecs.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            Toggle(isOn: $isOn) {
                Text(title)
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(HTMLSpecs.accentBlue)
            .disabled(isDisabled)
            .accessibilityLabel(title)
        }
    }
}
