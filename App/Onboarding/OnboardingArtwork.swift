import GraticuleCore
import KeyboardShortcuts
import SwiftUI

// Artwork for the onboarding pages, drawn like the overlay and the app icon: thin lines on the loupe's
// polar grid. Each piece is laid out in the 480×264 artwork area.

/// A ring of light running outward along the grid, from `origin` (in the artwork's coordinates).
struct Ripple: Equatable {
    var origin: CGPoint
    var tint: Color
    var start = Date()
}

/// The polar grid the loupe stands on in the app icon, centered on what the page is about. A ripple
/// lights its lines as it passes.
struct Graticule: View {
    var center: CGPoint
    var ripple: Ripple?

    @State private var progress: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let duration: TimeInterval = 1.4

    var body: some View {
        ZStack {
            PolarGrid(center: center)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.5)
            if let ripple, progress < 1 {
                PolarGrid(center: ripple.origin)
                    .stroke(ripple.tint, lineWidth: 1)
                    .mask { RippleBand(origin: ripple.origin, progress: progress) }
            }
        }
        .mask { FadeOut(center: center) }
        .task(id: ripple?.start) {
            guard ripple != nil, !reduceMotion else { return }
            progress = 0
            withAnimation(.timingCurve(0.2, 0.7, 0.3, 1, duration: Self.duration)) { progress = 1 }
        }
    }
}

/// Rings every 24pt and a spoke every 15°, the first ones left out near the center where they crowd.
private struct PolarGrid: Shape {
    var center: CGPoint

    var animatableData: CGPoint.AnimatableData {
        get { center.animatableData }
        set { center.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let reach = hypot(rect.width, rect.height)
        var path = Path()
        for radius in stride(from: CGFloat(24), through: reach, by: 24) {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        for i in 0..<24 {
            let angle = CGFloat(i) * .pi / 12, start: CGFloat = i % 6 == 0 ? 24 : i % 2 == 0 ? 48 : 96
            path.move(to: CGPoint(x: center.x + cos(angle) * start, y: center.y + sin(angle) * start))
            path.addLine(to: CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach))
        }
        return path
    }
}

/// The grid is strongest around its center.
private struct FadeOut: View, Animatable {
    var center: CGPoint

    var animatableData: CGPoint.AnimatableData {
        get { center.animatableData }
        set { center.animatableData = newValue }
    }

    var body: some View {
        RadialGradient(colors: [.black, .black.opacity(0.75), .clear],
                       center: UnitPoint(x: center.x / OnboardingLayout.width, y: center.y / OnboardingLayout.artworkHeight),
                       startRadius: 40, endRadius: 270)
    }
}

/// The lit band of a ripple, fading as it runs outward.
private struct RippleBand: View, Animatable {
    let origin: CGPoint
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let reach: CGFloat = 340, width: CGFloat = 90, front = progress * (reach + width)
        let stop = { (radius: CGFloat) in min(1, max(0, radius / reach)) }
        RadialGradient(stops: [.init(color: .clear, location: stop(front - width)), .init(color: .black, location: stop(front)),
                               .init(color: .clear, location: stop(front + 1))],
                       center: UnitPoint(x: origin.x / OnboardingLayout.width, y: origin.y / OnboardingLayout.artworkHeight),
                       startRadius: 0, endRadius: reach)
            .opacity(1 - progress)
    }
}

// MARK: - Welcome

/// The app icon, measured and lined up with the two tools' own launch animations: a scale unrolls along
/// two of its sides and slides onto its edges, leaving dimension lines as on a technical drawing, then
/// scattered lines snap into a guide along its left side and another along its bottom.
struct WelcomeArtwork: View {
    static let iconCenter = CGPoint(x: 240, y: 108)
    private static let icon = CGRect(x: 192, y: 60, width: 96, height: 96)
    /// How far the dimension lines are from the icon.
    private static let distance: CGFloat = 20

