import AppKit
import SwiftUI

// MARK: - Brand

/// The product brand, single source of truth for every surface.
enum Brand {
    static let name = "Topiary"
}

// MARK: - Design tokens

/// Shared design tokens. The pre-redesign UI hardcoded radii, opacities and
/// per-type hues in every view, and the copies drifted apart over time; the
/// shared components below read from here so all five surfaces (main window,
/// popover, aggregation panel, settings, order) stay consistent.
enum Theme {
    /// Corner radii for containers. App icons carry their own squircle
    /// artwork (macOS 11+), so radii never clip icons.
    enum Radius {
        static let control: CGFloat = 8
        static let tile: CGFloat = 10
        static let card: CGFloat = 12
    }

    /// Control metrics: the geometry every action button in the app shares.
    ///
    /// The button family used to be six independent styles, each with its own
    /// padding, font and corner radius. Three buttons in one row came out at
    /// three different heights, and the popover's disagreed with the main
    /// window's again — the geometry now lives here, once.
    enum Control {
        /// Detail pane / footer buttons.
        static let buttonHeight: CGFloat = 30
        static let buttonRadius: CGFloat = 8
        static let buttonHPadding: CGFloat = 12
        static let buttonFont: CGFloat = 13

        /// Buttons inside list rows: one step smaller, same construction.
        static let compactHeight: CGFloat = 24
        static let compactRadius: CGFloat = 6
        static let compactHPadding: CGFloat = 8
        static let compactFont: CGFloat = 11

        /// Standalone round icon buttons (close, dismiss, remove): one size
        /// everywhere, so the same affordance never changes size between the
        /// popover and the main window. Sized to the compact tier so a round
        /// icon button standing next to a compact text button lines up with
        /// it instead of sitting two points lower.
        static let iconButtonSize: CGFloat = 24

        /// The clear affordance inside a text field: deliberately smaller,
        /// because it sits in a 12 pt field instead of standing on its own.
        static let inlineIconButtonSize: CGFloat = 18
    }

    /// Canonical spacing scale. Use these instead of inline literals so all
    /// surfaces share the same rhythm.
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    /// Semantic color aliases. Views reference these names so intent is clear
    /// and a future palette swap only touches this file.
    ///
    /// Colour budget, in one place: system blue is reserved for controls
    /// (selection, prominent buttons), orange for warning and destructive
    /// affordances, and the brand green below for the product talking about
    /// itself and for the memory readout. Green is deliberately never a
    /// control colour — a tinted button would compete with the user's own
    /// accent choice and quietly turn a brand colour into a status colour.
    enum Color {
        /// Warning / destructive accent (occlusion banners, Quit affordances).
        static let warning = SwiftUI.Color.orange
        /// Subtle fill for secondary containers (search fields, section headers).
        static let secondaryFill = SwiftUI.Color.secondary.opacity(0.1)
        /// Slightly stronger fill for cards and memory bars.
        static let tertiaryFill = SwiftUI.Color.secondary.opacity(0.08)

        /// The brand hue — a UI-token green, lifted to a mid tone.
        ///
        /// `#2E7D52` on light (5.03:1 on white) and `#7CBE96` on dark
        /// (7.83:1 on the dark canvas); the pair is the contract shared with
        /// `tools/generate_app_icon.py` (BRAND_GREEN) and the website
        /// (`--brand`), and `--check-brand` fails the build if either drifts.
        /// Since the v6 mark (ink + paper) the signature green lives only
        /// here and on the website — never in the app icon. Do not use one
        /// on the other mode's ground:
        /// #2E7D52 only reaches 3.38:1 on dark, #7CBE96 only 2.17:1 on light.
        static let brand = SwiftUI.Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark
                ? NSColor(srgbRed: 124 / 255, green: 190 / 255, blue: 150 / 255, alpha: 1)
                : NSColor(srgbRed: 46 / 255, green: 125 / 255, blue: 82 / 255, alpha: 1)
        })
    }
}

// MARK: - App icon

