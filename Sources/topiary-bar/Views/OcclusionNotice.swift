import SwiftUI

/// The "the menu bar is full" notice, shared by the popover and the main
/// window.
///
/// It replaces the old orange error block on purpose. A crowded menu bar is
/// a *condition*, not a failure of the app, and the old wording ("menu bar
/// space is insufficient" + a filled warning triangle) made every launch
/// look like something had broken. This version states the situation, says
/// what to do about it, and — when Topiary's own resident icons are part of
/// the crowding — offers the one action that frees space immediately.
struct OcclusionNotice: View {
    @Environment(SettingsStore.self) private var settings

    /// True when Topiary's own menu bar icon is the hidden one.
    let isMainItemHidden: Bool
    /// How many pinned (resident) icons are hidden.
    let hiddenPinnedCount: Int
    /// Optional dismiss affordance (the popover offers one; the main window
    /// keeps the notice visible for as long as the condition holds).
    var onDismiss: (() -> Void)?

    private var l10n: L10nTable { settings.l10n }

    private var message: String {
        if isMainItemHidden {
            return l10n.occlusionMainBody
        }
        return String(format: l10n.occlusionPinnedBody, hiddenPinnedCount)
    }

    /// The resident icons are menu bar items Topiary puts there itself, so
    /// they are a slice of what is crowding the bar — and the only part the
    /// app can give back without asking the user to hunt for other apps.
    private var canFreeSpace: Bool { !settings.pinnedAppIDs.isEmpty }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.sm) {
            // A quiet glyph instead of a filled warning triangle: the state
            // is worth reporting, but it is not an error the user must fix
            // urgently.
            Image(systemName: "eye.slash")
                .font(.callout)
                .foregroundStyle(Theme.Color.warning)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(l10n.occlusionTitle)
                    .font(.callout)
                    .fontWeight(.semibold)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                if canFreeSpace {
                    Button {
                        settings.unpinAll()
                    } label: {
                        Text(l10n.occlusionFreeSpace)
                            .font(.caption)
                    }
                    .buttonStyle(ActionButtonStyle(variant: .primary, size: .compact))
                    .help(l10n.occlusionFreeSpaceHelp)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)

            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(HoverIconButtonStyle(size: Theme.Control.iconButtonSize))
                .help(l10n.popoverClose)
                .accessibilityLabel(l10n.popoverClose)
            }
        }
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .fill(Theme.Color.warning.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                .strokeBorder(Theme.Color.warning.opacity(0.22), lineWidth: 1)
        )
    }
}
