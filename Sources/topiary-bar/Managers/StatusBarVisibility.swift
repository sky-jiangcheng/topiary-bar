import AppKit
import Observation
import os

/// Visibility diagnostics. `.debug` level, so a release build stays silent
/// unless somebody asks the system log for it.
private let visLog = Logger(subsystem: "com.jiangcheng.EasyBar", category: "visibility")

// MARK: - Item state

/// What can be *proved* about a menu bar item's visibility.
///
/// Two states are not enough. A status item that was just created is not
/// placed by AppKit yet, and "not placed yet" looks nothing like "placed and
/// then pushed out". Reading the first as the second is what made Topiary
/// claim "the menu bar is full" on every single launch.
///
/// Measured on macOS 27.3 (1512-wide notched display, menu bar 33 pt):
///
/// | phase | window frame | verdict |
/// |---|---|---|
/// | right after launch | `x=0, y=0, w=31, h=0` | not placed — AppKit has not sized the window yet |
/// | ~3 s later | `x=929, y=949, w=31, h=33` | placed, flush with the menu bar |
/// | bar full, no room | `x=0, y=-33, w=44, h=33` | parked above the display — the system refused it a slot |
///
/// So: no vertical extent means *not placed*, and a full-height window that
/// is not on the bar means *the bar had no room for it*.
enum StatusItemVisibility {
    /// Sitting in the menu bar, fully visible.
    case visible
    /// The window exists with a real size but is not where a menu bar item
    /// belongs: the system parked it off-screen because the bar was full.
    case occluded
    /// The system has not put the item in the bar (yet). No conclusion
    /// either way — this is also the state of a freshly launched app.
    case notPlaced
}

// MARK: - Frame-level visibility

/// Geometric visibility check for the app's own status items.
///
/// On notch Macs, when the menu bar runs out of room, macOS silently stops
/// rendering the items that would collide with it — no notification, no API
/// flag. We detect it from window geometry: an item macOS refuses to render
/// is parked above the display, and an item pushed into the notch sits
/// inside the gap between the screen's two auxiliary menu bar areas.
enum StatusBarVisibility {
    /// Bundle IDs and process names of known menu-bar hiding utilities
    /// (Hidden Bar, Ice, Bartender, Dozer, Vanilla). While one runs, items
    /// parked behind the notch are *intentional* — the user manages menu bar
    /// visibility with that tool — so occlusion warnings must stay silent.
    private static let hiderBundleIDs: Set<String> = [
        "com.dwarvesf.hidden",          // Hidden Bar
        "jordanbaird.Ice",              // Ice
        "com.surteesstudios.Bartender", // Bartender
        "com.kennethmorland.Dozer",     // Dozer
    ]

    private static let hiderNames: Set<String> = [
        "hidden bar", "ice", "bartender", "dozer", "vanilla",
    ]

    /// True when the item is (or belongs to) a known menu-bar hider utility.
    nonisolated static func isKnownHider(_ item: MenuBarMonitor.MenuBarItem) -> Bool {
        hiderBundleIDs.contains(item.bundleIdentifier.lowercased())
            || hiderNames.contains(item.processName.lowercased())
    }

    /// Horizontal band covered by the notch on `screen`; nil when the screen
    /// has no notch (the two auxiliary areas are then contiguous).
    @MainActor
    static func notchBand(on screen: NSScreen) -> ClosedRange<CGFloat>? {
        guard let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea,
              right.minX > left.maxX else { return nil }
        return left.maxX...right.minX
    }