    @State private var showsIcon = false
    @State private var measuring: CGFloat = 0
    @State private var vertical: CGFloat = 0
    @State private var horizontal: CGFloat = 0
    /// The scatter, picked once per showing.
    @State private var verticalLine = SnapLine(low: icon.midY, high: OnboardingLayout.artworkHeight - icon.midY, size: 90, hairline: 0.5)
    @State private var horizontalLine = SnapLine(low: icon.midX, high: OnboardingLayout.width - icon.midX, size: 90, hairline: 0.5)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            AssetIcon("GraticuleIcon", size: Self.icon.width)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
                .scaleEffect(showsIcon ? 1 : 0.85)
                .opacity(showsIcon ? 1 : 0)
                .position(Self.iconCenter)

            Dimension(axis: .horizontal, middle: CGPoint(x: Self.icon.midX, y: Self.icon.maxY + Self.distance), progress: measuring)
            Dimension(axis: .vertical, middle: CGPoint(x: Self.icon.maxX + Self.distance, y: Self.icon.midY), progress: measuring)
            MeasurePill(Text("\(Int(Self.icon.width)) \(Text("\u{00D7}").foregroundStyle(.tertiary)) \(Int(Self.icon.height))"))
                .fixedSize()
                .modifier(Appearing(progress: measuring, from: 0.55, to: 0.7))
                .position(x: Self.icon.midX, y: Self.icon.maxY + Self.distance + 24)

            Guide(line: verticalLine, axis: .vertical, start: CGPoint(x: Self.icon.minX, y: Self.icon.midY),
                  color: Color(cgColor: OverlayStyle.blueGuide), progress: vertical)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))  // it stops above the text
            Guide(line: horizontalLine, axis: .horizontal, start: CGPoint(x: Self.icon.midX, y: Self.icon.maxY),
                  color: Color(cgColor: OverlayStyle.orangeGuide), progress: horizontal)
        }
        .frame(width: OnboardingLayout.width, height: OnboardingLayout.artworkHeight, alignment: .topLeading)
        .task { try? await play() }  // stops when the page goes, at the next pause
    }

    private func play() async throws {
        guard !reduceMotion else {
            (showsIcon, measuring, vertical, horizontal) = (true, 1, 1, 1)
            return
        }
        withAnimation(.spring(duration: 0.6, bounce: 0.3)) { showsIcon = true }
        try await Task.sleep(for: .milliseconds(450))
        // A little slower than in the overlay: this is the first time anyone sees them
        withAnimation(.linear(duration: 1.3)) { measuring = 1 }
        try await Task.sleep(for: .milliseconds(1350))
        withAnimation(.linear(duration: 1.2)) { vertical = 1 }
        try await Task.sleep(for: .milliseconds(700))
        withAnimation(.linear(duration: 1.2)) { horizontal = 1 }
    }
}

/// Barrel along one side of the icon, turning into a dimension line between the side's ends.
private struct Dimension: View, Animatable {
    let axis: Axis
    let middle: CGPoint
    var progress: CGFloat