/// Renders an app icon at a fixed size with identical treatment on every
/// surface. macOS icons ship pre-rounded, so no extra clipping; the
/// placeholder covers apps whose icon is not (yet) available.
struct AppIconView: View {
    let icon: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "app.fill")
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.1), radius: 1, x: 0, y: 0.5)
    }
}

// MARK: - App row (shared)

/// Data-only row content shared by the popover list and the main-window
/// sidebar: icon, name (+ optional trailing accessory) and memory footprint.
/// Each surface wraps it with its own paddings and hover actions so the brand
/// reads identically everywhere while behavior stays surface-specific.
struct AppRowContent<Accessory: View>: View {
    let item: MenuBarMonitor.MenuBarItem
    var iconSize: CGFloat
    var nameFont: Font
    var nameAccessory: Accessory

    init(
        item: MenuBarMonitor.MenuBarItem,
        iconSize: CGFloat = 28,
        nameFont: Font = .body,
        @ViewBuilder nameAccessory: () -> Accessory = { EmptyView() }
    ) {
        self.item = item
        self.iconSize = iconSize
        self.nameFont = nameFont
        self.nameAccessory = nameAccessory()
    }

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(icon: item.icon, size: iconSize)

            Text(item.processName)
                .font(nameFont)
                .lineLimit(1)
                .foregroundStyle(.primary)

            nameAccessory

            Spacer()

            if let footprint = item.memoryFootprint {
                Text(Format.memory(footprint))
                    .font(.caption.monospacedDigit())
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }
        }
    }
}

// MARK: - App type badge

/// Neutral type badge: the glyph carries the Status Bar / Dock distinction
/// and the color budget stays reserved for actions (blue = open, red = quit,
/// orange = force quit). Replaces the old purple/green per-type tinting.
struct AppTypeBadge: View {
    let type: MenuBarMonitor.AppType
    let l10n: L10nTable

    var body: some View {
        Label(
            type == .statusbarOnly ? l10n.statusBar : l10n.dock,
            systemImage: type == .statusbarOnly ? "menubar.rectangle" : "dock.rectangle"
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

// MARK: - Formatting

enum Format {
    /// Human-readable memory footprint, Lemon-style: "3.25 GB", "257 MB",
    /// "48.2 MB". GB keeps two decimals; MB keeps one below 100 for the
    /// small-app tail, none above.
    static func memory(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / (1024 * 1024 * 1024)
        if gb >= 1 { return String(format: "%.2f GB", gb) }
        let mb = Double(bytes) / (1024 * 1024)
        if mb >= 100 { return String(format: "%.0f MB", mb) }
        return String(format: "%.1f MB", mb)
    }
}

// MARK: - Stat chip

/// Compact read-only summary chip for the overview state. Uses a macOS-native
/// rectangular card instead of an iOS-style capsule. Filtering is owned by the
/// sidebar's segmented picker, so chips are deliberately not buttons.
struct StatChip: View {
    let systemImage: String
    let title: String
    let value: Int
    var tintColor: Color = .secondary

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption)
                    .foregroundStyle(tintColor)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("\(value)")
                .font(.title2)
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .frame(minWidth: 84)
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .cardSurface(
            cornerRadius: Theme.Radius.control,
            fill: isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03),
            border: isHovered ? Color.primary.opacity(0.18) : Color.primary.opacity(0.06)
        )
        .scaleEffect(isHovered ? 1.02 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Cursor & Interactive Modifiers

struct PointingHandModifier: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering != isHovering {
                    isHovering = hovering
                    if hovering {
                        NSCursor.pointingHand.push()
                    } else {
                        NSCursor.pop()
                    }
                }
            }
            .onDisappear {
                if isHovering {
                    isHovering = false
                    NSCursor.pop()
                }
            }
    }
}

extension View {
    func pointingHandCursor() -> some View {
        modifier(PointingHandModifier())
    }
}

// MARK: - Liquid Glass (macOS 26+)

