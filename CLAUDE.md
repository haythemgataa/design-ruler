# Graticule — Build Blueprint

Complete guide for building and maintaining this macOS pixel inspector, a menu bar app.
Named Design Ruler until 0.2.3, when it was also a Raycast extension; git history has both.

---

## 1. What This Does

Two tools for macOS pixel inspection and alignment verification:

**Measure** — Fullscreen overlay (frozen screenshot), crosshair follows
cursor showing detected edges in 4 directions with live "W × H" dimensions.
Arrow keys skip past edges. Drag to select regions (snap-to-edges). ESC exits.

**Alignment Guides** — Fullscreen overlay, click to place guide lines
(vertical/horizontal). Tab toggles direction, spacebar cycles color (5
presets). Hover a line to see "Remove" state, click to delete. ESC exits.

Both commands support multi-monitor (one window per screen, cursor activates)
and zoom (Z cycles 1x → 2x → 4x, cursor-anchored, pans 1:1 with the cursor).

Around them: menu bar icon, configurable global keyboard shortcuts,
onboarding, settings window (preferences, launch at login, Sparkle
auto-updates), and DMG distribution via GitHub Releases.

---

## 2. Architecture Overview

```
App (App/) — the menu bar app
  ├─ main.swift                    — entry point (NSApplication.shared.run())
  ├─ AppDelegate.swift             — wires MenuBar, Settings, Onboarding, Hotkeys, Coordinators; launchMeasure/launchAlignmentGuides
  ├─ MenuBar/MenuBarController.swift — NSStatusItem, dropdown, icon state, callbacks
  ├─ Hotkeys/
  │   ├─ HotkeyController.swift    — session-aware global hotkey dispatch
  │   └─ HotkeyNames.swift         — KeyboardShortcuts.Name extensions + Command (title, icon, shortcut name, other)
  ├─ Settings/
  │   ├─ SettingsView.swift        — the 3 tab views: General (with the app's version and updates), Measure, Alignment
  │   ├─ SettingsComponents.swift  — SettingsPane (tab wrapper), PaneHeader, SettingLabel, ShortcutRow/ShortcutRecorder, SectionFooter, BetaBadge, AssetIcon
  │   └─ SettingsWindowController.swift — toolbar-tab window (3-branch reuse), SettingsTabViewController (per-tab resize)
  ├─ Onboarding/
  │   ├─ OnboardingWindowController.swift — OnboardingModel (pages, permission state) + first-launch window, relaunch
  │   ├─ OnboardingView.swift      — page layout: artwork, title, message, controls, page dots + primary button
  │   └─ OnboardingArtwork.swift   — Graticule (polar grid, ripple), Welcome / Permission / MenuBar artwork, MeasurePill
  ├─ Support/
  │   ├─ CommandGlyph.swift        — the two tools' icons, drawn in SwiftUI
  │   ├─ AppBuild.swift            — version, build, beta flag, canAutoUpdate (Developer ID Team ID present)
  │   └─ AppPreferences.swift      — @Observable singleton over UserDefaults
  └─ Resources/
      ├─ Assets.xcassets           — app icon, menu bar icon, in-app icons (light/dark)
      ├─ Graticule.entitlements    — Hardened Runtime (empty dict)
      └─ Info.plist                — LSUIElement, Sparkle keys, bundle metadata (written by xcodegen)

Core (Core/) — GraticuleCore, a local Swift package with no dependencies (open/package access)
  ├─ Package.swift
  ├─ Tests/
  │   ├─ GraticuleCoreTests/        — `swift test --package-path Core`: test scenes with their right readings
  │   │                               (Support/), captures of them (Fixtures/), reports to run by hand (Reports/)
  │   └─ FixtureCapture/            — capture.sh retakes the captures; not part of the package
  └─ Sources/GraticuleCore/
      ├─ Overlay/
      │   ├─ OverlayCoordinator.swift   — shared lifecycle base (session guards, startup order, exit)
      │   ├─ OverlayWindow.swift        — shared window base (config, tracking, throttle)
      │   ├─ ScreenCapture.swift        — shared ScreenCaptureKit batch capture (all screens, 5s cap)
      │   ├─ CoordinateConverter.swift  — AppKit ↔ CG point + rect conversion
      │   ├─ ZoomState.swift            — ZoomLevel enum, ZoomState, capture ↔ window mapping
      │   ├─ CursorManager.swift        — state machine, 5 states, cursorUpdate pattern
      │   └─ PermissionChecker.swift    — screen recording check/request
      ├─ Measure/
      │   ├─ MeasureCoordinator.swift   — open class, OverlayCoordinator subclass
      │   ├─ MeasureWindow.swift        — OverlayWindow subclass, edge detection + drag
      │   ├─ EdgeDetector.swift         — one screen's detector: skip state, border mode (smart corrections), snap
      │   ├─ ColorMap.swift             — the capture's bytes, the edge scan (flat / trend), 1px borders, drag snap
      │   ├─ DirectionalEdges.swift     — EdgeHit + DirectionalEdges models
      │   ├─ CrosshairView.swift        — 4 lines, cross-feet, W×H pill (via PillRenderer)
      │   ├─ SelectionManager.swift     — drag lifecycle, edge snapping, hover tracking
      │   └─ SelectionOverlay.swift     — selection rendering, snap animation, shake
      ├─ AlignmentGuides/
      │   ├─ AlignmentGuidesCoordinator.swift — open class, OverlayCoordinator subclass
      │   ├─ AlignmentGuidesWindow.swift — OverlayWindow subclass, guide line management
      │   ├─ GuideLineManager.swift     — preview line, placed lines, hover detection
      │   ├─ GuideLine.swift            — line rendering, position pills (via PillRenderer)
      │   ├─ GuideLineStyle.swift       — 5 color presets (dynamic, red, green, orange, blue)
      │   └─ ColorRingIndicator.swift — the 5 colors as a ring that turns around the cursor, auto-hide
      ├─ Launch/
      │   ├─ LaunchAnimation.swift      — base for a tool's launch animation: timeline, hand-over, shared drawing, easings
      │   ├─ BarrelLaunch.swift         — Measure: a scale unrolls and slides onto the edges
      │   └─ SnapLaunch.swift           — Alignment Guides: scattered lines snap into the guide
      └─ Rendering/
          ├─ PillRenderer.swift         — shared pill factories, font, paths, text, shadows
          ├─ HintBarView.swift          — glass hint bar, slide animation, expand/collapse
          ├─ HintBarContent.swift       — SwiftUI keycap layouts, HintBarTextStyle
          ├─ ZoomPill.swift             — zoom level pill, while the hint bar is hidden
          ├─ OverlayStyle.swift         — public: the pill font and guide colors, for the app's pictures of the overlay
          ├─ Easing.swift               — public: phase() and the easing curves
          ├─ DesignTokens.swift         — centralized colors, radii, durations, BlendMode
          └─ TransactionHelpers.swift   — CATransaction.instant{} and .animated{}, CAShapeLayer.setPath (path morphs)

Project
  ├─ project.yml                   — xcodegen spec (GraticuleCore from Core/, Sparkle, KeyboardShortcuts)
  ├─ Graticule.xcodeproj           — generated by xcodegen and committed: releases build it as is,
  │   │                              CI fails if it or Info.plist doesn't match project.yml (pinned xcodegen)
  │   └─ project.xcworkspace/xcshareddata/swiftpm/Package.resolved — the app's pins (Sparkle,
  │      KeyboardShortcuts); committed, xcodegen leaves it in place
  └─ ExportOptions.plist           — Developer ID export for xcodebuild -exportArchive

CI/CD (.github/workflows/)
  ├─ ci.yml                        — push to main / PR → project check + compile + ad-hoc test DMG artifact
  ├─ build-release.yml             — vX.Y.Z tag → signed+notarized or unsigned DMG → draft release
  └─ update-appcast.yml            — release-publish → EdDSA sign → appcast.xml → upload (needs the key)

Scripts (scripts/)
  ├─ create-dmg.sh                 — branded DMG from a built .app, then checks the app inside (shared by ci + release)
  ├─ install-create-dmg.sh         — create-dmg pinned by commit, for the workflows (no brew in the release job)
  ├─ install-xcodegen.sh           — XcodeGen pinned by SHA-256, for ci.yml and for regenerating the project
  ├─ check-library-validation.sh   — fails if dyld would refuse an embedded framework at launch
  ├─ generate-appcast.sh           — Sparkle appcast.xml generation from env vars
  ├─ make-app-icon.swift           — app icon and in-app icons from the three square Blender renders
  ├─ make-art.swift                — draws the DMG background and the README banners
  └─ assets/dmg-background.png     — 1200×864 branded DMG background (600×432 window)
```

### Key Design Principles
- **App and core**: `GraticuleCore` holds all overlay/detection/rendering code and builds on its
  own (`swift build --package-path Core`). The app only sees its `public`/`open` API: the two
  coordinators, and what onboarding draws the overlay with (`OverlayStyle`, `BarrelScale`, `SnapLine`,
  easing).
- **Sessions inside a running app**: an overlay session starts and ends without touching the app's
  life. `run()` returns right away; ESC ends the session and the app stays in the menu bar.
- Shared base classes: `OverlayCoordinator` (lifecycle) and `OverlayWindow` (window setup).
  Each command subclasses both, providing only command-specific factory/hook overrides.
- Single class for edge detection (no ImageEdgeDetector wrapper).
- EdgeHit is small: `distance`, `screenPosition` (where the edge is on its axis, CG coords; nothing
  reads it yet) and `borderAbsorbed` (a 1px border is counted: the green tick).
- Detection is tested without a screen: `swift test --package-path Core` (section 6).
- Multi-monitor: `OverlayCoordinator.run()` captures all screens before creating any windows.
- Zoom: `ZoomState` is a value type owned per-`OverlayWindow`. Only the screenshot
  content layer scales; overlay UI stays screen-space. See section 8.
- CursorManager: centralized state machine using `NSCursor.set()` + `cursorUpdate(with:)`.
- Global state (color, direction) lives in coordinator subclasses, synced via callbacks.
- Design tokens: all shared colors, radii, durations, blend mode in `DesignTokens.swift`.
- Pill rendering: `PillRenderer` provides factories for all pill types (dimension, position, selection).
- **Callback decoupling**: `MenuBarController` has no coordinator imports — uses
  `onMeasure`/`onAlignmentGuides`/`onSessionEnd` callbacks wired by `AppDelegate`.

---

## 3. What NOT To Do

### NO SVG Rendering via NSImage
NSImage from SVG with filter effects (drop shadows, blur) causes **80%+
CPU** because AppKit re-renders the SVG on every draw call.
- Draw everything natively with NSBezierPath / CAShapeLayer
- For static overlays, render once into `layer.contents` bitmap

### NO AX Detection
Adds complexity with minimal benefit over image-based detection.

### NO Snap Engine
Snapping cursor to edges is disorienting. Arrow-key skipping is better.

### NO NSCursor push/pop or resetCursorRects
Pushed cursors and cursor rects get overridden by the system on borderless
windows. `CursorManager` uses `NSCursor.set()` directly and `OverlayWindow`
overrides `cursorUpdate(with:)` (via `.cursorUpdate` tracking area option)
to re-apply the correct cursor on every system callback.

