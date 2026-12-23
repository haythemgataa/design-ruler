import AppKit

/// What the app's own pictures of the overlay (onboarding) take from it, so they can't drift apart.
/// The launch animations' motion is shared too: `BarrelScale` and `SnapLine`.
public enum OverlayStyle {
    /// The pills' font: SF Pro Semibold with tabular digits and stylistic alternates.
    public static func pillFont(size: CGFloat) -> NSFont { PillRenderer.makeDesignFont(size: size) }
    public static let blueGuide = GuideLineStyle.blue.color
    public static let orangeGuide = GuideLineStyle.orange.color
}
