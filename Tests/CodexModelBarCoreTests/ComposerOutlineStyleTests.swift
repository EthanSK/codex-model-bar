import XCTest
import CoreGraphics
@testable import CodexModelBarCore

final class ComposerOutlineStyleTests: XCTestCase {
    private let mainComposer = CGRect(x: 1141, y: 1073, width: 736, height: 98) // Main-pane composer box measured on Codex 26.1201.41126.

    func testDefaultIsAVisibleBrightBlueMediumLineWithGlow() {
        XCTAssertEqual(ComposerOutlineStyle(), ComposerOutlineStyle(isShown: true, color: .blue, thickness: .medium, glows: true))
    }

    func testLineTouchesTheComposerBoundaryWithoutCoveringItForEveryThickness() {
        for thickness in ComposerOutlineStyle.Thickness.allCases {
            let style = ComposerOutlineStyle(thickness: thickness)
            let panel = style.panelFrame(aroundComposer: mainComposer)
            let line = style.lineRect(inPanel: CGRect(origin: .zero, size: panel.size)).offsetBy(dx: panel.minX, dy: panel.minY)
            let innerEdge = line.insetBy(dx: thickness.width / 2, dy: thickness.width / 2)
            XCTAssertEqual(innerEdge, mainComposer, "\(thickness)") // No clear gap and no opaque line over the composer or its own border.
            XCTAssertTrue(panel.contains(line.insetBy(dx: -thickness.width / 2 - ComposerOutlineStyle.glowRadius,
                                                      dy: -thickness.width / 2 - ComposerOutlineStyle.glowRadius)), "\(thickness)") // Room for the glow inside the panel.
        }
    }

    func testCornerRadiusFollowsTheComposerAndStaysValidForAShortInput() {
        let style = ComposerOutlineStyle(thickness: .thick)
        XCTAssertEqual(style.cornerRadius(for: CGRect(x: 0, y: 0, width: 744, height: 106)), 26.5)
        XCTAssertEqual(style.cornerRadius(for: CGRect(x: 0, y: 0, width: 718, height: 46)), 23) // A bare text area becomes a pill instead of an invalid path.
    }
}