    private static let half: CGFloat = 48
    private static let barrel = BarrelScale(radius: 62, low: half, high: half)

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            guard progress > 0 else { return }
            /// A bar centered `along` the dimension line, `length` across it
            func mark(at along: CGFloat, length: CGFloat, width: CGFloat, opacity: CGFloat) {
                let size = axis == .horizontal ? CGSize(width: width, height: length) : CGSize(width: length, height: width)
                let center = axis == .horizontal ? CGPoint(x: middle.x + along, y: middle.y) : CGPoint(x: middle.x, y: middle.y + along)
                context.fill(Path(CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)),
                             with: .color(.primary.opacity(opacity)))
            }
            for i in BarrelScale.ticks {
                let isMajor = BarrelScale.isMajor(i), growth = Self.barrel.growth(at: progress)
                mark(at: Self.barrel.position(of: i, at: progress), length: (isMajor ? 11 : 6) * growth, width: isMajor ? 1.25 : 0.75,
                     opacity: 0.8 * Self.barrel.strength(of: i, at: progress))
            }
            let reach = Self.half * phase(progress, BarrelScale.reveal.from, BarrelScale.reveal.to)
            if reach > 0 {
                let line = axis == .horizontal
                    ? CGRect(x: middle.x - reach, y: middle.y - 0.5, width: reach * 2, height: 1)
                    : CGRect(x: middle.x - 0.5, y: middle.y - reach, width: 1, height: reach * 2)
                context.fill(Path(line), with: .color(.primary.opacity(0.65)))
                for end in [-reach, reach] { mark(at: end, length: 9, width: 1, opacity: 0.65) }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Snap, turning into a guide across the artwork.
private struct Guide: View, Animatable {
    let line: SnapLine
    let axis: Axis
    let start: CGPoint
    let color: Color
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            guard progress > 0 else { return }
            for piece in line.pieces {
                let stroke = piece.stroke(at: progress)
                let (low, high) = (min(stroke.from, stroke.to), max(stroke.from, stroke.to))
                let rect = axis == .vertical
                    ? CGRect(x: start.x + stroke.off - stroke.width / 2, y: start.y + low, width: stroke.width, height: high - low)
                    : CGRect(x: start.x + low, y: start.y + stroke.off - stroke.width / 2, width: high - low, height: stroke.width)
                context.fill(Path(rect), with: .color(color.opacity(0.9 * stroke.strength)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Fades in between two moments of an animation's progress.
private struct Appearing: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGFloat, to: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View { content.opacity(phase(progress, from, to)) }
}

// MARK: - Screen Recording

/// The System Settings list the user is about to visit: Graticule between two wireframe rows,
/// with its switch following the real permission and a pointer nudging toward it until then.
struct PermissionArtwork: View {
    let isOn: Bool

    private static let card = CGRect(x: 96, y: 84, width: 288, height: 132)
    private static let rowHeight: CGFloat = 44
    static let toggleCenter = CGPoint(x: card.maxX - 14 - 17, y: card.minY + rowHeight * 1.5)

    @State private var nudge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The list's name in System Settings
    private static let listTitle = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
    ) ? "Screen & System Audio Recording" : "Screen Recording"

    var body: some View {
        ZStack {
            Text(Self.listTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: Self.card.width - 8, alignment: .leading)
                .position(x: Self.card.midX, y: Self.card.minY - 14)

            VStack(spacing: 0) {
                placeholderRow(barWidth: 76)
                Divider().padding(.leading, 46)
                HStack(spacing: 10) {
                    AssetIcon("GraticuleIconSmall", size: 24)
                    Text("Graticule")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Switch(isOn: isOn)
                }
                .padding(.horizontal, 14)
                .frame(height: Self.rowHeight)
                Divider().padding(.leading, 46)
                placeholderRow(barWidth: 58)
            }
            .frame(width: Self.card.width, height: Self.card.height)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.07), radius: 16, y: 6)
            .position(x: Self.card.midX, y: Self.card.midY)

            // Gone once it's on, which also ends its endless nudge
            if !isOn {
                Pointer()
                    .offset(x: nudge ? 3 : 10, y: nudge ? 4 : 12)
                    .position(Self.toggleCenter)
                    .transition(.opacity)
            }
        }
        .frame(width: OnboardingLayout.width, height: OnboardingLayout.artworkHeight)
        .animation(.easeOut(duration: 0.25), value: isOn)
        .onAppear {
            guard !reduceMotion, !isOn else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { nudge = true }
        }
    }

    private func placeholderRow(barWidth: CGFloat) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(0.07))
                .frame(width: 24, height: 24)
            Capsule()
                .fill(Color.primary.opacity(0.08))
                .frame(width: barWidth, height: 7)
            Spacer()
            Capsule()
                .fill(Color.primary.opacity(0.06))
                .frame(width: 34, height: 20)
        }
        .padding(.horizontal, 14)
        .frame(height: Self.rowHeight)
    }
}

/// A System Settings switch, drawn so it can't be clicked: only System Settings can turn it on.
private struct Switch: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Color.accentColor : Color.primary.opacity(0.12))
            .frame(width: 34, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                    .padding(2)
            }
            .animation(.spring(duration: 0.35, bounce: 0.3), value: isOn)
    }
}

