Topiary 1.29 is a detail release. Nothing about what Topiary does has changed; everything about how it feels has been tightened. Here is what is new.

NEW ICON: V5 "LUMINA", BUILT FOR macOS 27

macOS 27 raised the bar on material depth, and the previous mark went flat under it: plain gradient knobs, and a panel top edge with no light layer at all, so the icon read as a drawing instead of an object.

v5 makes exactly two moves. A 1.5 pt ambient prism gradient now runs along the upper edge of the panel, which is what gives the mark real dimensional light in the Dock and in large Finder icon views, the places where you actually look at it. Both knobs carry concentric micro-faceted reflection rings, the same optical cue you get from machined, anodized aluminum hardware.

The brand green is unchanged and still shared across three sources: the icon, the in-app theme, and the website. CI verifies that with two byte-for-byte guards, --check-brand and --verify-assets, so the three can never drift apart. The website hero icon was updated with the new assets and its cache stamp bumped. Four v5 source masters are archived in design/icon/source/, so the icon stays reproducible rather than becoming a one-off bitmap.

ONE VOCABULARY OF CONTROLS

Theme tokens arrived in 1.27, but the views kept leaking their own bare xmark.circle.fill buttons, each with its own idea of hover. This release closes that gap.

Theme now owns MicroActionButtonStyle with standard, accent, and warning variants, plus HoverIconButtonStyle, ModernProminentButtonStyle, and a pointingHandCursor modifier. The two search fields, one in the main window and one in the popover, collapsed into a single SearchBoxView.

Inline Quit is now a warning-tinted micro button instead of a full-weight control. Clear and Close became icon buttons that appear on hover, so a row at rest is quiet again. Lists and both icon pickers show a pointing hand, including through NSView resetCursorRects where SwiftUI could not reach.

StatChip can now be tinted: total in brand green, menu bar in accent, Dock in indigo, with a hover outline and a slight scale. Per-app memory footprints moved onto a small badge background so they scan faster. The memory bar became a Capsule with a minimum width, so it can never collapse to zero. The popover header got its icon shadow and count hierarchy reordered. The hotkey recorder shows an outline when idle and switches its text to the accent color while recording. The aggregation icon picker picked up hover states, an accent-tinted selection, and a size bump from 44 to 48.

THE AGENTS YOU COULD NOT SEE

macOS 27 ships several processes that sit in the menu bar as accessories and cannot be quit: chronod, the widgets extension, IntelligencePlatform, GenerativeAssistant, and privatecloudcompute.agent.

To Topiary they looked like ordinary apps, so they occupied rows you could neither act on nor dismiss. They are now recognized as system agents and stay out of your list. Your rows are reserved for things you can act on.

UNCHANGED, ON PURPOSE

No telemetry, no network connections, no Accessibility, Screen Recording, Input Monitoring, or Full Disk Access. Listing apps uses only NSWorkspace and NSRunningApplication. The global hotkey uses Carbon RegisterEventHotKey, delivered straight to the process, which is why it works inside the sandbox.

Notch detection still tells you when macOS swallows an icon under the camera housing. Pinning still keeps critical apps resident, with order that survives relaunch. Memory insights are still one click away, per process. Five languages, light and dark, one small native SwiftUI app.

If you have been running Topiary for a while, this update mostly gets out of your way. If you have not, this is a good place to start.
