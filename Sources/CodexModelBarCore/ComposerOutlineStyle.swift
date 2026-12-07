import CoreGraphics

/// How the outline around the focused Codex composer looks. Ethan asked to change its colour, thickness and glow from the toolbar's right-click menu, with a bright blue default (2026-12-07, Codex chat 01a250e2-0e71-7581-9664-340fb0c2b7e3). — Claude Opus 5.5
public struct ComposerOutlineStyle: Equatable {
    public enum Color: String, CaseIterable {
        case blue, green, orange, pink, purple, yellow
    }

    public enum Thickness: String, CaseIterable {
        case thin, medium, thick

        /// Line width in points. — Claude Opus 5.5
        public var width: CGFloat {
            switch self {
            case .thin: 2
            case .medium: 3
            case .thick: 5
            }
        }
    }

    public var isShown: Bool
    public var color: Color
    public var thickness: Thickness
    public var glows: Bool

    public init(isShown: Bool = true, color: Color = .blue, thickness: Thickness = .medium, glows: Bool = true) {
        self.isShown = isShown
        self.color = color
        self.thickness = thickness
        self.glows = glows
    }

    /// Blur radius of the soft glow, in points. — Claude Opus 5.5
    public static let glowRadius: CGFloat = 6
    private static let glowRoom = glowRadius * 2 // Kept even with the glow off, so only thickness changes the panel's size.
    private static let gap: CGFloat = 3 // Clear space between the composer's edge and the line, so the line never covers Codex's own 1.5 px border.
    private static let composerCornerRadius: CGFloat = 24 // Approximates Codex's composer corners (its stylesheet uses 24–28 px variants); read from source, not measured on screen.

    /// The outline panel's frame around a composer box. It only grows the rectangle, so either coordinate space works. — Claude Opus 5.5
    public func panelFrame(aroundComposer composer: CGRect) -> CGRect {
        let margin = Self.gap + thickness.width + Self.glowRoom
        return composer.insetBy(dx: -margin, dy: -margin)
    }

    /// The path the line's centre follows inside a panel from `panelFrame(aroundComposer:)`: `gap` points outside the composer. — Claude Opus 5.5
    public func lineRect(inPanel bounds: CGRect) -> CGRect {
        let inset = Self.glowRoom + thickness.width / 2
        return bounds.insetBy(dx: inset, dy: inset)
    }

    /// Follows the composer's rounded corners; a short text area (when Codex hides the composer box) gets a pill shape instead of an invalid path. — Claude Opus 5.5
    public func cornerRadius(for lineRect: CGRect) -> CGFloat {
        min(Self.composerCornerRadius + Self.gap + thickness.width / 2, lineRect.width / 2, lineRect.height / 2)
    }
}