### NO Absolute-Coordinate Paths for Animated Layers
`CAShapeLayer.path` with absolute screen coordinates morphs point-by-point
instead of sliding. Use `layer.frame` for position + local-origin `path`
so Core Animation can interpolate the frame's position.

### NO masksToBounds + Shadows on Same Layer
`masksToBounds = true` clips shadows. Use a parent "wrapper" layer for the
shadow, with the clipped content layer as a sublayer.

### NO fputs/Debug Logging in Production Code
Remove debug logging entirely instead of gating with `#if DEBUG`.

### NO configure() Before setMode() on HintBarView
`HintBarView.setMode()` must be called BEFORE `configure()`. Calling
`configure()` first instantiates the wrong SwiftUI content views.

---

## 4. Coordinate Systems — The #1 Source of Bugs

- **AppKit**: origin at BOTTOM-LEFT (y increases upward)
- **CG (CoreGraphics)**: origin at TOP-LEFT (y increases downward)

### Rules
- Mouse events from NSWindow → AppKit coords
- Screen captures (ScreenCaptureKit CGImages) → CG coords
- ColorMap pixel buffer → CG coords
- CrosshairView draws in AppKit coords
- EdgeHit.screenPosition → CG coords

### Conversion
```swift
let appKitY = screenHeight - cgY
```

### Multi-Monitor
Use `mainScreen.frame.height` as the reference height for conversions:
```swift
let mainHeight = NSScreen.screens.first!.frame.height
let cgY = mainHeight - appKitY - height
```

---

## 5. Capture-Before-Window Pattern

Creating fullscreen windows steals focus — title bars gray out. Fix:

1. Capture ALL screens BEFORE creating ANY windows
2. Use captured images as window backgrounds (the content layer's `contents`, section 8)
3. Use the same capture data (ColorMap/CGImage) for edge detection
4. User sees frozen frames — no visible disruption

`OverlayCoordinator.run()` enforces the full sequence:

```swift
// Base run() orchestrates:
// 1. Permission check
// 2. Detect cursor screen (NSEvent.mouseLocation + NSMouseInRect)
// 3. resetCommandState()
// 4. captureAllScreens() — one ScreenCaptureKit batch; Measure also builds EdgeDetectors.
//    Failed screens are dropped; nothing captured → abortStartup() (no black overlays)
// 5. setActivationPolicy(.accessory)
// 6. Cleanup old windows
// 7. createWindow() per captured screen — subclass factory; wireCallbacks() — subclass wiring
// 8. Show all windows
// 9. makeKey cursor screen, showInitialState() — starts the tool's launch animation
// 10. Signal handler, inactivity timer
```

`ScreenCapture.captureScreens(_:)` captures every screen concurrently in a detached task, waiting
at most 5s for the whole batch. On macOS 15.2+ it captures each screen's rect with
`SCScreenshotManager.captureImage(in:)`, which matches `screencapture`: window shadows and the menu
bar's backdrop included, cursor left out. macOS 14 to 15.1 fall back to a display filter (one
`SCShareableContent` query), which drops them. There is no warmup capture: it only doubled the work.

The cursor screen gets the hint bar; other screens get `hideHintBar: true`.

---

## 6. Edge Detection Algorithm

`ColorMap` holds one screen's capture and scans it. `EdgeDetector` adds the cursor, the arrow-key
skips and the Count 1px Borders mode. `swift test --package-path Core` covers all of it (see Tests below).

### The capture's own bytes
`ColorMap(capture:)` reads the capture's bytes as they are (BGRA from ScreenCaptureKit; the order of
the three color bytes doesn't matter, only differences are compared). It never converts them to
sRGB: a wide-gamut display's capture carries a ±1 dither, and the conversion widens it to 4 levels
for a saturated blue and 7 for a green. Any other pixel layout is redrawn in the image's own color
space, which converts nothing.

### What an edge is
From the cursor's pixel, walk pixel by pixel in 4 cardinal directions. A change is measured on the
channel that changes most (`max(|dR|, |dG|, |dB|)`), in levels of an 8-bit channel. An edge is a
break in the color, not a drift: a line runs through gradients, soft shadows and dither and stops at
the hard edge behind them. The scan reads the area it is in one of two ways:

- **Flat**: nothing within 4 pixels of the start, along the scan or across it, is exactly one level
  apart (that would be dither or a gentle ramp), and the scan doesn't start on an even ramp. The
  first pixel 2 or more levels from the start's color is an edge. This is the rule Measure always
  had, so flat, clean areas read as before. A pixel 1 level off moves the scan to the trend for the
  rest of the area, unless the next pixels sit still 2 or more levels away (a faint edge softened
  over one pixel).
- **Trend**: anywhere else. The scan keeps the color's level and slope and an edge is a pixel more
  than 3.5 levels off what they predict. Each pixel moves the level by half its miss and the slope by
  a fifth; the slope starts from a line fitted to the 7 pixels around the start and is capped at 8
  levels a pixel. A miss under 5.5 also has to last: the next pixel must be 2 off the same way.

Two refinements place the edge:
- **A ramp that runs on**: if every pixel after a break keeps moving the same way, up to a change at
  least twice as large within 8 pixels, the break is a ramp getting steeper (a tight shadow against
  its card) and the scan follows it to the larger change.
- **Anti-aliasing**: one pixel in between two sides belongs to the side it is closer to, so a pill is
  as wide from inside as the gap beside it is short.

Limits, by design: in a dithered or graded area an edge under 4 levels isn't seen (2 in a flat, clean
one); a gradient steeper than 8 levels a pixel reads as an edge; a single pixel whose color lies
between its neighbors' is anti-aliasing, never a hairline border. The numbers are `ColorMap.Tune`.

### 1px Borders
At each edge the scan also looks for a 1px border starting there: a line of one color (pixels within
2 levels) no wider than a point, with a change of 4 or more on its far side, after which the color
settles (a tight shadow goes on fading). A single pixel only counts if it turns back on some channel
(darker than both sides, say), so anti-aliasing is never a border, and a hairline (one device pixel
at 2x) counts as its own width. One scan serves the three modes; the mode decides whether the border
counts (`corrections` preference, shown as "Count 1px Borders": Smart / Always / Never):
- **smart** — tries all 4 combinations per axis (each end with or without its border) and picks
  the first whose size lands on the 4px grid, counting borders where it can
- **include** — counts every 1px border a line reaches, a neighbor's too: from outside a bordered
  box the reading is 1 more per border
- **none** — never counts one

A counted border gets the green tick (`EdgeHit.borderAbsorbed`).

### Retina Scale Factor
```swift
let scale = CGFloat(pixelWidth) / screenFrame.width  // 2.0 on Retina
```
- Point-to-pixel: multiply by scale
- Pixel-to-point: divide by scale
- Clamp pixel coords to `[0, width-1]` / `[0, height-1]`

### Edge Skipping (Arrow Keys)
Skip counts per direction. Arrow key increments, shift+arrow decrements,
mouse move resets all to 0. Both stop at the ends (they return nil, so nothing updates):
an arrow once the line runs to the screen edge (no edge before or after the press),
shift+arrow at the nearest edge.

**Getting past a skipped edge**: the next area starts where 3 pixels in a row are each within 3
levels of the one before. The scan then reads that area afresh (flat or trend). A 1px border is too
thin to be an area, so no press stops inside one.

**Critical bug to avoid**: compare those pixels with each other, never with the area left behind.
A new area always differs from the old one, so the scan would never settle, return nil, and the
line would disappear.

### Drag Snap
`ColorMap.snap` scans inward from 7 points on each side of the dragged rect, with the same scan as
hovering: it passes a shadow and stops at the card or window that casts it. Each side takes its
outermost hit (at least 2 of the 7 must find an edge, or the snap fails and the selection shakes).
The mode then applies to the object's own 1px border as it would to a hover inside it, so a drag
around a box reads what hovering in it reads.

### Screen Boundary Handling
- Clamp cursor pixel coords: `min(max(px, 0), width - 1)`
- When no edge detected (nil), use screen boundary as endpoint
- Always draw all 4 crosshair lines (to edge or to screen boundary)
- Only draw cross-foot marks at detected edges, not screen boundaries
- Dimension pill: `edges.left?.distance ?? (cursor.x - bounds.minX)`

### Tests
`swift test --package-path Core` (CI runs it). `Tests/GraticuleCoreTests/Support/Scenes.swift`
describes four scenes (flat cards, borders, gradients, shadows) with the reading every hover and drag
should give in each mode. Each scene is read drawn in code at 2x and 1x, dithered in code, and from
two captures of a MacBook Pro's display (`Fixtures/`: the scene in a web view, and drawn by an AppKit
view, which that display's capture dithers), at a spread of cursor positions around each case.
- Changing a scene's boxes means retaking the captures: `Core/Tests/FixtureCapture/capture.sh`.
- `Reports/` holds three tests that only write a table when their environment variable is set:
  readings (`READINGS=file`), arrow-key sequences (`SKIPS=file`), speed (`SPEED=1`, use `-c release`).
- A new detection rule gets a case in `Scenes.swift` first.

---

## 7. Crosshair Color — Always Visible

Use white with the difference blend to invert against the background.
Dark backgrounds get bright lines, bright backgrounds get dark lines.

```swift
// In CrosshairView — line layers use:
lineLayer.compositingFilter = BlendMode.difference  // from DesignTokens.swift
```

The W×H pill and hint bar use normal blend with a dark background so
text stays readable.

The arms stop 5pt from the cursor, with a 1pt dot on it, so the pixel it points at stays visible.
The lines path always has the same elements (an edge inside the gap leaves an empty arm), because
arrow-key skips morph it.

Two difference-blended lines on top of each other invert twice and vanish. Whatever draws near the
crosshair or a guide has to stay off their lines or stand in for them (the launch animations, the
preview line hidden under a guide just placed). A group with one difference filter is composited
first, so lines crossing inside it don't cancel out.

Red means "remove" (hovered selections and guides) and is one of the guide colors, so the overlay
uses no red accent, although the app icon has a red hairline.

---

## 8. Zoom

Z cycles zoom 1x → 2x → 4x → 1x. Shared infrastructure in `OverlayWindow`,
so both commands get it for free. Models live in `ZoomState.swift`.

### Two Coordinate Spaces
Zoom introduces a third space on top of AppKit/CG (see section 4):

- **capture space** — coordinates in the original unzoomed screenshot.
  All persistent state (edges, selections, guide lines) is stored here.
- **window space** — where things actually appear on screen right now.
  Depends on the current zoom level and pan offset.

`ZoomState.swift` provides the mapping functions:
```swift
windowPointToCapturePoint(_:zoomState:screenSize:)  // window → capture
capturePointToWindowPoint(_:zoomState:)             // capture → window
panOffsetForZoom(cursorWindowPoint:currentZoom:newLevel:screenSize:)
panOffsetForMove(from:to:zoomState:screenSize:)     // pan for a mouse move
clampPanOffset(_:zoomLevel:screenSize:)
```

**Rule**: convert incoming cursor points to capture space before detection or
storage; convert stored points back to window space for rendering. At 1x with
zero pan both conversions are the identity.

### Content Layer
`OverlayWindow.setupContentLayer(screenshot:screenSize:)` creates the CALayer
that holds the screenshot and receives the zoom transform. Only the screenshot
scales — crosshair, pills, guide lines, and hint bar live outside the content
layer so they stay at screen-space size.