/// The macOS 26+ design language ("Liquid Glass") shipped as new SwiftUI
/// material. The deployment target is still macOS 14, so every glass surface
/// is behind an availability check and older systems keep the painted
/// treatment — the app must not look like two different products.
extension View {
    /// Draws the system glass material behind this view on macOS 26+, and
    /// leaves the view untouched on older systems.
    @ViewBuilder
    func liquidGlass(cornerRadius: CGFloat) -> some View {
        if #available(macOS 26.0, *) {
            self.applyLiquidGlass(cornerRadius: cornerRadius)
        } else {
            self
        }
    }

    @available(macOS 26.0, *)
    @ViewBuilder
    private func applyLiquidGlass(cornerRadius: CGFloat) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
    }

    /// A card surface: the system glass material on macOS 26+, the painted
    /// fill on older systems.
    ///
    /// The glass is drawn *behind* the content, so the painted fill has to go
    /// away with it — otherwise the material would be covered and the card
    /// would look exactly like it did before.
    @ViewBuilder
    func cardSurface(
        cornerRadius: CGFloat,
        fill: Color,
        border: Color,
        lineWidth: CGFloat = 1
    ) -> some View {
        if #available(macOS 26.0, *) {
            self.applyCardSurface(
                cornerRadius: cornerRadius,
                border: border,
                lineWidth: lineWidth
            )
        } else {
            background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: lineWidth)
            )
        }
    }

    @available(macOS 26.0, *)
    @ViewBuilder
    private func applyCardSurface(
        cornerRadius: CGFloat,
        border: Color,
        lineWidth: CGFloat = 1
    ) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: lineWidth)
            )
    }
}

// MARK: - Action buttons

/// The app's single action-button style.
///
/// Every action in the app — detail pane, footers, list rows, the notice —
/// goes through this one style, so a row of buttons lines up by construction
/// instead of by coincidence. Only the colour treatment differs between the
/// variants; the geometry comes from `Theme.Control`.
///
/// On macOS 26+ the body is the system Liquid Glass material, applied
/// *inside* our geometry (the system button styles bring their own metrics,
/// which is what used to make the two surfaces disagree). Older systems get
/// the painted fill.
struct ActionButtonStyle: ButtonStyle {
    enum Variant {
        /// The one action a surface leads with.
        case primary
        /// Everything that is not the primary action.
        case secondary
        /// The app's only danger colour.
        case destructive
    }

    enum Size {
        /// 30 pt — detail pane, footers, notices.
        case regular
        /// 24 pt — inside list rows.
        case compact
    }

    var variant: Variant = .secondary
    var size: Size = .regular
    /// Stretch to the width the parent offers (the popover's main action).
    var fullWidth = false
    /// A secondary button that carries a state (e.g. "pinned" while the app
    /// is resident in the menu bar).
    var isHighlighted = false

    func makeBody(configuration: Configuration) -> some View {
        ActionButtonBody(
            configuration: configuration,
            variant: variant,
            size: size,
            fullWidth: fullWidth,
            isHighlighted: isHighlighted
        )
    }

    private struct ActionButtonBody: View {
        let configuration: Configuration
        let variant: Variant
        let size: Size
        let fullWidth: Bool
        let isHighlighted: Bool
        @State private var isHovered = false

        var body: some View {
            let base = configuration.label
                .font(.system(size: fontSize, weight: .medium))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, hPadding)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: height)

