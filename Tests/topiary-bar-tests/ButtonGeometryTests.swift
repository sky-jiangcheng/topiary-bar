import AppKit
import XCTest

@testable import topiary_bar

/// Locks the button system in place.
///
/// The two surfaces used to disagree because every button family had its own
/// geometry: six independent `ButtonStyle`s, each with its own height, radius
/// and padding, and the system glass button styles mixed in on top (they
/// bring their own metrics, which is what made the popover and the main
/// window disagree). The fix was to give every action button one geometry —
/// `Theme.Control` — and one style — `ActionButtonStyle`.
///
/// These tests assert that structure instead of a snapshot: they fail if a
/// surface reintroduces a bespoke button style, a hand-rolled size, or a
/// geometry constant that the style does not use.
final class ButtonGeometryTests: XCTestCase {
    /// The repo root, derived from this file's location.
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // topiary-bar-tests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // <repo>
    }

    private var viewSources: [URL] {
        let dir = repoRoot
            .appendingPathComponent("Sources/topiary-bar/Views")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        )) ?? []
        return files.filter { $0.pathExtension == "swift" }
    }

    private func sourceText(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    /// The source between two markers — used to scope an assertion to one
    /// property instead of the whole file.
    private func sourceText(_ url: URL, from start: String, to end: String) -> String {
        let text = sourceText(url)
        guard let startRange = text.range(of: start) else { return "" }
        let rest = text[startRange.lowerBound...]
        guard let endRange = rest.range(of: end) else { return "" }
        return String(rest[rest.startIndex..<endRange.upperBound])
    }

    // MARK: - Metrics

    func testRegularAndCompactMetricsFormADescendingScale() {
        // The compact size exists to sit inside list rows; it must be
        // strictly smaller in every dimension, or the two tiers stop being
        // visually distinguishable.
        XCTAssertLessThan(Theme.Control.compactHeight, Theme.Control.buttonHeight)
        XCTAssertLessThan(Theme.Control.compactRadius, Theme.Control.buttonRadius)
        XCTAssertLessThan(Theme.Control.compactHPadding, Theme.Control.buttonHPadding)
        XCTAssertLessThan(Theme.Control.compactFont, Theme.Control.buttonFont)
    }

    func testIconButtonSizesAreOrderedAgainstTextButtons() {
        // A round icon button is narrower than a labelled one, but it must
        // not shrink below the compact tier it sits next to.
        XCTAssertGreaterThanOrEqual(Theme.Control.iconButtonSize, Theme.Control.compactHeight)
        XCTAssertLessThan(Theme.Control.inlineIconButtonSize, Theme.Control.iconButtonSize)
        XCTAssertGreaterThanOrEqual(Theme.Control.inlineIconButtonSize, Theme.Control.compactHeight - 6)
    }

    // MARK: - Structure

    func testNoViewDefinesItsOwnButtonStyle() {
        // A bespoke style is exactly what made the surfaces drift apart.
        // Theme.swift is the one place allowed to define styles — that is
        // where the shared ones live.
        let offenders = viewSources.filter { url in
            url.lastPathComponent != "Theme.swift" &&
                sourceText(url).contains(": ButtonStyle")
        }.map { $0.lastPathComponent }

        XCTAssertEqual(
            offenders, [],
            "Views must not define their own ButtonStyle; use ActionButtonStyle "
                + "so every button shares Theme.Control geometry."
        )
    }

    func testEveryActionButtonUsesTheSharedStyle() {
        // `ActionButtonStyle` and `HoverIconButtonStyle` are the only two
        // button styles in the app. Anything else (including the system
        // glass styles, which carry their own metrics) reintroduces the
        // mismatch this test exists to prevent.
        //
        // `.plain` is the one allowed exception: the icon picker renders a
        // 48 pt tile, not an action button, so it must not be forced into
        // the action geometry.
        let allowed = ["ActionButtonStyle", "HoverIconButtonStyle", ".plain"]
        var offenders: [String] = []

        for url in viewSources {
            let text = sourceText(url)
            for (index, line) in text.split(separator: "\n").enumerated() {
                guard line.contains(".buttonStyle(") else { continue }
                let name = line
                    .components(separatedBy: ".buttonStyle(")[1]
                    .split(separator: ")")[0]
                    .trimmingCharacters(in: .whitespaces)
                let styleName = name.split(separator: "(").first.map(String.init) ?? ""
                if !allowed.contains(styleName) {
                    offenders.append("\(url.lastPathComponent):\(index + 1) -> \(name)")
                }
            }
        }

        XCTAssertEqual(
            offenders, [],
            "Only ActionButtonStyle / HoverIconButtonStyle may be used; "
                + "the system glass styles bring their own metrics."
        )
    }

    func testIconButtonSizesComeFromSharedMetrics() {
        // A literal size here is how the same affordance ended up 18, 20, 22
        // and 24 points wide depending on where it was used.
        var offenders: [String] = []
        for url in viewSources {
            for (index, line) in sourceText(url).split(separator: "\n").enumerated() {
                guard line.contains("HoverIconButtonStyle(size:") else { continue }
                let size = line
                    .components(separatedBy: "HoverIconButtonStyle(size:")[1]
                    .split(separator: ")")[0]
                    .trimmingCharacters(in: .whitespaces)
                if !size.hasPrefix("Theme.Control") {
                    offenders.append("\(url.lastPathComponent):\(index + 1) -> \(size)")
                }
            }
        }

        XCTAssertEqual(
            offenders, [],
            "Icon button sizes must come from Theme.Control, not literals."
        )
    }

    func testBothSurfacesUseTheSharedActionButtonStyle() {
        // The user's complaint was specifically that the popover and the main
        // panel disagreed; assert both still route through the shared style.
        let popover = sourceText(repoRoot.appendingPathComponent("Sources/topiary-bar/Views/PopoverView.swift"))
        let content = sourceText(repoRoot.appendingPathComponent("Sources/topiary-bar/Views/ContentView.swift"))

        XCTAssertTrue(popover.contains("ActionButtonStyle"), "PopoverView must use ActionButtonStyle")
        XCTAssertTrue(content.contains("ActionButtonStyle"), "ContentView must use ActionButtonStyle")
        XCTAssertFalse(popover.contains("glassProminentAction"))
        XCTAssertFalse(content.contains("glassProminentAction"))
    }

    // MARK: - Long labels

    func testDetailPaneActionRowWrapsInsteadOfTruncating() {
        // The labels are translated. German "Nicht mehr pinnen" needs about
        // 20 pt more room than Chinese "取消常驻", and a plain HStack does
        // not wrap — it squeezed the text until the button read
        // "Nicht mehr…", which no longer says what it does.
        let content = sourceText(repoRoot.appendingPathComponent("Sources/topiary-bar/Views/ContentView.swift"))
        let actions = sourceText(
            repoRoot.appendingPathComponent("Sources/topiary-bar/Views/ContentView.swift"),
            from: "private var actions: some View",
            to: "}\n}"
        )

        XCTAssertTrue(actions.contains("FlowRow("), "the detail-pane action row must use the wrapping row")
        XCTAssertFalse(actions.contains("HStack("), "the detail-pane action row must not be a plain HStack")
        XCTAssertTrue(content.contains("FlowRow("))
    }

    func testActionButtonLabelsNeverWrapInsideTheFixedHeight() {
        // The button's height is fixed (30 pt / 24 pt), so a label that wraps
        // to a second line would be clipped. One line, and the row layout
        // takes care of the width.
        let theme = sourceText(repoRoot.appendingPathComponent("Sources/topiary-bar/Views/Theme.swift"))
        let label = sourceText(
            repoRoot.appendingPathComponent("Sources/topiary-bar/Views/Theme.swift"),
            from: "let base = configuration.label",
            to: ".frame(height: height)"
        )

        XCTAssertTrue(label.contains(".lineLimit(1)"), "action button labels must stay on one line")
        XCTAssertTrue(theme.contains("struct FlowRow: Layout"), "the wrapping row must exist")
    }
}