- `anchorPoint` MUST be `(0, 0)`. All zoom math assumes origin-based scaling;
  the default `(0.5, 0.5)` scales from center and breaks both cursor anchoring
  and pan clamping.
- `magnificationFilter` / `minificationFilter` = `.nearest` for crisp pixels.
- `ZoomState.contentTransform` composes scale then translate (translate applied
  in scaled space, so pan offsets stay in capture units).

### Zoom Toggle (`handleZoomToggle`)
Z is matched by the character it types (`charactersIgnoringModifiers == "z"`), not
`keyCode` 6, so it follows AZERTY/QWERTZ; non-Latin layouts fall back to keyCode 6.
Key repeats are ignored.
0. `cancelPanAnimations()` — Measure drops an in-flight peek, restoring the home pan
1. Compute the next level via `ZoomLevel.next()`
2. `panOffsetForZoom` solves for the pan that keeps the cursor's pixel fixed
3. `clampPanOffset` keeps the viewport inside the capture bounds
4. Animate `contentLayer.transform` over `DesignTokens.Animation.zoom` (0.25s)
5. `isAnimatingZoom` suppresses pan updates for the animation duration (a generation
   counter stops an earlier Z press's timer from clearing it mid-animation)
6. `zoomDidChange()` — subclass hook (guides reposition their lines here)

### Pan (`updateZoomPan`)
Called on every mouse move, BEFORE the subclass's `handleMouseMoved` (after the
`cancelPanAnimations` hook, where Measure cancels an in-flight peek), with the
previous cursor (`lastCursorPosition`) and the new one. Guarded by `isZoomed`,
`!isAnimatingZoom`, `!isPeekAnimating`. `panOffsetForMove` gives 1:1 cursor tracking:
the cursor's window point maps to the capture point it would be over at 1x, so the
screen's edges reach the capture's edges.

Measure's drag holds the view still (`mouseDragged` doesn't pan), so the selection
follows the cursor on screen; panning would grow it zoom × faster than the cursor.
That leaves the view out of step. Drag events record the cursor with
`trackCursorWithoutPanning(to:)`, and the next moves close the gap in proportion to
the distance moved toward the screen edge the cursor heads for, per axis: no jump,
the content never moves with the cursor, and the view is back in step at the edge.
In step, `panOffsetForMove` is exactly 1:1 tracking.

### Reset
`resetZoom()` snaps back to 1x with identity transform, then calls `zoomDidChange()`
so selections and guide lines re-project. Called by
`OverlayCoordinator` on exit and when deactivating a window during a
monitor switch — each window owns an independent `ZoomState`, so zoom does
not follow the cursor across screens.

### Zoom Level Feedback
- Hint bar visible: `hintBarView.flashZoomLevel(_:)` — the Z keycap
  cross-fades "Z" out (scale 0.6 + blur) and the level text ("x2") in
- Hint bar hidden: `showZoomFallbackPill(level:)` — subclass-provided pill,
  debounced auto-hide

### Peek Pan (Measure only)
When an arrow-key skip lands on an edge outside the zoomed viewport,
`MeasureWindow.peekToEdge` pans to reveal it, holds, then returns:
- pan-out `peekPan` (0.2s) → hold `peekHold` (0.6s) → return `peekReturn` (0.2s)
- The crosshair layer gets a counter-translation so it visually travels with
  the content instead of staying pinned to the cursor
- A `DispatchWorkItem` drives the return phase; mouse movement, a click or Z cancels
  it via `cancelPeek()` (user is taking over), which restores `peekHomePan`. A click
  must cancel before it maps the cursor (`mouseDown`): the crosshair travels with the
  peeked content, away from the hidden cursor
- `peekHomePan` holds the cursor-tracking pan while a peek is in flight; a second
  arrow press measures from it, not from the peeked pan
- `peekGeneration` is bumped on every peek and cancel; the return item and its
  completion only act if the generation still matches
- Visibility test uses a 20px margin at the viewport edges
- Past the last edge the line runs to the screen edge, and the peek reveals that
- No-op at 1x

---

## 9. Rendering Performance Rules

### CAShapeLayer Updates (GPU-composited)
- No `draw()` override — only CALayer property updates on mouse move
- `CATransaction.instant { }` for instant updates (every mouse move)
- `CATransaction.animated(duration:) { }` for animated transitions
- `contentsScale = backingScaleFactor` on ALL layers for Retina sharpness
- Lines + feet in one `CATransaction.instant` block
- Pill in a separate block (animated on flip via `CATransaction.animated`, instant otherwise)
- Pill bg layers: use `frame` + local-origin `path` so `frame` animates
  on flip (absolute-coordinate paths morph instead of sliding)
- Raw `CATransaction.begin()`/`commit()` only for blocks needing `setCompletionBlock`

### Wrapper Layer Pattern for Shadows
When `masksToBounds = true` is needed for clipping (e.g., rounded corners),
shadows cannot render on the same layer. Use a parent wrapper layer for the
shadow, with the clipped content layer as a sublayer.

### HintBarView (static, renders ONCE)
- Override `wantsUpdateLayer` → `true`
- Render into NSBitmapImageRep, set as `layer.contents`
- Guard: `if layer.contents != nil { return }`
- Set `wantsLayer = true` when creating the view

### Target: <5% CPU During Mouse Movement

---

## 10. Hint Bar Behavior

### Layout
- Glass panel with adaptive brightness sampling (dark/light mode aware)
- macOS 26+: liquid glass morph via SwiftUI `GlassEffectContainer`
- Older macOS: `NSVisualEffectView` fallback
- Keycaps drawn with NSBezierPath (arrows, shift, space, tab, escape)

### States
- **Expanded**: full instructional text with keycap illustrations
- **Collapsed**: compact keycap-only bar
- Minimum 3-second expanded display before auto-collapse on first mouse move

### Positioning
- Default: bottom center, 20px margin
- When cursor near bottom: slide to top (48px margin to clear MacBook notch)
- Slide animation: two-phase CAAnimationGroup (slide-out 0.1s + slide-in
  0.15s), both easeOut. `isAnimating` guard prevents overlapping animations.

### Modes
- Measure mode: arrow key hints
- Alignment Guides mode: tab, spacebar, click hints

### Critical Setup Order
`HintBarView.setMode()` MUST be called BEFORE `configure()`.
`OverlayWindow.setupHintBar()` enforces this order automatically.
On the pre-macOS 26 fallback path, `init` builds the collapsed left panel for the
default (Measure) mode and that view type doesn't follow `state.mode`, so
`setMode()` swaps it for the mode's content.

### Preference
- Show Hint Bar (on by default): `AppPreferences.showHintBar`. The app passes the inverse as the
  core's `hideHintBar`, which hides the hint bar entirely
- Hint bar only shown on cursor's screen (multi-monitor)

---

## 11. User Preferences

UserDefaults via `AppPreferences`:

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| hideHintBar | Bool | false | Read and written inverted as `AppPreferences.showHintBar`: the Show Hint Bar switch (General tab, on by default) |
| corrections | String | "smart" | "Count 1px Borders" menu: Smart / Always / Never (values smart, include, none; Measure tab) |
| remembersGuideStyle | Bool | false | Remember Color and Direction: start Guides with `guideStyle`/`guideDirection` (Alignment tab) |
| guideStyle | String | "dynamic" | Color the last Guides session ended with (`GuideLineStyle` raw value). Saved even while Remember is off |
| guideDirection | String | "vertical" | Direction the last Guides session ended with: vertical, horizontal. Saved even while Remember is off |
| hasCompletedOnboarding | Bool? | nil | Onboarding finished, or closed once Screen Recording was on. Nil until the first launch with onboarding decides: true for an install from before it that can already record the screen, else false. Decided once only: a relaunch for the permission isn't a first launch and has it on |
| hasRequestedScreenRecording | Bool | false | Onboarding asked for Screen Recording: after a relaunch (to apply it) it resumes on that page |
| Launch at Login | SMAppService | on | Registered on first launch (`hasLaunchedBefore`); toggle via SMAppService.mainApp (General tab) |
| Measure shortcut | KeyboardShortcuts | unassigned | Global hotkey for Measure (Measure tab) |
| Alignment Guides shortcut | KeyboardShortcuts | unassigned | Global hotkey for Alignment Guides (Alignment tab) |
| Auto-check for updates | Sparkle | on | Sparkle automaticallyChecksForUpdates (General tab, Check for Updates in its header) |

---

## 12. Key Behaviors

### Measure
- **Launch**: captures all screens, fullscreen overlays appear, cursor hidden, the edges around the
  cursor are read at once, and Barrel plays: the crosshair and its pill come in halfway through
- **Mouse move**: crosshair follows cursor, edges detected, W×H updates.
- **Arrow keys**: skip to next edge in that direction, stopping once the line reaches the
  screen edge
- **Shift+arrow**: un-skip (bring edge closer)
- **Mouse move**: resets all skip counts
- **Drag**: select region with snap-to-edges; the snap follows Count 1px Borders like a hover does.
  A drag under 4x4pt is dropped; one with no object inside shakes. While
  zoomed the view holds still during the drag and eases back into step as the mouse moves on
- **Hover selection**: pointing hand cursor, click to remove
- **Z**: cycle zoom 1x → 2x → 4x → 1x (cursor-anchored)
- **Arrow keys while zoomed**: peek pan reveals off-viewport edges, then returns
- **ESC**: exits silently, restores the cursor, resets zoom
- **Pill flip**: animates 0.15s easeOut when swapping sides near edges

### Alignment Guides
- **Launch**: captures all screens, fullscreen overlays, Snap plays and turns into the preview line.
  Starts dynamic + vertical; with Remember Color and Direction on it starts with
  the color and direction the last session ended with (preview, resize cursor, pill, every screen)
- **Tab**: toggle preview direction (vertical ↔ horizontal)
- **Spacebar**: cycle color (dynamic → red → green → orange → blue)
- **Click**: place guide line at cursor (with position pill showing X or Y coord)
- **Hover placed line**: 5px screen-space threshold (divided by zoom scale for
  the capture-space comparison), line turns red+dashed, "Remove" pill,
  pointing hand cursor
- **Click hovered line**: removes it (it opens at the click and runs off both edges)
- **Conflict resolution**: hover-first — clicking a hovered line removes it;
  clicking where no line is hovered places a new one
- **Z**: cycle zoom 1x → 2x → 4x → 1x; placed lines stay on the same pixels
- **ESC**: exits, resets zoom

### Shared
- Multi-monitor: one window per screen, mouse enter/exit activates
- Zoom: per-window state, resets to 1x when leaving a screen
- Zoom feedback: hint bar Z keycap flashes the level; fallback pill when hidden
- Hint bar: expanded → collapsed after 3s, bottom ↔ top slide
- 10-minute inactivity watchdog auto-exits
- SIGTERM during a session restores the cursor, then quits the app. `handleExit()` restores `SIG_DFL` so the app is killable between sessions
- No warmup capture; if no screen could be captured the session aborts (`onSessionEnd`)

---

## 13. Animations

All animations use Core Animation (GPU-composited, ~0 CPU cost).

### Pill Position Swap (CrosshairView)
When the pill flips sides (right↔left near screen edge, above↔below near
top), the translation animates 0.15s easeOut instead of jumping instantly.
Implemented by splitting `update()` into two CATransaction blocks: lines/feet
always instant, pill conditionally animated when flip detected via
`pillIsOnLeft`/`pillIsBelow` state booleans.