    /// Whether a status item window sits where a menu bar item belongs:
    /// on the display, flush with the top edge, and clear of the notch.
    ///
    /// A window that fails this test is either parked off-screen (the bar was
    /// full) or hidden inside the notch gap — in both cases the user cannot
    /// see or click it.
    ///
    /// Pure geometry (no display access), so it can be unit tested against
    /// the frames measured on a real machine.
    static func isAtMenuBarPosition(
        frame: NSRect,
        screenFrame: NSRect,
        notchBand: ClosedRange<CGFloat>?
    ) -> Bool {
        // Menu bar items hang off the top edge of the display.
        guard frame.maxY >= screenFrame.maxY - 1 else { return false }
        guard frame.minY >= screenFrame.minY else { return false }
        guard frame.minX >= screenFrame.minX, frame.maxX <= screenFrame.maxX else { return false }
        if let band = notchBand,
           frame.maxX > band.lowerBound,
           frame.minX < band.upperBound {
            // Inside the notch gap — the system clips it away.
            return false
        }
        return true
    }

    /// Classifies one status item frame.
    ///
    /// A frame with no vertical extent (`.notPlaced`) is what every status
    /// item shows right after it is created: AppKit has not sized the window
    /// yet. Absence of evidence is not evidence — it must never be read as
    /// crowding.
    static func status(
        of frame: NSRect,
        screenFrame: NSRect,
        notchBand: ClosedRange<CGFloat>?
    ) -> StatusItemVisibility {
        if frame.height < 2 || frame.width < 2 {
            return .notPlaced
        }
        if isAtMenuBarPosition(frame: frame, screenFrame: screenFrame, notchBand: notchBand) {
            return .visible
        }
        // A full-size window that is not on the bar: the system parked it
        // because the menu bar had no room left.
        return .occluded
    }

    /// Classifies one live status item.
    ///
    /// MainActor-isolated because NSStatusItem/NSWindow/NSScreen geometry
    /// properties are annotated @MainActor in recent SDKs; every caller
    /// (VisibilityMonitor) runs on the main actor anyway.
    @MainActor
    static func visibility(of item: NSStatusItem?, on screen: NSScreen?) -> StatusItemVisibility {
        guard let item, let window = item.button?.window else {
            return .notPlaced
        }
        guard let screen = screen ?? window.screen ?? NSScreen.main else {
            return .visible
        }
        return status(
            of: window.frame,
            screenFrame: screen.frame,
            notchBand: notchBand(on: screen)
        )
    }
}

// MARK: - Monitor

/// Tracks occlusion of the app's own menu bar items (the main status item and
/// the pinned resident items) and publishes the result to the UI.
///
/// Checks run on a short timer plus on app-list and screen changes; reading
/// window frames is cheap. When the main item transitions to hidden, the
/// monitor fires `onMainItemHidden` exactly once so the app can surface its
/// manager window — otherwise an occluded icon would leave the LSUIElement
/// background agent completely unreachable.
@Observable
@MainActor
final class VisibilityMonitor {
    private(set) var isMainItemHidden = false

    /// Pinned bundle IDs whose resident icons are currently occluded.
    private(set) var hiddenPinnedIDs: [String] = []

    var hasOcclusion: Bool { isMainItemHidden || !hiddenPinnedIDs.isEmpty }

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let mainItemProvider: () -> NSStatusItem?
    private let pinnedItemsProvider: () -> [(id: String, item: NSStatusItem)]
    /// True while a menu-bar hiding utility is running; occlusion is then
    /// treated as intentional and never warned about.
    private let isHiderRunning: () -> Bool
    private var onMainItemHidden: (() -> Void)?

    /// Consecutive "not where a menu bar item belongs" observations required
    /// before anything is called occluded. One sample can catch a window
    /// mid-relayout — the system shuffles items whenever the bar changes —
    /// and acting on it would flash the warning at the user.
    private static let hitsRequired = 2

    /// Nothing is judged during the first moments after launch. AppKit
    /// places a fresh status item asynchronously, and that transient state is
    /// not evidence of anything; judging it is what produced the false
    /// "menu bar is full" report on every launch.
    private static let launchGrace: TimeInterval = 2.0

    private var startedAt: Date?

    /// Observation streaks, keyed by status item identity. The value keeps a
    /// strong reference to the item on purpose: it stops the object from
    /// being deallocated, so its address cannot be recycled by a later item
    /// that would otherwise inherit an earlier verdict.
    private var streaks: [ObjectIdentifier: Streak] = [:]

