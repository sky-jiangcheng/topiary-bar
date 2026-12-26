import AppKit
import SwiftUI
import XCTest

@testable import topiary_bar

/// Locks the button colour budget.
///
/// The button row in the detail pane used to paint "取消常驻" (a reversible
/// state) and "退出" (destructive) in the *same* orange, so the one button you
/// press to undo something looked exactly like the one that kills an app.
/// Measured on the real window: both labels resolved to (225, 154, 76).
///
/// The rule these tests encode:
///   primary     one saturated element per surface — the action it leads with
///   secondary   hue-free, highlighted or not
///   destructive the only place a control may carry the warning hue
final class ButtonColorBudgetTests: XCTestCase {

    // MARK: - helpers

    /// The colour a control sits on: the detail-pane card.
    private func background(dark: Bool) -> (r: Double, g: Double, b: Double) {
        dark ? (0.13, 0.13, 0.14) : (1.0, 1.0, 1.0)
    }

    /// Resolves a SwiftUI colour to sRGB under a forced appearance.
    private func rgba(_ color: Color, dark: Bool) -> (r: Double, g: Double, b: Double, a: Double)? {
        let ns = NSColor(color)
        let name: NSAppearance.Name = dark ? .darkAqua : .aqua
        guard let appearance = NSAppearance(named: name) else { return nil }
        var result: (r: Double, g: Double, b: Double, a: Double)?
        appearance.performAsCurrentDrawingAppearance {
            guard let srgb = ns.usingColorSpace(.sRGB) else { return }
            result = (srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
        }
        return result
    }

    /// What the eye actually sees: the colour composited onto the card.
    private func composited(_ color: Color, dark: Bool) -> (r: Double, g: Double, b: Double)? {
        guard let c = rgba(color, dark: dark) else { return nil }
        let bg = background(dark: dark)
        return (
            c.r * c.a + bg.r * (1 - c.a),
            c.g * c.a + bg.g * (1 - c.a),
            c.b * c.a + bg.b * (1 - c.a)
        )
    }

    /// How far a colour sits from grey: 0 for a pure grey, large for a hue.
    private func chroma(_ c: (r: Double, g: Double, b: Double)) -> Double {
        let hi = max(c.r, c.g, c.b), lo = min(c.r, c.g, c.b)
        return hi - lo
    }

    // MARK: - the budget

    func testStateLabelCarriesNoHueInEitherAppearance() {
        // A state is not a danger and not the lead action, so it must not
        // borrow either hue.
        for dark in [false, true] {
            guard let c = composited(ActionButtonStyle.labelColor(for: .secondary, isHighlighted: true), dark: dark) else {
                return XCTFail("could not resolve the state label colour")
            }
            XCTAssertLessThan(
                chroma(c), 0.05,
                "the state label must stay neutral (dark=\(dark)), got "
                    + "(\(c.r), \(c.g), \(c.b))"
            )
        }
    }

    func testPlainSecondaryLabelCarriesNoHue() {
        for dark in [false, true] {
            guard let c = composited(ActionButtonStyle.labelColor(for: .secondary), dark: dark) else {
                return XCTFail("could not resolve the secondary label colour")
            }
            XCTAssertLessThan(chroma(c), 0.05, "secondary must stay neutral (dark=\(dark))")
        }
    }

    func testDestructiveLabelIsTheOnlyHuedControl() {
        for dark in [false, true] {
            guard let c = composited(ActionButtonStyle.labelColor(for: .destructive), dark: dark) else {
                return XCTFail("could not resolve the destructive label colour")
            }
            XCTAssertGreaterThan(chroma(c), 0.3, "destructive must stay hued (dark=\(dark))")
            XCTAssertGreaterThan(c.r, c.g, "the danger hue is warm: red over green (dark=\(dark))")
            XCTAssertLessThan(c.b, c.g, "the danger hue is warm: blue under green (dark=\(dark))")
        }
    }

    func testStateAndDestructiveDoNotResolveToTheSameColour() {
        // The regression itself: both buttons painted the same orange.
        for dark in [false, true] {
            guard let state = composited(ActionButtonStyle.labelColor(for: .secondary, isHighlighted: true), dark: dark),
                  let danger = composited(ActionButtonStyle.labelColor(for: .destructive), dark: dark)
            else {
                return XCTFail("could not resolve the label colours")
            }
            let distance = max(abs(state.r - danger.r), abs(state.g - danger.g), abs(state.b - danger.b))
            XCTAssertGreaterThan(
                distance, 0.2,
                "the state and the destructive button must not look alike (dark=\(dark))"
            )
        }
    }

    func testHighlightedStateReadsDifferentlyFromPlainSecondary() {
        // The state still has to be visible as "on" without spending a hue:
        // its label is solid where the plain secondary's is dimmed.
        for dark in [false, true] {
            guard let state = composited(ActionButtonStyle.labelColor(for: .secondary, isHighlighted: true), dark: dark),
                  let plain = composited(ActionButtonStyle.labelColor(for: .secondary), dark: dark)
            else {
                return XCTFail("could not resolve the label colours")
            }
            let distance = max(abs(state.r - plain.r), abs(state.g - plain.g), abs(state.b - plain.b))
            XCTAssertGreaterThan(
                distance, 0.05,
                "the highlighted state must read differently from a plain secondary (dark=\(dark))"
            )
        }
    }

    func testDangerFillStaysBelowTheStateFillInWeight() {
        // The danger tint must not out-shout the neutral state fill: the
        // destructive button is a tint, not a second primary.
        for dark in [false, true] {
            guard let danger = composited(ActionButtonStyle.fillColor(for: .destructive), dark: dark),
                  let state = composited(ActionButtonStyle.fillColor(for: .secondary, isHighlighted: true), dark: dark)
            else {
                return XCTFail("could not resolve the fill colours")
            }
            let bg = background(dark: dark)
            let dangerLuma = 0.2126 * danger.r + 0.7152 * danger.g + 0.0722 * danger.b
            let stateLuma = 0.2126 * state.r + 0.7152 * state.g + 0.0722 * state.b
            let bgLuma = 0.2126 * bg.r + 0.7152 * bg.g + 0.0722 * bg.b
            XCTAssertLessThan(
                abs(dangerLuma - bgLuma), abs(stateLuma - bgLuma),
                "the danger fill must not be heavier than the neutral state fill (dark=\(dark))"
            )
        }
    }
}