### Hint Bar Slide (HintBarView)
Two-phase `CAAnimationGroup` on `position.y`: slide-out (0.1s easeOut) then
slide-in (0.15s easeOut, `beginTime` 0.1). Model value (`frame.origin.y`)
set immediately; animation overrides presentation layer. `isAnimating` flag
prevents overlapping animations.

### Cursor on Launch
- **Measure**: `CursorManager.shared.hide()` called in
  `MeasureWindow.showInitialState()`. Cursor is hidden immediately; the
  launch animation draws around it until the crosshair comes in.
- **Alignment Guides**: `CursorManager.shared.showResize(cursor)` called in
  `AlignmentGuidesWindow.showInitialState()`. Resize cursor visible immediately.

Both use `OverlayWindow`'s `cursorUpdate(with:)` override to maintain cursor
state against system resets.

### Crosshair Reveal (CrosshairView)
`reveal(over:)` grows the arms and their end marks out of the center and fades the pill in (0.15s).
The launch animation calls it; with Reduce Motion it runs at once. A mouse move on the way completes
the arms.

### Edge Glide (CrosshairView)
Arrow-key skips slide the arm and its end mark to the new edge over `edgeGlide` (0.12s easeOut);
the numbers change at once. A mouse move stops it instantly.

### Selection Snap (SelectionOverlay)
When a drag-to-select snaps to a detected edge, the selection boundary
animates to the snapped position.

### Selection Shake (SelectionOverlay)
When the snap finds no object inside the drag, a shake animation provides
feedback before the selection is dismissed. A drag under 4x4pt is dropped without one.

### Placing and Removing a Guide (GuideLine)
A placed guide grows out of the click to both edges (`drawOut`, `guideDraw` 0.32s easeOut). The
preview line underneath is hidden until the cursor moves on: it would hide the growth, and two dynamic
lines cancel out. A removed guide opens at the click and its halves run off the screen (`part`,
`guidePart` 0.22s easeIn). A pan or zoom ends a running draw-out at once.

### Color Ring (ColorRingIndicator)
Five segments around the cursor that turn like the loupe's bezel: the current color is always where the
guide crosses the ring (up for a vertical guide, right for a horizontal one, the other end near a screen
edge), thicker, so segment and guide read as one stroke. The first Space fans the segments out of the
guide (0.32s), each further one turns the ring one click with a slight overshoot (0.26s), Tab turns it
with the guide. It follows the cursor and folds back into the guide after 1.1s (0.2s); then `onHidden`
brings the position pill back.
- The dynamic segment is the guide's own white line under the same difference blend, so it's black or white
  by what's behind it. It has its own turned layer with the filter: a turned layer is composited as a group,
  so a filter inside it only sees the group
- Where the guide crosses the dynamic segment both invert and would cancel out: a dash pattern leaves the
  guide's 1pt open, with `lineDashPhase` keeping it centered while the segment grows
- With Reduce Motion it only fades

### Zoom Transform (OverlayWindow)
`contentLayer.transform` animates over `DesignTokens.Animation.zoom` (0.25s
easeOut) on each Z press. `isAnimatingZoom` blocks `updateZoomPan` for the
duration so mouse movement can't fight the animation. Pan updates during
normal movement are instant (`CATransaction.instant`).

### Zoom Level Flash (HintBarContent)
The Z keycap cross-fades between "Z" and the level text ("x2"/"x4"/"x1") over
0.2s easeOut: outgoing glyph scales to 0.6 with a 4pt blur while the incoming
level text fades in. Driven by the `zoomFlashText` published property, cleared
on a timer.

### Peek Pan (MeasureWindow)
Three phases when an arrow-key skip targets an edge outside the zoomed
viewport: pan-out (`peekPan` 0.2s) → hold (`peekHold` 0.6s) → return
(`peekReturn` 0.2s). The crosshair layer receives an inverse translation so it
travels with the content. Return phase runs from a cancellable
`DispatchWorkItem`; `isPeekAnimating` guards pan updates.

### Launch Animations (Launch/)
Every tool opens with its own, on the cursor's screen only: a small drawing around the cursor that puts
together the tool's own instrument and then hands over to it. They share `DesignTokens.Animation.launch`
(0.9s), thin white lines under a difference blend, and tiny labels with real numbers, so they read as one
family. Tuned in a browser prototype; the values live in each file's `Look`.
- **Barrel** (Measure): one tick grows and unrolls into a scale on each axis, as if engraved around the
  loupe's barrel (positions go by `sin` of the angle, so ticks bunch up at the ends). It rolls four ticks to
  rest, then its ends slide onto the detected edges while the crosshair's arms grow to meet them. The
  labels are the distances to the edges
- **Snap** (Alignment Guides): the guide cut into pieces, short near the cursor and longer further out.
  They appear from the cursor outward, each growing away from it, scattered to both sides, then snap in
  (also outward) and become the line. The five furthest near the cursor say how far off they are, counting
  down. Random every time. In the guide's color, or inverted for dynamic
- A **color picker** is planned: Bezel, from the same prototype, is meant for it (a tick ring that turns,
  counts 0 to 360° and closes around the pixel)
- `LaunchAnimation` runs them: a subclass adds layers in `build()`, says in `reveal` when the tool's live
  drawing comes in and in `end` when it's over. `onReveal` and `onFinish` hand over. The tool hides its
  drawing with `hideForDrag()` / `holdForLaunch()` first
- Every curve is baked into 60fps keyframes on the layers, played by the render server: about 2ms to
  build, 120Hz on a ProMotion display, nothing on the main thread per frame except following the mouse.
  Layers hold their final values, so nothing jumps when the animation is removed
- Moving up to 24pt (a hand settling after a shortcut) keeps it playing and it follows the cursor; a
  bigger move, a click or a key finishes it at once. Esc and exit remove it without handing over
- Skipped with Reduce Motion. Other screens show nothing

### Fade-In Pattern
Standard pattern used across the codebase:
```swift
setOpacity(0, animated: false)  // instant transparent
setOpacity(1, animated: true)   // fade in
```

---

## 14. Multi-Monitor Coordination

### Window Lifecycle
Managed by `OverlayCoordinator.run()`:
1. Capture ALL screens before creating ANY windows
2. Create one window per screen via subclass `createWindow()` factory
3. Hint bar only on cursor's launch screen
4. `orderFrontRegardless()` all windows, then `makeKey()` cursor screen

### Activation
- `OverlayWindow.mouseEntered` → `handleActivation()` → typed `onActivate` callback
- `OverlayCoordinator` base tracks `activeWindow`
- `deactivate()` old window → `activate()` new window
- `firstMoveAlreadyReceived` passed to new window on activation

### Global State Sync (Alignment Guides)
- `currentStyle` and `currentDirection` live in `AlignmentGuides` coordinator subclass
- Session start: `resetCommandState()` sets them to `startingStyle`/`startingDirection`
  (dynamic/vertical unless set by `run(hideHintBar:style:direction:)`; unknown names fall back).
  `createWindow` passes them to `AlignmentGuidesWindow.create(for:screenshot:hideHintBar:style:direction:)`,
  which applies them to its `GuideLineManager` before `showInitialState()`. The cursor window never
  gets `activate()`, so activation alone can't set its starting state
- On spacebar/tab: active window performs action, coordinator reads back state
- On activation: new window receives current style/direction via `activate()`
- The window's `cursorDirection` reads `guideLineManager.direction` (no mirrored copy)
- `styleName`/`directionName` (public) expose them as raw values (`GuideLineStyle`: dynamic, red,
  green, orange, blue; `Direction`: vertical, horizontal); after a session, what it ended with

### Cursor Position Initialization
`OverlayWindow.initCursorPosition()` initializes `lastCursorPosition` from
`NSEvent.mouseLocation - screenBounds.origin` to avoid (0,0) artifacts.
Called by subclasses in `showInitialState()` and `activate()`.

---

## 15. CursorManager

Centralized state machine (`CursorManager.swift`) with 5 states:

```
Measure:  idle ─hide()─▶ hidden ◀─transitionBack()─ pointingHand / crosshairDrag
Guides: idle ─showResize()─▶ resize ◀─transitionBack()─ pointingHand
```

- **idle**: default, no cursor modifications active
- **hidden**: Measure mode — cursor hidden, CAShapeLayer crosshair renders
- **resize**: Guides mode — resize cursor (left-right or up-down)
- **pointingHand**: hovering a selection/guide line
- **crosshairDrag**: during drag-to-select (Measure only)

Uses `NSCursor.set()` (not push/pop) because borderless overlay windows
override pushed cursors. `OverlayWindow.cursorUpdate(with:)` calls
`CursorManager.applyCursor()` to re-apply on every system callback.

Key methods:
- `hide()` — Measure launch (sets base state to .hidden)
- `showResize(_:)` — Guides launch (sets base state to .resize)
- `updateResize(_:)` — swap resize cursor direction (Tab toggle)
- `transitionToPointingHand()` — hover (from .hidden or .resize)
- `transitionToCrosshairDrag()` — drag start (from .hidden)
- `transitionBack()` — return to base state (.hidden or .resize)
- `applyCursor()` — re-apply current cursor (called by cursorUpdate)
- `restore()` — unconditional cleanup for exit (unhide all, arrow cursor)

SIGTERM handler in `OverlayCoordinator` base calls `CursorManager.shared.restore()`.

---

## 16. Launching Overlays (AppDelegate → GraticuleCore)

```swift
// Menu bar and hotkey callbacks both call these; preferences are read at invocation time.
// Without Screen Recording they show the onboarding window's Screen Recording page instead
private func launchMeasure() {
    guard canRecordScreen() else { return }
    hotkeyController.sessionStarted(command: .measure)
    let prefs = AppPreferences.shared
    MeasureCoordinator.shared.run(hideHintBar: !prefs.showHintBar, corrections: prefs.corrections)
}

private func launchAlignmentGuides() {
    guard canRecordScreen() else { return }
    hotkeyController.sessionStarted(command: .alignmentGuides)
    let prefs = AppPreferences.shared
    let remembers = prefs.remembersGuideStyle
    AlignmentGuidesCoordinator.shared.run(
        hideHintBar: !prefs.showHintBar,
        style: remembers ? prefs.guideStyle : "dynamic",
        direction: remembers ? prefs.guideDirection : "vertical"
    )
}
```

---

## 17. App Architecture

### Session Lifecycle
`OverlayCoordinator.run()` sets a session up and returns; the app's event loop runs it, and
`handleExit()` ends it without quitting the app.

Session guards prevent overlapping invocations:
- `isSessionActive` — per-coordinator instance guard
- `OverlayCoordinator.anySessionActive` — cross-coordinator static guard
- `CursorManager.shared.restore()` runs at the start of every new session

`onSessionEnd` callback fires in `handleExit()` (covers ESC, inactivity timer, SIGTERM) and from
`abortStartup()` (permission abort, no screens, nothing captured). The Guides handler also saves
`styleName`/`directionName` into `guideStyle`/`guideDirection`, whether or not Remember is on.

### Menu Bar (MenuBarController)
- `NSStatusItem` with the `MenuBarIcon` asset as a template image (adapts to dark/light)
- Dropdown: Measure, Alignment Guides, separator, Settings..., Check for Updates..., separator, Quit.
  In builds that can't update themselves the update item reads "Check GitHub for Updates…" and
  opens GitHub Releases