    private struct Streak {
        let item: NSStatusItem
        var hits: Int
    }

    init(
        mainItemProvider: @escaping () -> NSStatusItem?,
        pinnedItemsProvider: @escaping () -> [(id: String, item: NSStatusItem)],
        isHiderRunning: @escaping () -> Bool
    ) {
        self.mainItemProvider = mainItemProvider
        self.pinnedItemsProvider = pinnedItemsProvider
        self.isHiderRunning = isHiderRunning
    }

    func start(onMainItemHidden: @escaping () -> Void) {
        self.onMainItemHidden = onMainItemHidden
        startedAt = Date()

        let screenChange = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        observers.append(screenChange)

        let itemsChanged = NotificationCenter.default.addObserver(
            forName: .menuBarItemsChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        observers.append(itemsChanged)

        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }

        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    private func refresh() {
        let screen = NSScreen.main

        // A running hider utility (Hidden Bar, Ice, …) parks icons behind the
        // notch on purpose — that is not "the menu bar is full", so the whole
        // warning path stays off while one is detected.
        let hiderRunning = isHiderRunning()
        let withinGrace = Date().timeIntervalSince(startedAt ?? .distantPast) < Self.launchGrace

        let mainItem = mainItemProvider()
        let pinnedItems = pinnedItemsProvider()

        // Drop streaks for items that are gone (unpinned apps), so a later
        // item cannot inherit them.
        var liveIDs = Set(pinnedItems.map { ObjectIdentifier($0.item) })
        if let mainItem {
            liveIDs.insert(ObjectIdentifier(mainItem))
        }
        streaks = streaks.filter { liveIDs.contains($0.key) }

        let mainHits: Int
        if hiderRunning || withinGrace {
            mainHits = 0
            resetStreak(for: mainItem)
        } else {
            mainHits = record(observation: mainItem, on: screen)
        }
        let mainHidden = mainHits >= Self.hitsRequired

        var hiddenPins: [String] = []
        for (id, item) in pinnedItems {
            let hits: Int
            if hiderRunning || withinGrace {
                hits = 0
                resetStreak(for: item)
            } else {
                hits = record(observation: item, on: screen)
            }
            if hits >= Self.hitsRequired {
                hiddenPins.append(id)
            }
        }

        let wasHidden = isMainItemHidden
        isMainItemHidden = mainHidden
        hiddenPinnedIDs = hiddenPins

        visLog.debug(
            "refresh: mainHidden=\(mainHidden) wasHidden=\(wasHidden) hiddenPins=\(hiddenPins.count) hider=\(hiderRunning)"
        )

        if mainHidden && !wasHidden {
            visLog.notice("main menu bar item is occluded — surfacing the manager window")
            onMainItemHidden?()
        }
    }

    /// Records one observation of `item` and returns the number of
    /// consecutive observations that found it off its menu bar position.
    ///
    /// `.notPlaced` is neutral: it neither proves nor disproves crowding, so
    /// it leaves the streak untouched. Only a full-size window in the wrong
    /// place (`.occluded`) counts, and only a healthy position clears it.
    private func record(observation item: NSStatusItem?, on screen: NSScreen?) -> Int {
        guard let item else { return 0 }
        let key = ObjectIdentifier(item)
        switch StatusBarVisibility.visibility(of: item, on: screen) {
        case .visible:
            streaks[key] = Streak(item: item, hits: 0)
            return 0
        case .notPlaced:
            return streaks[key]?.hits ?? 0
        case .occluded:
            let hits = (streaks[key]?.hits ?? 0) + 1
            streaks[key] = Streak(item: item, hits: hits)
            return hits
        }
    }

    private func resetStreak(for item: NSStatusItem?) {
        guard let item else { return }
        streaks[ObjectIdentifier(item)] = Streak(item: item, hits: 0)
    }
}