            Group {
                if #available(macOS 26.0, *) {
                    glassBody(base: base)
                } else {
                    base
                        .background { fillShape }
                        .overlay { borderShape }
                }
            }
            .scaleEffect(configuration.isPressed ? 0.97 : (isHovered ? 1.01 : 1.0))
            .animation(.easeInOut(duration: 0.12), value: isHovered)
            .animation(.easeInOut(duration: 0.08), value: configuration.isPressed)
            .onHover { isHovered = $0 }
            .pointingHandCursor()
        }

        @available(macOS 26.0, *)
        @ViewBuilder
        private func glassBody(base: some View) -> some View {
            let material: Glass = variant == .primary
                ? .regular.tint(Color.accentColor)
                : .regular
            base
                .glassEffect(material, in: .rect(cornerRadius: radius))
                .overlay { borderShape }
        }

        // MARK: metrics

        private var height: CGFloat {
            size == .compact ? Theme.Control.compactHeight : Theme.Control.buttonHeight
        }

        private var radius: CGFloat {
            size == .compact ? Theme.Control.compactRadius : Theme.Control.buttonRadius
        }

        private var hPadding: CGFloat {
            size == .compact ? Theme.Control.compactHPadding : Theme.Control.buttonHPadding
        }

        private var fontSize: CGFloat {
            size == .compact ? Theme.Control.compactFont : Theme.Control.buttonFont
        }

        // MARK: colours

        private var foregroundColor: Color {
            switch variant {
            case .primary:
                return .white
            case .secondary:
                return isHighlighted
                    ? (isHovered ? Theme.Color.warning : Theme.Color.warning.opacity(0.9))
                    : (isHovered ? .primary : .secondary)
            case .destructive:
                return isHovered ? Theme.Color.warning : Theme.Color.warning.opacity(0.9)
            }
        }

        @ViewBuilder
        private var fillShape: some View {
            switch variant {
            case .primary:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.accentColor.opacity(isHovered ? 0.92 : 1.0))
            case .secondary:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(isHighlighted
                          ? Theme.Color.warning.opacity(isHovered ? 0.16 : 0.08)
                          : Color.primary.opacity(isHovered ? 0.08 : 0.04))
            case .destructive:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.Color.warning.opacity(isHovered ? 0.16 : 0.08))
            }
        }

        @ViewBuilder
        private var borderShape: some View {
            switch variant {
            case .primary:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
            case .secondary:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        isHighlighted
                            ? Theme.Color.warning.opacity(isHovered ? 0.35 : 0.2)
                            : Color.primary.opacity(isHovered ? 0.18 : 0.1),
                        lineWidth: 1
                    )
            case .destructive:
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.Color.warning.opacity(isHovered ? 0.35 : 0.2), lineWidth: 1)
            }
        }
    }
}

// MARK: - Button Styles

/// Dedicated micro action button style for row actions (Open, Quit) in lists.
struct HoverIconButtonStyle: ButtonStyle {
    var size: CGFloat = 26
    var isDestructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        HoverIconButtonBody(configuration: configuration, size: size, isDestructive: isDestructive)
    }

    private struct HoverIconButtonBody: View {
        let configuration: Configuration
        let size: CGFloat
        let isDestructive: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(backgroundColor)
                )
                .scaleEffect(configuration.isPressed ? 0.9 : (isHovered ? 1.06 : 1.0))
                .animation(.easeInOut(duration: 0.12), value: isHovered)
                .animation(.easeInOut(duration: 0.08), value: configuration.isPressed)
                .onHover { isHovered = $0 }
                .pointingHandCursor()
        }

        private var foregroundColor: Color {
            if isDestructive {
                return isHovered ? Theme.Color.warning : Theme.Color.warning.opacity(0.8)
            }
            return isHovered ? .primary : .secondary
        }

        private var backgroundColor: Color {
            if isDestructive {
                return isHovered ? Theme.Color.warning.opacity(0.16) : Color.clear
            }
            return isHovered ? Color.primary.opacity(0.08) : Color.clear
        }
    }
}

/// Prominent primary action button with smooth hover illumination and drop shadow.

// MARK: - Search Box

/// Unified macOS-style search box with reactive focus and clear button.
struct SearchBoxView: View {
    @Binding var text: String
    let placeholder: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isFocused ? Color.accentColor : Color.secondary)

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(HoverIconButtonStyle(size: Theme.Control.inlineIconButtonSize))
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(isFocused ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .animation(.easeInOut(duration: 0.15), value: isFocused)
        .animation(.easeInOut(duration: 0.15), value: text.isEmpty)
    }
}