- `setActive(true/false)` re-applies the same icon (there is no active variant)
- `anySessionActive` guard before `setActive(true)` prevents stuck icon
- Menu items have no images: macOS 27 hides them unless `preferredImageVisibility = .visible`
  (macOS 27 SDK only), and Measure's symbol (`guidepoint.vertical.numbers`) didn't exist before
  macOS 26. Check new SF Symbols against macOS 14 in
  `/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist`
- AppKit adds a gear to any item titled "Settings…" (or "Preferences…") by itself, whatever the SDK,
  and it shifts that title out of line. Setting `image = nil` doesn't help (AppKit assigns it later)
  and an empty image keeps the indent. `MenuBarController` sets `preferredImageVisibility` to
  hidden (2) by name with KVC, guarded by `responds(to:)`, so the Xcode 26 release build compiles it
  and macOS 27 hides the gear. macOS 26 has no such property
- Decoupled from coordinators via callbacks (`onMeasure`, `onAlignmentGuides`, etc.)
- `NSMenuDelegate`: `menuNeedsUpdate` refreshes shortcut display, `menuWillOpen`/`menuDidClose`
  disable/enable global hotkeys during menu tracking

### Icons
- The app icon is a loupe rendered in Blender (sources outside the repo, in `~/Pictures/Graticule
  Icon`). **Blueprint** marks the 0.x beta, in light and dark; **Ceramic** (light) and **Graphite**
  (dark) take over at 1.0. A Dock and Finder icon that follows dark mode needs an Icon Composer file
  and macOS 26+
- Three renders per variant, with less detail as it shrinks: large from 128px up, small at 32 and
  64px, tiny at 16px. `scripts/make-app-icon.swift <large> <small> <tiny>
  App/Resources/Assets.xcassets` cuts them to the macOS tile, adds the shadow and writes
  `AppIcon.appiconset`, `GraticuleIcon` and `GraticuleIconSmall`. macOS 26+ takes the tile as a native
  icon (no gray plate around it)
- `MenuBarIcon` is a hand-written SVG template: ring, one-piece ruled bar, hairline. It's 21pt, an odd
  size, so the centered 1pt hairline falls on whole pixels at 1x. A bar split by the hairline reads as
  a face

### Settings (SettingsView + SettingsComponents + SettingsWindowController)
- Classic preferences toolbar tabs: General (`gearshape`), Measure (`ruler`), Alignment
  (`rectangle.split.3x1`). `SettingsTabViewController` (`NSTabViewController`,
  `tabStyle = .toolbar`) in a `[.titled, .closable]` window with `toolbarStyle = .preference`,
  a title row showing the selected tab's name (each hosting controller's `title`, passed on by the
  tab controller) with the close button beside it, and the miniaturize/zoom buttons hidden
- Each tab is an `NSHostingController` around a `SettingsPane`: `.grouped` Form, 480pt wide, at its
  ideal height (`fixedSize` vertical, scrolling disabled), pinned to the top while the window resizes
- The window follows the selected tab: `fitWindowToSelectedTab` sizes it to the pane's `fittingSize`
  (rounded up), keeps the top edge and animates with `setFrame(_:display:animate:)` (instant with
  Reduce Motion or before the window is visible). It runs on the next turn after a tab switch and when
  a pane's height changes (`onGeometryChange` → `settingsPaneDidResize` environment closure).
  The hosting controllers use `sizingOptions = .standardBounds`: `fittingSize` needs the intrinsic
  size (`[]` makes it zero), and `.preferredContentSize` breaks the animation (section 18)
- Every tab opens with a `PaneHeader` card: a 32pt icon, title, a line or two about it, and an
  optional trailing control. The icons are image sets in `Assets.xcassets`, 256px, drawn with
  `AssetIcon` (Settings and onboarding), never a resized `Image` (section 18). The tools' icons
  are drawn (`CommandGlyph`: the loupe's ring on a blueprint tile). The app's is `GraticuleIconSmall` up to about
  40pt and `GraticuleIcon` above, not `NSApp.applicationIconImage`: that one carries the tile's
  margin and shadow
- General: header (name with a Beta badge for 0.x versions, "Version X (build)", Check for
  Updates…), Launch at Login, Show Hint Bar, auto-update toggle, footer (copyright, View on GitHub)
- Measure: header, Keyboard Shortcut row (recorder, footer on toggle-off / cross-switch), Measurements
  (Count 1px Borders menu: Smart / Always / Never, with a short per-mode explanation; the footer says the green tick
  `CrosshairView` draws marks an edge whose border was counted, with "green" in that color)
- Alignment: header, Keyboard Shortcut row (same), Guides (Remember Color and Direction →
  `remembersGuideStyle`)
- Builds that can't update themselves (`AppBuild.canAutoUpdate` false: no Team ID, i.e. the
  unsigned beta) disable Check for Updates and the auto-update toggle, and the toggles' footer links
  to GitHub Releases
- Every row uses `SettingLabel`: title and a one-line explanation, no icon.
  Count 1px Borders' explanation follows the selected mode. `ShortcutRow(command:)` wraps
  `ShortcutRecorder`, which rejects the other command's shortcut (read from KeyboardShortcuts, so it
  works across the Measure and Alignment tabs and in onboarding); the row replaces its explanation
  with an orange warning
- `AppPreferences` is `@Observable` singleton with computed properties over `UserDefaults`
- Preferences read in `AppDelegate.launchMeasure()` / `launchAlignmentGuides()` (at invocation
  time, not capture time), shared by the menu bar and hotkey callbacks
- Remember Color and Direction: on → `launchAlignmentGuides()` passes `guideStyle`/`guideDirection`
  to `run(hideHintBar:style:direction:)`; off → "dynamic"/"vertical". The last-used values are saved
  on every session end, so turning it on resumes them. The 3-argument `run` also sets the current
  style/direction right away (when no session is active): an aborted startup (no permission) fires
  `onSessionEnd` before `resetCommandState()` and must save the starting values, not the type
  defaults. With Remember off those starting values are dynamic/vertical, so an aborted launch
  overwrites the last-used ones
- Launch at Login: `SMAppService.mainApp.register()`/`.unregister()`; General re-reads the status in
  `.onAppear` (tab switches) and when the window becomes key (`controlActiveState`, reopening)
- Sparkle: `SPUStandardUpdaterController(startingUpdater: AppBuild.canAutoUpdate)` created in
  `applicationDidFinishLaunching`, auto-check toggle, Check for Updates button. Only a
  Developer ID release (Team ID present) starts it: ad-hoc builds would fail Sparkle's signature
  check and have no appcast. Ship the Sparkle key together with the Developer ID secrets
- Version: `Info.plist` reads `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)`. Releases set
  the version from the tag; local and CI test builds show `project.yml`'s `MARKETING_VERSION`, the
  next release. CI sets the build number from `git rev-list --count HEAD`
- SettingsWindowController: 3-branch reuse (visible → bring to front, hidden → re-center + show, nil → create new)

### Onboarding (OnboardingWindowController + OnboardingView + OnboardingArtwork)
- Shown at launch while `hasCompletedOnboarding` is false (see the preferences table for nil). The menu bar, hotkeys and Sparkle start as usual
  alongside it (no limited mode): an overlay launched without Screen Recording shows its page instead
- 480×548 window, `[.titled, .closable, .fullSizeContentView]`, transparent title bar, hidden title,
  close button only, movable by its background. The hosting controller has `sizingOptions = []` and
  the window sets its content size: the default options add the title bar to the SwiftUI frame
- Pages (`OnboardingModel.Page`), each: artwork in a 480×264 area on the loupe's polar grid, title, message,
  controls, then page dots and one primary button (Return):
  1. **Welcome** — the app icon measured and lined up with the tools' own launch animations: Barrel
     unrolls under it and beside it and slides onto its edges, leaving dimension lines and the "96 × 96"
     pill, then Snap turns scattered lines into a blue guide along its left side and an orange one along
     its bottom. The motion comes from the overlay (`BarrelScale`, `SnapLine`), a little slower. ~4s.
     Below the text, Measure and Alignment Guides stacked, each a 40pt icon, name and one line
  2. **Screen Recording** — a mock System Settings list whose Graticule switch follows the real
     permission, with a pointer nudging toward it. Open System Settings calls
     `CGRequestScreenCaptureAccess()`, which prompts and adds the app to the list only while it isn't
     in it (first time, or after its entry was removed); if no prompt takes the focus within 0.6s
     (`NSApp.isActive`), it opens the Screen Recording pane. After asking: "Switched it on? Quit &
     Reopen" (relaunch), plus, in builds that can't update themselves, "remove it with −, then click
     Open System Settings again" for a stale entry. Granted: green tick, Continue
  3. **Shortcuts** — the top of a screen with Graticule's menu open, showing the shortcuts as
     they're recorded (the changed row lights up for 1.2s). Two `ShortcutRecorder` rows. Done
- Pages a fresh start skips: Screen Recording, if it was already allowed before ever asking. Resume:
  if it was asked (the app was reopened for the permission to apply), start on that page
- `.permission` mode (`show(.permission)`): the Screen Recording page alone, no dots, Done once granted.
  If onboarding is open, `show(.permission)` brings it front and leaves the welcome page for it
- Permission is polled every second (0.5s tolerance) while the window is open, which also covers
  coming back from System Settings; turning on sends a green ripple along the grid from the switch.
  The welcome page opens with a blue one
- `Graticule` is the polar grid, centered on what the page is about (the icon, the switch, the status
  item) and gliding there between pages. A ripple strokes the same grid in a color through a moving
  radial mask, and goes away when it ends. Reduce Motion skips ripples, the welcome sequence and the
  pointer's nudge, and makes page changes cross-fades
- The Screen Recording pointer is the system arrow (`NSCursor.arrow.image`, placed by its hot spot);
  it leaves the view tree once the permission is on, which ends its `repeatForever` nudge
- Page change: the old page fades out in 0.12s, the new one springs in 0.1s later (no overlapping text)
- Relaunch: `/bin/sh` waits for this PID to exit, then `open`s the bundle, so two instances never
  run side by side; then `NSApp.terminate`
- Closing: counts as done once Screen Recording is on (shortcuts are optional, Settings has them);
  closing without it shows onboarding again next launch. Window and model are released on the next
  turn (the close can come from a button inside the window)

### Global Hotkeys (HotkeyController)
- `KeyboardShortcuts` 3.1.0 (Carbon Event Manager — not CGEventTap). Its API is `@MainActor`
  (`HotkeyController.registerHandlers()` is marked so; `MenuBarController` uses `assumeIsolated`)
- `HotkeyNames`: `.measure` and `.alignmentGuides` (no defaults — user assigns), and `Command`: each
  command's title, icon, shortcut name and the other command. The menu bar, hotkeys, Settings and
  onboarding all read it, so the pair can't drift (a mismatched pair breaks the conflict check)
- Three dispatch paths:
  1. **Toggle-off**: same hotkey while overlay active → `handleExit()`
  2. **Cross-switch**: different hotkey → exit current, `DispatchQueue.main.async` relaunch
  3. **Normal launch**: no active overlay → launch directly