/// The system arrow pointer, positioned by its tip (the cursor's hot spot).
private struct Pointer: View {
    var body: some View {
        let cursor = NSCursor.arrow
        Image(nsImage: cursor.image)
            .offset(x: cursor.image.size.width / 2 - cursor.hotSpot.x, y: cursor.image.size.height / 2 - cursor.hotSpot.y)
    }
}

// MARK: - Shortcuts

/// The top of a screen: the menu bar with Graticule's menu open, showing the shortcuts as the
/// user records them. The command whose shortcut just changed lights up.
struct MenuBarArtwork: View {
    let lastChange: (command: Command, date: Date)?

    private static let screen = CGRect(x: 60, y: 60, width: 360, height: 204)
    private static let menuBarHeight: CGFloat = 24
    /// The status item's left edge, which the menu lines up with.
    private static let itemX: CGFloat = 176
    /// The middle of the status item, in the artwork.
    static let itemCenter = CGPoint(x: screen.minX + itemX + 15, y: screen.minY + menuBarHeight / 2)

    @State private var highlighted: Command?

    var body: some View {
        ZStack(alignment: .topLeading) {
            menuBar
            menu
                .offset(x: Self.itemX - 5, y: Self.menuBarHeight + 3)
        }
        .frame(width: Self.screen.width, height: Self.screen.height, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12)
            .strokeBorder(Color.primary.opacity(0.1)))
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .position(x: Self.screen.midX, y: Self.screen.midY)
        .frame(width: OnboardingLayout.width, height: OnboardingLayout.artworkHeight)
        .task(id: lastChange?.date) {
            guard let lastChange else { return }
            withAnimation(.easeOut(duration: 0.15)) { highlighted = lastChange.command }
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.4)) { highlighted = nil }
        }
    }

    private var menuBar: some View {
        HStack(spacing: 0) {
            Image(systemName: "apple.logo")
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.55))
                .padding(.trailing, 14)
            HStack(spacing: 12) {
                ForEach([30, 22, 26], id: \.self) { width in
                    Capsule().fill(Color.primary.opacity(0.1)).frame(width: CGFloat(width), height: 6)
                }
            }
            Spacer()
        }
        .padding(.leading, 14)
        .frame(width: Self.screen.width, height: Self.menuBarHeight)
        .overlay(alignment: .topLeading) {
            // Graticule's status item, open, then the system's own items
            HStack(spacing: 12) {
                Image("MenuBarIcon")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 21, height: 21)
                    .frame(width: 30, height: 20)
                    .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                ForEach([16, 16, 14], id: \.self) { width in
                    RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.1)).frame(width: CGFloat(width), height: 10)
                }
                Text("9:41")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.55))
            }
            .frame(height: Self.menuBarHeight)
            .offset(x: Self.itemX)
        }
        .background(Color.primary.opacity(0.035))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            item(.measure)
            item(.alignmentGuides)
            Divider().padding(.horizontal, 10).padding(.vertical, 4)
            item("Settings\u{2026}", keys: "\u{2318},")
        }
        .padding(5)
        .frame(width: 172)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.1), radius: 12, y: 6)
    }

    private func item(_ command: Command) -> some View {
        item(command.title, keys: KeyboardShortcuts.getShortcut(for: command.shortcutName)?.description ?? "",
             isHighlighted: highlighted == command)
    }

    private func item(_ title: String, keys: String, isHighlighted: Bool = false) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys)
                .foregroundStyle(isHighlighted ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                .contentTransition(.numericText())
        }
        .font(.system(size: 12))
        .foregroundStyle(isHighlighted ? .white : .primary)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(isHighlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Shared

/// A light measurement pill, as on the installer background, in the overlay pills' font.
private struct MeasurePill: View {
    let content: Text

    init(_ content: Text) { self.content = content }

    var body: some View {
        content
            .font(Font(OverlayStyle.pillFont(size: 12) as CTFont))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
    }
}