- Uses `onKeyUp` (not `onKeyDown`) to prevent key-repeat re-triggering
- `sessionStarted()`/`sessionEnded()` tracking — AppDelegate notifies on every overlay launch/end

### Distribution (CI/CD)
- Code-signed with Developer ID Application (Hardened Runtime, empty entitlements)
- Notarized via `notarytool submit --wait` (credentials passed inline) + `stapler staple` on the DMG
- The DMG background comes from `scripts/make-art.swift`: the distance between the two icons dimensioned
  (it is 300pt), a scale from the app to the folder. Finder writes the icons' names over it, so the
  ground under them stays light and empty. Run the script again after changing the app icon
- DMG built by `scripts/create-dmg.sh` (wraps `create-dmg`): stages only the `.app`, branded
  1200x864 background tagged 144 DPI, app icon + /Applications alias. Then it mounts the DMG and
  fails unless the app inside passes `codesign --verify --deep` (not `--strict`: it rejects the
  Finder info `--hide-extension` adds) with the CDHash the input app had before packaging. Both CI
  and release use it, with the same create-dmg (`scripts/install-create-dmg.sh`, pinned by commit),
  so a green CI run exercises the release DMG path
- Jobs that hold a secret run only code of fixed provenance, and each secret reaches only the steps
  that use it (step-level `env`; "is it set" checks read `secrets.X != ''`, never the value):
  whoever gets the Developer ID identity or the Sparkle key can ship code to every installed copy
- Three GitHub Actions workflows (`gh` steps authenticate via `GH_TOKEN: ${{ github.token }}`):
  - `ci.yml`: push to `main` / PR / manual → `xcodegen generate` with
    `git diff --exit-code` on the committed project and `Info.plist`, ad-hoc signed
    Release build with hardened runtime off and `-disableAutomaticPackageResolution` (checks
    `CFBundleVersion` is stamped, `codesign --verify`, `check-library-validation.sh`), test DMG
    uploaded as a 14-day artifact, then a launch smoke test of the app copied out of the DMG.
    Needs no secrets
  - `build-release.yml`: a `vX.Y.Z` tag (three numbers: milestone tags like `v1.2` don't
    match) → draft release. With all six Developer ID secrets: archive, sign, notarize, staple,
    `Graticule-X.Y.Z.dmg`. Without them: the ci.yml-style ad-hoc build (hardened runtime off),
    `Graticule-X.Y.Z-unsigned.dmg`, and install notes ahead of the change list.
    Both paths build with `-disableAutomaticPackageResolution` and check the bundle's version
    and build number, `codesign --verify` and library validation. The change list comes from
    GitHub's generate-notes API, starting at the previous `vX.Y.Z` tag, rewritten to "Title (#N)"
    (no author credits, no New Contributors; no compare link on a first release) and sorted:
    features, then fixes, then the rest, by the PR title's conventional-commit prefix (`feat`,
    `fix`), merge order within each group. No brew: it builds the committed Xcode project and
    fetches create-dmg by commit. The signing keychain is deleted right after export, so create-dmg
    and everything after it can't sign as the developer; the decoded .p12 is deleted on import
  - `update-appcast.yml`: release-publish → EdDSA sign whichever DMG the release has →
    appcast.xml → upload. Skips itself (with a notice) while `SPARKLE_PRIVATE_KEY` isn't set.
    Sparkle's tools come from the release archive of the framework's version (`SPARKLE_VERSION`),
    checked against `SPARKLE_SHA256` before extraction (`sign_update` is only ad-hoc signed, so
    the hash is the only check). Bump both with the framework. The signature is checked as 88
    characters of base64 before it goes into `$GITHUB_ENV`
- Unsigned test DMGs: macOS blocks them on first open — Privacy & Security → Open Anyway, or
  `xattr -dr com.apple.quarantine "/Applications/Graticule.app"`. Screen Recording must be
  re-granted per build (ad-hoc signature changes every build): the old entry in Privacy & Security
  → Screen Recording no longer matches, so remove it with − and add the app again with +
- GitHub Secrets, all optional: `DEVELOPER_ID_CERT_BASE64`, `DEVELOPER_ID_CERT_PASSWORD`,
  `KEYCHAIN_PASSWORD`, `APPLE_ID`, `NOTARY_PASSWORD`, `TEAM_ID` (signed releases) and
  `SPARKLE_PRIVATE_KEY` (appcast). None are set yet, so releases are unsigned and Check for
  Updates finds nothing
- Sparkle feed: `SUFeedURL` → GitHub releases latest download, `SUPublicEDKey` for EdDSA verification
- Cutting a release (0.x while in beta; the tag sets the release's version, `project.yml`'s
  `MARKETING_VERSION` is what local and CI test builds show):
  1. Merge to `main`, then `git tag v0.X.Y && git push origin v0.X.Y`
  2. `build-release.yml` creates a **draft** release with the DMG (notarized, or unsigned while
     the Developer ID secrets are missing) — download and check it
  3. Publish the draft. 0.x releases are titled "Graticule X.Y.Z Beta"; unsigned ones arrive
     marked pre-release (they can't update themselves anyway). Never mark a signed release
     pre-release: `releases/latest/download/appcast.xml` skips pre-releases, so the Sparkle feed
     would 404
  4. `update-appcast.yml` attaches `appcast.xml` to the published release
  5. Bump `MARKETING_VERSION` in `project.yml` to the next version and run `xcodegen generate`
     (the version `scripts/install-xcodegen.sh` pins, which CI uses), so test builds don't show the
     version just released
  - Failed run: delete the draft and the tag (`git push --delete origin v0.X.Y`), fix, re-tag

---

## 18. Learned Anti-Patterns

Bugs encountered and fixed — avoid re-introducing these:

- **Settling against the area left behind**: after a skipped edge, `ColorMap.walk` looks for
  where the pixels settle again. Compare each with the one before it, never with the old area's
  color: the new area always differs from it → the scan never settles → lines disappear.

- **Remove-state stuck after deletion**: After `removeLine()`, immediately
  call `resetRemoveMode()` and `updatePreview()` to correctly reset the
  preview state. Otherwise the preview line stays in "Remove" mode.

- **Cursor position (0,0) on non-cursor monitors**: Initialize
  `lastCursorPosition` in `activate()` using `NSEvent.mouseLocation`
  converted to window-local coords. Without this, UI elements appear at
  (0,0) until the first mouse move on that screen.

- **Closing overlay windows crashes the app**: `handleExit()` only hides them
  (`orderOut`). Closing them there, or later, drained an autorelease pool that still held them
  (SIGSEGV) or re-entered `handleExit()` through stale callbacks. They stay retained until the
  next session's `run()` parks them in `staleWindows`.

- **Launch at Login toggle desync**: `SMAppService.mainApp.status` must be
  re-read when `GeneralSettingsView` is shown again, not just in `init`. `.onAppear` alone isn't
  enough: reopening Settings reuses the window (`isReleasedWhenClosed = false`), so it doesn't
  fire again. Re-read when `controlActiveState` becomes `.key` too. Otherwise the toggle shows
  stale state when Settings is reopened after a change in System Settings.

- **Sparkle error on launch with placeholder keys**: Use
  `startingUpdater: false` until real EdDSA keys are configured. Sparkle
  validates `SUPublicEDKey` immediately on start — a placeholder causes
  a visible error dialog.

- **Lazy Sparkle controller never starts**: a `lazy var updaterController` is
  only created on first access (Settings / Check for Updates), so scheduled
  update checks never run. Create it in `applicationDidFinishLaunching`.

- **Hardcoded Info.plist versions**: XcodeGen writes `1.0` / `1` unless
  `project.yml` maps `CFBundleShortVersionString` / `CFBundleVersion` to
  `$(MARKETING_VERSION)` / `$(CURRENT_PROJECT_VERSION)`. Without that, CI's
  version overrides are ignored and Sparkle re-offers the same update forever.

- **KeyboardShortcuts onChange double-fire**: When rejecting a conflict
  via `setShortcut(nil)`, the `onChange` handler fires twice (once with the
  shortcut, once with nil). Guard the else-branch with `newShortcut != nil`
  to prevent the warning from being cleared on the second nil callback.

- **Menu bar shortcut symbols not updating**: `NSMenuItem.setShortcut(for:)`
  called once at init doesn't survive library observer changes. Use
  `NSMenuDelegate.menuNeedsUpdate` to re-apply shortcuts on every menu open.

- **Content layer anchorPoint default breaks zoom**: `setupContentLayer` must
  set `anchorPoint = (0, 0)`. `panOffsetForZoom` and `clampPanOffset` both
  assume origin-based scaling; the CALayer default `(0.5, 0.5)` scales from
  center, so the cursor anchor drifts and the pan clamp lets the viewport
  slide off the capture.

- **Storing overlay state in window space**: edges, selections, and guide lines
  must be stored in capture space. Window-space state silently desyncs from
  the pixels it describes the moment zoom or pan changes.

- **Screen-space thresholds compared against capture-space distances**: divide
  by the zoom scale first (`GuideLineManager` uses `5.0 / zoomState.level.rawValue`).
  Otherwise hover targets get 2x/4x harder to hit while zoomed.

- **Pan updates fighting an in-flight animation**: `updateZoomPan` must bail on
  `isAnimatingZoom` and `isPeekAnimating`. Without the guards a mouse move
  mid-animation snaps the content and the animation visibly stutters.

- **Building with an SDK older than macOS 26**: `HintBarView` / `HintBarContent` use
  `NSGlassEffectView`, `GlassEffectContainer` and `.glassEffect`. `#available(macOS 26.0, *)`
  only guards at runtime; compiling still needs the macOS 26 SDK (Xcode 26). CI and release
  jobs run on `macos-26` — the `macos-15` image defaults to Xcode 16.4 and fails with
  "cannot find 'NSGlassEffectView' in scope".

- **Ad-hoc signing with hardened runtime on**: dyld's library validation only loads
  frameworks signed with the app's own Team ID, and ad-hoc code has none ("not set" never
  matches, even ad-hoc to ad-hoc). The app then dies at launch: "Library not loaded:
  @rpath/Sparkle.framework … mapping process and mapped file (non-platform) have different
  Team IDs". The ad-hoc CI test build therefore sets `ENABLE_HARDENED_RUNTIME=NO`;
  `scripts/check-library-validation.sh` guards both workflows. The CI launch smoke test can't
  catch it: GitHub's macOS runners have SIP disabled, so library validation isn't enforced.

- **Converting the cursor with the previous frame's pan**: `OverlayWindow.mouseMoved`
  must call `updateZoomPan` BEFORE `handleMouseMoved`. Otherwise the subclass maps
  the cursor to capture space with the stale pan, and edges, guide previews, and
  hit-tests land (zoom − 1) × the last mouse delta off the cursor, staying wrong
  after the mouse stops. Cancel pan-blocking animations (peek) in
  `cancelPanAnimations`, not in `handleMouseMoved`, or the pan update bails.

- **Snapping the pan back after a zoomed drag**: the drag holds the view still, and
  `updateZoomPan` used to solve the 1:1 pan from the cursor alone, so the first move after
  releasing jumped the screen by (zoom − 1) × the drag (900px for a 300pt drag at 4x).
  Drags also never updated `lastCursorPosition`, so Z right after a drag zoomed around the
  point the drag began. Record drag positions (`trackCursorWithoutPanning`) and pan from
  the previous cursor and pan (`panOffsetForMove`), which eases back into step.

- **A click mapped with a peek's pan**: during a peek the crosshair moves with the content,
  away from the hidden cursor. `mouseDown` used the peeked pan, so a drag began the peek's
  distance from the crosshair, and the peek's return then panned the view mid-drag.
  `mouseDown` cancels the peek and applies the home pan first.

- **Letter shortcuts by keyCode**: keyCode 6 is Z only on QWERTY (W on AZERTY, Y on
  QWERTZ). Match letters by `charactersIgnoringModifiers`, falling back to the keyCode
  only for layouts without Latin letters.

- **Uncancellable completion timers**: a nested `asyncAfter` that clears
  `isPeekAnimating` / `isAnimatingZoom` can fire during a newer peek or zoom and clear
  its flag mid-animation (a stuck translated crosshair, a pan that fights the zoom).
  Guard such callbacks with a generation counter.

- **Measure without `initCursorPosition()`**: `lastCursorPosition` stays (0,0) until the
  first mouse move, so Z before moving zooms toward the bottom-left corner. Both
  `showInitialState()` and `activate()` must seed it.

- **`signal(SIGTERM, SIG_IGN)` left in place**: the session's SIGTERM dispatch source
  needs SIG_IGN, but an app that never restores `SIG_DFL` ignores `kill` forever
  after its first overlay session.

- **Showing overlays for failed captures**: a window with no screenshot is a black
  screen with the cursor hidden. Drop screens whose capture failed and abort the
  session when none succeeded.

- **Constant-value Core Animation in a fullscreen overlay (macOS 27)**: while an animation in the
  window's layer tree is attached but not changing, e.g. the middle of a `[0, 1, 1, 0]` keyframe or
  one with a future `beginTime`, the built-in ProMotion display shows no new frames from that
  window until the value changes again. The old Metal launch ripple's opacity keyframe did this:
  every drawable stayed held, `nextDrawable()` blocked the main thread ~300-700ms, and the whole
  overlay froze on every launch. Completed animations kept with `fillMode = .forwards` are fine, as are
  holds in other windows. Keep every overlay animation changing for its whole duration (drive
  holds with timers, as peek does). Only lone animations were tested: delayed starts that overlap
  a changing animation (`SelectionOverlay`'s
  delayed fade inside the shake group) are unverified.

- **Expecting `CAShapeLayer.path` to animate by itself**: it has no implicit animation, not even
  inside `CATransaction.animated`. The selection's snap jumped for that reason until 0.2.3. Use
  `CAShapeLayer.setPath(_:duration:)`, with the same elements in both paths.

- **Treating a solid color as one value**: a wide-gamut display's capture (a MacBook's built-in
  one) dithers whatever an AppKit view draws itself: each channel comes back a level low or high now
  and then, so two pixels of one flat color can be 2 levels apart. Layers with a background color,
  SwiftUI colors, image views and web views come back flat, as does everything on an sRGB display;
  WebKit dithers its own gradients on any display. With one reference color and tolerance 1 the scan
  found edges inside solid shapes (a solid 80 × 32 button read 6 × 3), in 0.2.3 too. Wherever the
  area isn't flat and clean, the scan follows the color's trend instead (section 6).

- **Converting the capture to sRGB**: `EdgeDetector.applyCapture` drew the capture into a device RGB
  context, which converts from the display's color space. That widened the ±1 dither to 4 levels for
  a saturated blue and 7 for a green, and cost about 80ms at launch with two screens (`run()` took
  115-128ms, 29-45ms without it). Compare the capture's own bytes.

- **Measuring every pixel against the cursor's pixel**: a fixed reference stops at a gradient or a
  shadow once it has drifted 2 levels: a 120 × 40 gradient button read 120 × 2, a 48 gap between two
  shadowed cards read 9, and a drag around a shadowed card snapped to the shadow. An edge is a break
  in the color's trend, not a distance from where the scan began.

- **Calling whatever sits a point past an edge a border**: the old check compared the edge pixel
  with the one `scale` pixels on, so Always counted an anti-aliased end (a pill read 81 wide), a
  shadow (a 200 × 120 card read 202 × 120) and a hairline as a whole point (80 × 32 read 81 × 33).
  A border is a line of one color no wider than a point, with a real edge behind it that settles.

- **A snap that ignores Count 1px Borders**: the drag snap always took the outer box, so a field
  80 × 32 inside a 1px border read 80 × 32 hovered and 82 × 34 dragged under Smart. The snap applies
  the mode as a hover does (`ColorMap.snap`).

- **A lone threshold on the trend**: CoreGraphics doubles a gradient's step now and then (2.5 levels
  where its neighbors are 1.2 apart), and with dither on top one pixel lands just past 3.5 levels off
  the trend. A miss under 5.5 has to last a second pixel; real edges do.

- **Test dither added to rounded colors**: ±1 on top of 8-bit pixels puts a gradient's pixels 3
  levels apart at its rounding steps, more than any capture does, and fails tests for no reason.
  Dither the exact color: `Scene.image(scale:dither:)` draws at 16 bits first, then rounds with a
  level of triangular noise, which matches the display (a flat 204 comes back 203 or 205 one time in
  eight each).

- **Activating the window that's already active**: opening an overlay under the cursor also sends
  `mouseEntered`, and the coordinators ran `activate()` for it, which shows the crosshair or preview line.
  Harmless until a launch animation needed them hidden. `activateWindow` overrides return early when the
  window is already `activeWindow`.

- **CATransaction completion block set after the animations**: the block only waits for animations
  added after `setCompletionBlock`. The first launch wave added its keyframes in helpers before
  `begin()`/`setCompletionBlock`, so the block fired when the 0.12s fade-in ended and removed the
  wave 0.2s into its 1.5s run. Begin the transaction and set the block before adding anything.

- **Screen-sized bitmaps as layer contents at launch**: `CGContext.makeImage` images are copied
  to the render server at commit. Two Retina screens of dot bitmaps (~110MB) grew the first commit
  from ~5ms to ~85ms and delayed the overlay's first frame by 100-150ms. Repeat a small tile with
  `CAReplicatorLayer` instead.

- **A masked group whose mask grows**: the render server sizes a masked or filtered group's
  offscreen to the mask's bounding box and reallocates it as the mask grows. The wave's growing
  circle mask dropped 1-2 frames ~0.25s in (when the circle reached the screen edges) on two
  Retina screens. Zero-length subpaths at opposite screen corners make the path's bounding box
  screen-sized from frame 1 without filling anything (mid-wave drops 57% → 19% of sessions).

- **Fine detail in a CAGradientLayer**: the ramp is drawn in 256 steps over the gradient's full
  length, so a hard stop or a 1pt band smears over length/256 (15px at a 4000px radius). Use a
  `CAShapeLayer` (or a mask) for edges and thin lines; keep gradients for smooth falloffs.

- **Rounding the selection's size**: hover and drag-to-select measure in half points on Retina
  (device pixels / 2), and a size ending in .5 is common: a browser draws a text-sized 80.4px
  button as 161 device pixels. `CrosshairView` truncates (`Int(left + right)`), and
  `SelectionManager` rounded (`Int(round(width))`), so the same button read 80 on hover and 81
  dragged around. Both truncate; keep any new size pill the same.

- **Display-filter screenshots drop window shadows**: `SCContentFilter(display:…)` with
  `SCScreenshotManager.captureImage(contentFilter:configuration:)` leaves out window shadows and
  the menu bar's backdrop on macOS 26/27, although `ignoreShadowsDisplay` defaults to false, so the
  frozen overlay showed windows without shadows. `captureImage(in:)` (macOS 15.2+) matches
  `screencapture` pixel for pixel, still without the cursor, and is faster (~60ms vs ~170ms cold).
  Shadows are in the capture now. The scan passes through them (section 6): a drag around a window
  snaps to the window, not to its shadow.

- **Session starting state applied only in `activate()`**: `OverlayCoordinator.run()` calls
  `showInitialState()` on the cursor window and never `activateWindow` on it, so state synced only
  on activation leaves that window on the defaults while the other screens match. Pass it into the
  window factory (`AlignmentGuidesWindow.create(...style:direction:)`) before `showInitialState()`.

- **`sizingOptions = .preferredContentSize` on the Settings tabs' hosting controllers**: AppKit turns
  it into constraints that outrank the window's own size, so the window resizes instantly on a tab
  switch and an animated `setFrame` snaps to its end. Use `.standardBounds` (not `[]`, which makes
  `fittingSize` zero) and size the window from the pane's `fittingSize`
  (`SettingsTabViewController.fitWindowToSelectedTab`).

- **`titleVisibility = .hidden` on the Settings window**: with a `.preference` toolbar it drops the
  title row and centers the close button on the tabs (44pt down instead of 16pt). Keep the row: it
  shows the selected tab's name.

- **KeyboardShortcuts before 3.1.0 on macOS 26/27**: the recorder focuses ("Press Shortcut") but
  records nothing. Its key monitor token was held weakly and released at the end of the event-loop
  turn, before any key press (sindresorhus/KeyboardShortcuts#241). Affects the Settings recorders
  in 0.2.2 and earlier. Keep `project.yml` at `from: "3.1.0"` or later.

- **A missing workspace `Package.resolved`**: the app's pins live in
  `Graticule.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/`. Without that file Xcode resolves
  the newest Sparkle and KeyboardShortcuts, or adopts the local package's own pins file if it has
  one (`Core` has no dependencies, so no pins). `-disableAutomaticPackageResolution` in CI fails the
  build if it goes missing or stale. To update, resolve in Xcode (File → Packages → Update to Latest
  Package Versions) and commit it.

- **Unpinned tools in a job that holds a secret**: `brew install` (formula Ruby and the tools) and an
  unchecked `curl` of Sparkle's tools ran in the jobs holding the Developer ID identity and the
  Sparkle key, with every secret in the job-level `env`. Code run earlier in a job can backdoor its
  later steps (a shim on `PATH`, a rewritten script), so scoping secrets to steps isn't enough on its
  own: everything those jobs run is pinned by commit or SHA-256, or comes with the runner image.

- **An unpinned XcodeGen behind a "project is up to date" check**: versions write different projects
  (2.47 moved `LastUpgradeCheck` from 1430 to 1600), so `brew install xcodegen` in CI would fail
  unrelated pull requests the day a release comes out. CI and local runs use the version
  `scripts/install-xcodegen.sh` pins; to update it, change the version and hash there, regenerate
  the project and commit all three.

- **Two copies with the same bundle ID**: System Settings' Screen Recording "Quit & Reopen" reopens
  the app by bundle ID, and LaunchServices picks the highest version, e.g. an installed release over
  a DerivedData build. Test permission relaunches with the build installed in /Applications (or
  stamped with a higher version), and `lsregister -u` other copies.

- **Shrinking the 256px icons with a resized `Image`**: the GPU scales them without averaging, so at
  24-40pt (4-10x smaller) the icons' fine background grid breaks up into dots, worst at 1x;
  `.interpolation(.high)` doesn't change it. `AssetIcon` draws each icon once at its exact pixel size
  with Core Graphics' high-quality interpolation (as good as a box-filtered export), per display
  scale and light/dark, and caches it. No per-size exports needed.

- **Exporting small icon sizes with Core Graphics scaling**: drawing a 512px render into 14-26px with
  `.high` interpolation blurs it and shifts it by up to a pixel. `make-app-icon.swift` composes at
  1024px and averages whole blocks instead, which matches a proper export.

- **Previewing a Screen Recording flow from a shell**: an app binary started directly from a
  terminal (or an agent's shell) has that process as its TCC "responsible process", so it inherits
  the terminal's Screen Recording grant: `CGPreflightScreenCaptureAccess()` returns true and
  onboarding auto-completes. Launch previews through LaunchServices (`open -n --env K=V App.app`),
  under another bundle ID with `hasLaunchedBefore` preset so they don't touch the real app's
  defaults or register a login item.

- **Leading padding on Settings Form footers**: built against the macOS 26+ SDK, grouped Form
  footers already line up with the section header and the rows' titles, so extra padding pushes
  them in. SwiftUI picks Form metrics by the SDK the binary was built with: a SwiftPM-built preview
  binary is stamped SDK 14.0 and draws footers flush with the cards. Stamp the release SDK first
  (`vtool -set-build-version macos 14.0 26.5 -replace`, then re-sign ad hoc) before judging layout
  from such a binary.

---

## 19. Testing Checklist

### Measure
- [ ] Launches on the screen where cursor is (not always main)
- [ ] No visible focus steal (capture-before-window works)
- [ ] Screenshot is crisp (Retina)
- [ ] Window shadows and the menu bar look the same in the overlay as on screen (macOS 15.2+)
- [ ] Crosshair visible on both light and dark backgrounds
- [ ] Lines extend to edges or screen boundaries in all 4 directions
- [ ] Cross-foot marks only at detected edges
- [ ] W×H pill correct, flips at screen edges
- [ ] Arrow keys skip edges; shift+arrow reverses
- [ ] Past the last edge, more arrow presses do nothing, and one shift+arrow brings the last
  edge back
- [ ] Mouse move resets skip counts
- [ ] Arrow keys glide the arm to the new edge; moving the mouse mid-glide puts the crosshair right
- [ ] Drag-to-select snaps to edges (the outline visibly moves), minimum 4x4px enforced
- [ ] Dragging around a bordered button shows the same W × H as hovering inside it (every mode)
- [ ] `swift test --package-path Core` passes
- [ ] Lines run through gradients and soft shadows and stop at the hard edge behind: a gradient
  button reads its full size, the gap between two shadowed cards reads card to card
- [ ] A solid shape in a native (AppKit-drawn) window reads its full size on a MacBook's own display
- [ ] Always: no green tick on a pill's rounded end or on a shadow; a hairline border adds half a point
- [ ] Dragging around a shadowed card or a window snaps to it, not to its shadow
- [ ] Hover selection shows pointing hand, click removes
- [ ] Count 1px Borders preference works: Smart / Always / Never (values smart, include, none)
- [ ] Z cycles 1x → 2x → 4x → 1x; pixel under cursor stays put
- [ ] Z pressed before moving the mouse zooms around the cursor (not the bottom-left corner)
- [ ] Z works by letter on AZERTY/QWERTZ layouts; holding Z does not keep cycling
- [ ] Z during a peek, or a second arrow press during a peek, leaves no offset content or crosshair
- [ ] Zoomed pixels are crisp (nearest-neighbor, not blurred)
- [ ] W×H measurements stay correct at 2x and 4x
- [ ] Drag-to-select and hover-to-remove work while zoomed
- [ ] Arrow-key skip to an off-viewport edge peek-pans, holds, returns; the skip that runs
  the line to the screen edge peeks at the screen edge
- [ ] Mouse move during a peek cancels it cleanly
- [ ] Zoomed drag: the view holds still while dragging, and the first move after release
  doesn't jump the screen; moving to a screen edge still reaches the screenshot's edge
- [ ] Z right after a zoomed drag zooms around the cursor, not where the drag began
- [ ] Dragging during a peek starts the selection at the crosshair, and nothing pans mid-drag
- [ ] ESC exits silently

### Alignment Guides
- [ ] Preview line follows cursor (vertical by default)
- [ ] Tab toggles vertical ↔ horizontal
- [ ] Click places guide line with position pill
- [ ] Spacebar cycles through 5 color presets
- [ ] Color ring fans out of the guide, the current color on the guide; Space turns it one click, Tab turns
  it with the guide; it folds away and the position pill comes back. The dynamic segment is black on light
  and white on dark, both across an edge, and the guide shows through it without a gap
- [ ] Hover placed line: red+dashed, "Remove" pill, pointing hand cursor
- [ ] A click grows the guide out of the cursor (dynamic color included: no blink); clicking a hovered
  guide opens it at the click, both halves run off the screen
- [ ] Z zooms; placed lines stay pinned to the same pixels at 2x and 4x
- [ ] Hover threshold still feels like 5px while zoomed
- [ ] ESC exits silently

### Shared
- [ ] Multi-monitor: windows on all screens, cursor activates correct one
- [ ] Zoom is per-screen; leaving a screen resets that window to 1x
- [ ] Hint bar Z keycap flashes the current level on each press
- [ ] With Show Hint Bar off, the fallback zoom pill appears instead
- [ ] Overlay UI (crosshair, pills, guide lines, hint bar) does not scale with zoom
- [ ] Hint bar expanded → collapsed after 3s
- [ ] Hint bar at bottom, shifts to top when cursor near bottom
- [ ] Hint bar clears MacBook notch when at top
- [ ] Show Hint Bar preference works (both commands), on by default
- [ ] CPU stays low (<5%) during mouse movement
- [ ] Measure: cursor hidden on launch, CAShapeLayer crosshair visible
- [ ] Guides: resize cursor visible on launch
- [ ] 10-minute inactivity auto-exit works
- [ ] SIGTERM restores cursor state cleanly
- [ ] `kill <pid>` quits the app during a session and between sessions
- [ ] Without Screen Recording permission, no black overlay appears: the onboarding window
  shows its Screen Recording page
- [ ] macOS 14/15: Alignment Guides collapsed hint bar shows Tab/Space keycaps, not arrows
- [ ] Measure opens on the real W × H under the cursor, without moving the mouse
- [ ] Pill animates smoothly when flipping sides near edges
- [ ] Hint bar slides (not jumps) when swapping top/bottom
- [ ] Measure opens with Barrel: the ends of the scale land on the crosshair's end marks; labels match
  the distances. Alignment Guides opens with Snap: no blink or jump when the pieces become the line
- [ ] Both show on light, dark and mid-tone backgrounds; Snap in every guide color, vertical and horizontal
- [ ] Moving a little keeps the launch playing around the cursor; a real move, click, arrow, Tab, Space
  or Z shows the live tool at once; a click mid-launch places exactly one guide
- [ ] Neither freezes the overlay on the built-in display (hint bar on and off)
- [ ] Skipped with Reduce Motion: crosshair and pill, or guide and pill, right away
- [ ] macOS 14/15: collapsed hint bar panels slide in from the expanded bar's edges

### Onboarding
- [ ] Fresh install (`defaults delete cv.haythem.graticule`, `tccutil reset ScreenCapture
  cv.haythem.graticule`): welcome window opens front and centered, blue ripple from the icon,
  guides and pills animate in; Return presses the primary button
- [ ] Open System Settings: first click shows the system prompt and adds Graticule to the list;
  later clicks open Screen Recording directly; "Switched it on? Quit & Reopen" appears after the first
- [ ] Stale entry (new beta build): remove it with −, click Open System Settings: the prompt appears
  again and Graticule is back in the list
- [ ] Turning it on: switch flips, green ripple, tick, Continue (or Quit & Reopen from macOS's prompt:
  the app comes back on the Screen Recording page, switch on)
- [ ] Quit & Reopen (ours or macOS's) relaunches once (one menu bar icon), back on the Screen
  Recording page with the switch on, then on to shortcuts
- [ ] Shortcuts page: no recorder focused on arrival; recording one shows it in the menu mock and lights
  its row; the other command's shortcut is rejected with an orange warning; Done closes, never reopens
- [ ] Closing early: without Screen Recording it returns next launch; with it, it doesn't
- [ ] Menu bar Measure without Screen Recording: onboarding open → jumps to its Screen Recording page;
  after onboarding → the Screen Recording page alone, Done once granted
- [ ] Existing install that can already record: no onboarding after updating
- [ ] Already allowed before ever asking: welcome → shortcuts (two dots)
- [ ] Dark mode: artwork, dark icon variants, menu mock; Reduce Motion: no ripples, cross-fades only

### App
- [ ] Menu bar icon appears on launch (no Dock icon, no Cmd+Tab entry)
- [ ] Clicking menu bar icon shows dropdown with Measure, Alignment Guides, Settings, Quit
- [ ] Clicking Measure/Guides in dropdown launches overlay
- [ ] Menu bar dropdown items show no icons (macOS 14 through 27), Settings… included, with every
  title aligned
- [ ] ESC exits overlay but app stays running (menu bar icon still visible)
- [ ] Second overlay session launches cleanly after ESC (no residual state)
- [ ] Settings window opens from menu bar, persists across multiple opens
- [ ] Settings shows General / Measure / Alignment toolbar tabs, selected tab tinted, the selected
  tab's name as the window title, and only the close button, at the top above the tabs
- [ ] Section footers line up with the section headers and the rows' titles
- [ ] Switching tabs resizes the window to the tab (animated, top edge fixed; instant with Reduce
  Motion), no tab clipped; opens at the right height with no jump
- [ ] Changing Show Hint Bar/corrections in Settings takes effect on next session; Show Hint Bar is on
  by default, and a Hide Hint Bar choice from an older version carries over (inverted)
- [ ] Remember Color and Direction off: every Guides session starts dynamic + vertical
- [ ] Remember on: Guides start with the last session's color and direction on every screen (preview
  line, resize cursor, position pill), also after quitting and relaunching the app
- [ ] Turning Remember on resumes the color and direction the last session ended with while it was off
- [ ] Launch at Login toggle syncs with System Settings Login Items
- [ ] Reopening Settings shows correct Launch at Login state
- [ ] Check for Updates menu item present and does not crash; in an unsigned build it reads
  "Check GitHub for Updates…" and opens GitHub Releases
- [ ] General shows a Beta badge for 0.x; in an unsigned build Check for Updates and the
  auto-update toggle are disabled and the toggles' footer links to GitHub Releases
- [ ] Each tab opens with its icon, name and description; the icon (the app's in General) switches to
  its dark variant in dark mode
- [ ] Count 1px Borders' explanation follows the selected mode; the footer's "green" matches the
  overlay's green tick
- [ ] Shortcut recorders in the Measure and Alignment tabs accept key combinations
- [ ] Assigned hotkey fires from any external app (Figma, Finder, etc.)
- [ ] Same hotkey while overlay active toggles it off
- [ ] Cross-command hotkey closes current overlay and opens the other
- [ ] Conflict detection shows orange warning when assigning duplicate shortcut (across the
  Measure and Alignment tabs)
- [ ] Menu bar dropdown shows assigned shortcut symbols next to command names
- [ ] `codesign --verify --deep --strict` passes on Release build
- [ ] DMG opens with app icon and /Applications alias (no extra plist/log files)
- [ ] DMG background fills the 600x432 window (not cropped to the top-left quarter), icons centered vertically
- [ ] Settings General shows the tagged version and build number, not 1.0 (1)
- [ ] Tag push triggers CI and produces signed, notarized DMG
