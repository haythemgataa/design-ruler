# Graticule — Build Blueprint

Complete guide for building and maintaining this macOS pixel inspector, a menu bar app.
Named Design Ruler until 0.2.3, when it was also a Raycast extension; git history has both.
It needs macOS 26 or later: its look is built on Liquid Glass.

---

## 1. What This Does

Two tools for macOS pixel inspection and alignment verification:

**Measure** — Fullscreen overlay (frozen screenshot), crosshair follows
cursor showing detected edges in 4 directions with live "W × H" dimensions.
Lines pass through text and icons to the edge of what they sit in (T makes them count).
Arrow keys skip past edges. Drag to select regions (snap-to-edges). ESC exits.

**Alignment Guides** — Fullscreen overlay, click to place guide lines
(vertical/horizontal). Tab toggles direction, spacebar cycles color (5
presets). Hover a line to see "Remove" state, click to delete. ESC exits.

Both commands support multi-monitor (one window per screen, cursor activates)
and zoom: a glass lens on the cursor that enlarges the pixels under it, up to 16x (scroll, pinch or Z).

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
      │   ├─ Lens.swift                 — the zoom lens: its look (LensLook), geometry (Lens) and easing (ZoomControl)
      │   ├─ ZoomState.swift            — what is left of the full-screen zoom: Alignment Guides still places lines through it, always at 1x
      │   ├─ CursorManager.swift        — state machine, 5 states, cursorUpdate pattern
      │   └─ PermissionChecker.swift    — screen recording check/request
      ├─ Measure/
      │   ├─ MeasureCoordinator.swift   — open class, OverlayCoordinator subclass; has each screen's text and icons found once the overlay is up
      │   ├─ MeasureWindow.swift        — OverlayWindow subclass, edge detection + drag, the fade over text and icons, T
      │   ├─ EdgeDetector.swift         — one screen's detector: skip state, Count 1px Borders, Lines Pass Through Text, snap
      │   ├─ ColorMap.swift             — the capture's bytes, the edge scan (flat / trend), 1px borders and whose they are, the mask of what lines pass through, drag snap
      │   ├─ Ink.swift                  — what sits on one ground in a capture: its smooth areas, the small marks on them (letters, icons), the mask and the rectangles to fade
      │   ├─ TextFinder.swift           — where the text is on a capture (Vision, in tiles), put together with its ink in the background; the warm-up for app launch
      │   ├─ DirectionalEdges.swift     — EdgeHit + DirectionalEdges models
      │   ├─ CrosshairView.swift        — 4 lines, cross-feet, W×H pill (a GlassPill)
      │   ├─ SelectionManager.swift     — drag lifecycle, edge snapping, hover tracking
      │   └─ SelectionOverlay.swift     — selection rendering, snap animation, shake
      ├─ AlignmentGuides/
      │   ├─ AlignmentGuidesCoordinator.swift — open class, OverlayCoordinator subclass
      │   ├─ AlignmentGuidesWindow.swift — OverlayWindow subclass, guide line management
      │   ├─ GuideLineManager.swift     — preview line, placed lines, hover detection
      │   ├─ GuideLine.swift            — line rendering, the preview's position pill (a GlassPill)
      │   ├─ GuideLineStyle.swift       — 5 color presets (dynamic, red, green, orange, blue)
      │   └─ ColorRingIndicator.swift — the 5 colors as a ring that turns around the cursor, auto-hide
      ├─ Launch/
      │   ├─ LaunchAnimation.swift      — base for a tool's launch animation: timeline, hand-over, shared drawing, easings
      │   ├─ BarrelLaunch.swift         — Measure: a scale unrolls and slides onto the edges
      │   └─ SnapLaunch.swift           — Alignment Guides: scattered lines snap into the guide
      └─ Rendering/
          ├─ GlassPill.swift            — every pill: Liquid Glass, one plate or two, split and morph
          ├─ PillRenderer.swift         — the pills' text and font
          ├─ HintBarView.swift          — glass hint bar, slide animation, expand/collapse
          ├─ HintBarContent.swift       — SwiftUI keycap layouts, HintBarTextStyle
          ├─ ZoomLens.swift             — the lens's layers: shadow, glass, mark groups
          ├─ LensRenderer.swift         — the lens's glass, drawn off screen by a Metal shader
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
- **macOS 26 and later only**: the deployment target is 26.0, in `project.yml` (which the built
  app's `LSMinimumSystemVersion` and the appcast follow) and in `Core/Package.swift` (`"26.0"` as a
  string: `.v26` needs tools version 6.2). No availability checks and no fallbacks for older systems.
  The one check for a newer system is `MenuBarController`'s, for macOS 27 (section 17).
- **Sessions inside a running app**: an overlay session starts and ends without touching the app's
  life. `run()` returns right away; ESC ends the session and the app stays in the menu bar.
- Shared base classes: `OverlayCoordinator` (lifecycle) and `OverlayWindow` (window setup).
  Each command subclasses both, providing only command-specific factory/hook overrides.
- Single class for edge detection (no ImageEdgeDetector wrapper).
- Text and icons are found after the overlay is up, in the background (`Ink`, `TextFinder`,
  section 6): the launch never waits for them, and a session works without (they then stop lines).
- EdgeHit is small: `distance` and `borderAbsorbed` (a 1px border is counted: the green tick).
  `DirectionalEdges.origin` is the corner of the cursor's pixel that every distance is measured from.
- Detection is tested without a screen: `swift test --package-path Core` (section 6).
- Multi-monitor: `OverlayCoordinator.run()` captures all screens before creating any windows.
- Zoom is a lens on the cursor (section 8). Nothing else scales or pans: a point of the window is
  always the same point of the capture.
- CursorManager: centralized state machine using `NSCursor.set()` + `cursorUpdate(with:)`.
- Global state (color, direction) lives in coordinator subclasses, synced via callbacks.
- Design tokens: all shared colors, radii, durations, blend mode in `DesignTokens.swift`.
- Pills: every one is a `GlassPill` (size, position, action, zoom), with its text from `PillRenderer`.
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
`HintBarView.setMode()` must be called BEFORE `configure()`. The mode decides how wide the bar
is, and `configure()` samples the screenshot behind that width to pick the light or dark glass.

---

## 4. Coordinate Systems — The #1 Source of Bugs

- **AppKit**: origin at BOTTOM-LEFT (y increases upward)
- **CG (CoreGraphics)**: origin at TOP-LEFT (y increases downward)

### Rules
- Mouse events from NSWindow → AppKit coords
- Screen captures (ScreenCaptureKit CGImages) → CG coords
- ColorMap pixel buffer → CG coords
- CrosshairView draws in AppKit coords
- DirectionalEdges.origin → CG coords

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

Measure starts looking for text and icons when `run()` has returned (`MeasureCoordinator.findText`): `run()`
takes the same 30 to 50 ms with it as without.

`ScreenCapture.captureScreens(_:)` captures every screen concurrently in a detached task, waiting
at most 5s for the whole batch. It captures each screen's rect with
`SCScreenshotManager.captureImage(in:)`, which matches `screencapture`: window shadows and the menu
bar's backdrop included, cursor left out. There is no warmup capture: it only doubled the work.
`captureScreenshot(rect:configuration:)` (new in macOS 26) returns the same bytes but takes about
35ms a screen where `captureImage(in:)` takes about 5ms once the process has captured before (the
first capture is 40-80ms either way, measured on macOS 27). Its use would be an HDR image.

The cursor screen gets the hint bar; other screens get `hideHintBar: true`.

---

## 6. Edge Detection Algorithm

`ColorMap` holds one screen's capture and scans it. `EdgeDetector` adds the cursor, the arrow-key
skips and Count 1px Borders. `swift test --package-path Core` covers all of it (see Tests below).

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
  its card) and the scan follows it to the larger change. Not if what follows the break is a line
  of one color on the way to more of the same: its pixels stay within 2 levels of the break, the
  break was more than 4 times what they moved, and the larger change goes the same way. That is a
  1px border whose color lies between the colors on its two sides, its second pixel a level off
  (the capture's dither, a rounded corner's anti-aliasing), and the edge is where it begins.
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
at 2x) counts as its own width.

**Whose border it is** decides whether it counts (Count 1px Borders, on by default). A border goes
around its box, so at its ends it turns toward the box:
- **It turns back around where the scan came from**: the border of the box being measured. Counted,
  so a bordered box reads its outer size, whatever the number.
- **It turns away**: a neighbor's border. Not counted, so a gap reads the gap.
- **It turns neither way, or both**: a divider, a grid line, a border two boxes share, a line whose
  ends are off the screen or under something. Not counted.

`ColorMap.side(ofBorderAt:)` follows the line both ways along its length to where it stops being
that line, and reads the turn there:
- A square corner: over the line's last pixels, its color carries on to one side for 3 pixels.
- A rounded corner: the line drifts toward its box, so of its two pixels the one away from the box
  loses the border's color first. A line one pixel wide (a border at 1x, a hairline) has no two
  pixels to compare: it is followed into the curve, a pixel over at most on each row, for as long
  as it stands out from the pixels around it.
- A turn weighs as much as the color it turns into differed from the border's, and one side has to
  weigh twice the other. A shadow that happens to have the border's color where the line ends
  weighs next to nothing.

A drag is around its object, so the object's border is its own and counts. After an arrow-key skip
the line ends in another box, whose far border is that box's own and counts. With the switch off
no border counts and none of this runs. It costs about 13 µs a mouse move.

A counted border gets the green tick (`EdgeHit.borderAbsorbed`).

**A border under a shadow.** A card with a 1px border and a shadow, the web's usual card, has no
settled color behind its border: the shadow starts at about the border's color and goes on fading,
as it does where a shadow alone leaves a card. Three things tell the two apart:
- **Exactly one color.** The line's pixels are a level apart at most for a point, and what follows
  isn't a shadow leaving smoothly: a channel turns back behind the line, or the fade starts at its
  steepest (a shadow steepens little by little). Such a line stands out at 3 levels, or at 2 when
  a channel turns back.
- **Three rows.** The capture's dither can fake that on one row of pixels, so the rows on both
  sides have to show the same line (`proven`).
- **Along the line.** Where nothing behind the line tells (it blends into the shadow), the scan
  follows it along the side of its box, up to 256 points, to where the shadow is lighter (near a
  corner) and gives it away. It goes on past whatever touches the line on the way, such as a
  divider inside the card. The reading is then the same anywhere inside the card.

Coming from outside, through the shadow, the trend breaks a pixel or two before the border, or
runs over it and breaks at the card. `borderReached` looks for the same kind of line just before
the card and puts the edge where it begins, so a gap reads card to card and a drag snaps to the
border box.

Limits: this takes two pixels a point and pixels the capture hasn't dithered. At 1x, or in what an
AppKit view draws itself on a wide-gamut display, a border against its own shadow may not count
(1 short per border) and a gap beside it can read a point or two off. A shadow with no blur
(`0 1px 0`) is a line, and counts as one.

### Text and Icons
A label is not an edge of the button it sits in, and neither is the icon beside it. Lines pass
through both and stop at the edge of what they sit in; with the cursor on a letter or an icon, the
reading is that box. `Ink` reads from the capture which pixels are ink, `TextFinder` says where
the text is, and the scan asks a mask. Lines Pass Through Text (on by default, T in the overlay)
switches it: off, text and icons stop a line like anything else.

**Ink** (`Ink`): what sits on one ground, read from the pixels.
- The capture is cut into its smooth areas: a pixel belongs with the one beside it or above it
  where they are within 2 levels on every channel. A flat fill, a gentle gradient and the
  capture's dither are each one area (the dither puts up to one neighbor in ten 2 levels off).
- A mark is whatever a single area surrounds completely: small areas that touch, corners included
  (a letter's strokes, its anti-aliasing, the counters inside it), with the same area on every
  side. What it is doesn't matter, only that its ground carries on all around it: a line that
  passes it is back where it was.
- A small mark is ink without being told: no larger than 22 points either way. A letter, an
  icon, a bullet, a checkbox. It has to stand out by 4 levels, and by more than its ground varies
  around it, and be a point's worth of pixels at least (4 at 2x: less is a photo's grain).
- Not ink, however small: a plain filled rectangle, rounded rectangle or circle 6 points or more
  across (a swatch, a dot, a knob: boxes to measure), and a cell of a grid (a point and a half
  out from a mark, its ground has to be a good share of what there is; around a cell there are
  the grid's lines and then other cells). A plain shape is one color inside, reaches the middle
  of all four sides of its box, has its corners cut alike, and holds nothing but that color and
  its blend into the ground: an outline around something else isn't one, so a checkbox is ink
  whether ticked or not.
- Larger letters take the text finder. In a box it found, the ground is the area most of the
  box is (30% of it at least), and whatever else starts in the box and ends within reach of it
  (0.3 of its height) is ink, at any size. The box only says where to look: Vision draws it a
  few pixels loose or tight, into the icon beside a label or out of the badge around one. What
  runs on past its reach isn't taken: the badge's edge, the card beyond.
- Marks in a row on one ground (a word, a line, a label and its icon) become one rectangle. One
  that holds nothing but its marks and their ground is passed whole, so a scan jumps a line of
  text at once, and fades as one where that ground is one color (within 3 levels, the fringe
  next to the ink left out). Otherwise each mark is taken by itself. The pixel of ground next to
  ink is its fringe and is passed with it.
- The mask is one bit a pixel (1 MB for a MacBook's screen), so its edges are exact; the
  rectangles to fade (`TextMask.areas`) are cut so that none overlap.
- Reading a MacBook's screen takes 50 to 90 ms and the mask 5 to 40 ms more, off the main thread.
  It holds 4 bytes a pixel while it works (31 MB), let go once the mask is handed over.

**Finding text** (`TextFinder`): Vision's `RecognizeTextRequest`, accurate, for its boxes only.
- It starts when the overlay is up. `Ink` reads each capture on a queue of its own while Vision
  reads its text, and each screen's window gets one mask of both (`MeasureWindow.setText`), then
  takes the reading under the cursor again. Until then text and icons stop lines. `handleExit`
  cancels the search, and a session number keeps a late result out of the next session's windows.
- The small marks go out alone, ahead of the whole mask, only if Vision is late (0.6 s) or not
  ready. Alone they leave out bold words whose letters touch, which would fade a moment after
  the rest.
- A capture is read in tiles of at most 2600 × 1700 pixels that overlap by 80, all at once: four
  for a MacBook's screen or a 5K one. Vision shrinks a larger image first and small text goes
  missing (a 5K screen read whole loses a fifth of it).
- Each tile is cut out of the capture and read on its own. With a region of interest the boxes
  come back relative to the region, in the new API too.
- `automaticallyDetectsLanguage` is what gets Arabic, Chinese, Japanese, Korean, Thai and Hindi
  boxed: by default only Latin, Cyrillic and Greek are. Vision has no Hebrew.
- The mask is there 0.35 to 0.4 s after the overlay is up on a MacBook's screen full of text (0.5 s
  in a process's first session). Vision holds about 180 MB while it works and lets it go within
  half a minute.
- **The models are prepared once per app** (a cache in `~/Library/Caches/<bundle ID>`, again after
  a macOS update): five of them, a minute and a half. A request made meanwhile doesn't return and
  holds its thread, so only one is ever made: `MeasureCoordinator.prepareTextFinding()` reads a
  small image with every kind of writing at app launch, and no session asks Vision anything until
  that is back. A session before then gets its small marks, about 0.1 s after the overlay is up.

**In the scan** (`walk(passingText:)`): an edge on a pixel of the mask isn't one. The scan carries
on from the first pixel past the ink with a fresh reading. A scan that starts on ink leaves it
first. With text counting, an arrow press skips a line of text at once, not a letter. A drag
never passes through ink: around a paragraph it snaps to the paragraph, around an icon to the icon.

Measured on a page of cards, buttons, a table and a form (light and dark): of 298 readings with
text in the way, 14 were right before and all 298 are now (288 from the small marks alone); the
366 with none are unchanged. On twelve real pages, 836 of the 870 runs of text the DOM lists are
passed (the rest show nothing, or are passed in part), and the icons with them.
A mouse move costs the same without ink, and about 6 µs more on a screen full of it.

Limits: letters larger than 22 points that Vision has no box for stop a line; so does anything on
no one ground, such as stripes or a photo. A small box that isn't a plain shape is passed like an
icon: a checkbox, a small avatar, a key cap. T makes all of it count.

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

Ink that lines pass through isn't an edge, so no press stops at it. Ink that counts is skipped
a block at a time: the next area starts past it. A line of text is one block, and so is a label with its icon.

### Drag Snap
`ColorMap.snap` scans inward from 7 points on each side of the dragged rect, with the same scan as
hovering: it passes a shadow and stops at the card or window that casts it. Each side takes its
outermost hit (at least 2 of the 7 must find an edge, or the snap fails and the selection shakes).
With Count 1px Borders on, the object's own 1px border is part of it, as it is for a hover inside,
so a drag around a box reads what hovering in it reads. Text and icons are objects to a drag, whatever
lines do: a drag around a paragraph snaps to it.

### Screen Boundary Handling
- Clamp cursor pixel coords: `min(max(px, 0), width - 1)`
- When no edge detected (nil), use screen boundary as endpoint
- Always draw all 4 crosshair lines (to edge or to screen boundary)
- Only draw cross-foot marks at detected edges, not screen boundaries
- Dimension pill: a line with no edge counts to the screen's edge from `edges.origin`, the same
  corner the edges are measured from: `edges.left?.distance ?? (edges.origin.x - screen.minX)`

### Where the Crosshair Is Drawn
Every distance is measured from the top-left corner of the pixel under the cursor (`edges.origin`),
not from the cursor, which can be anywhere on that pixel. `MeasureWindow.showCrosshair` maps that
corner to the window (through the zoom) and `CrosshairView.update` ends each arm at corner ± distance
× zoom, so the end marks sit exactly on their edges. While zoomed the crosshair itself sits on the
middle of that pixel and steps from pixel to pixel; at 1x it stays on the cursor.

### Tests
`swift test --package-path Core` (CI runs it). Add `-c release` for the same tests in seconds instead of two minutes. `Tests/GraticuleCoreTests/Support/Scenes.swift`
describes eight scenes (flat cards, borders, cards on a page of the opposite tone, gradients, shadows, bordered cards with shadows, text, marks) with the reading every hover and drag
should give with Count 1px Borders on and off. Each scene is read drawn in code at 2x and 1x, dithered in code, and from
two captures of a MacBook Pro's display (`Fixtures/`: the scene in a web view, and drawn by an AppKit
view, which that display's capture dithers), at a spread of cursor positions around each case.
- Changing a scene's boxes means retaking the captures: `Core/Tests/FixtureCapture/capture.sh`.
- `Reports/` holds three tests that only write a table when their environment variable is set:
  readings (`READINGS=file`), arrow-key sequences (`SKIPS=file`), speed (`SPEED=1`, use `-c release`).
- A new detection rule gets a case in `Scenes.swift` first.
- The text and marks scenes say where their text is (`Scene.textAreas`), and the scan's tests use
  that, never Vision: its boxes can change with the system. The marks scene has icons put together
  from small boxes, the things that look like icons and aren't (a swatch, a dot, a badge, a grid),
  and boxes as Vision draws them, into an icon and out of a badge (`Label.spare`). A reading
  through ink is exact; one that stops at it is only checked to fall short of the box, since
  where it stops is up to the letters (`Scene.accepts`). `TextTests` has ink that counts, what is
  ink and what isn't, arrow keys and drags.
- Every `Screenshot` in the tests reads its image's ink, as the app does once the overlay is up
  (`text: nil` for a capture nothing is known about yet). That takes half a second an image in a
  debug build, so the helper keeps the ink of the images it read last.
- `TextFinderTests` runs Vision on the text scene and on six other scripts. Skipped where `CI` is
  set. The first run on a Mac, or after a macOS update, takes a minute while the models are prepared.
- A scene or a case says what it needs from the image (`needs`: two pixels a point, undithered
  pixels) and is left out where the image doesn't have it. `raised` (borders under shadows) needs both,
  `contrast` (borders whose color lies between the card's and the page's) two pixels a point.
- Real pages differ from the scenes in ways that matter: the border-under-a-shadow rules came from
  reading twelve common shadow recipes (Tailwind, Bootstrap) in a web view against the sizes the
  DOM gives. Check a rule about borders or shadows that way too, on both a P3 and an sRGB display:
  their captures hold different numbers for the same colors.

---

## 7. Crosshair Color — Always Visible

Use white with the difference blend to invert against the background.
Dark backgrounds get bright lines, bright backgrounds get dark lines.

```swift
// In CrosshairView — line layers use:
lineLayer.compositingFilter = BlendMode.difference  // from DesignTokens.swift
```

The pills and the hint bar are Liquid Glass, not blended. The pills' is clear with a dark tint, so their
white text reads on any page.

The arms stop 5pt from the cursor, with a 1pt dot on it, so the pixel it points at stays visible.
The lines path always has the same elements (an edge inside the gap leaves an empty arm), because
arrow-key skips morph it.

Two difference-blended lines on top of each other invert twice and vanish. Whatever draws near the
crosshair or a guide has to stay off their lines or stand in for them (the launch animations, the
preview line hidden under a guide just placed). A group with one difference filter is composited
first, so lines crossing inside it don't cancel out.

A blended layer has to be a direct sublayer of a view's own layer. AppKit lets blends through those; a
plain `CALayer` is a group of its own, and what's inside it only blends with what's inside it: the
selections' outlines stayed white on white while they had a layer to themselves.

Red means "remove" (hovered selections and guides) and is one of the guide colors, so the overlay
uses no red accent, although the app icon has a red hairline.

---

## 8. Zoom

Zoom is a lens: a glass circle on the cursor that shows the screenshot enlarged around the pixel
under it. Nothing else on screen scales or pans, so a point of the window is always the same point
of the capture, at any zoom. Both tools get it from `OverlayWindow`.

### Input
- **Scroll** (a wheel or two fingers) and **pinch** zoom smoothly from 2x to 16x. The lens never stays
  between 1x and 2x: from 1x they open it straight to 2x, and scrolling out from 2x closes it, each
  after 0.15 doublings that way (`openingEffort`: 25 points scrolled, or one wheel notch), so a stray
  touch does neither. A new gesture starts that count over (`ZoomControl.startGesture`).
  `scrollWheel` adds 0.006 doublings per point scrolled (a wheel notch is a quarter doubling),
  `magnify` adds `log2(1 + magnification)`.
- **Z** steps to the next whole doubling (2x, 4x, 8x, 16x) and back to 1x after the highest. It is
  matched by the character it types (`charactersIgnoringModifiers == "z"`), not `keyCode` 6, so
  it follows AZERTY/QWERTZ; non-Latin layouts fall back to keyCode 6. Key repeats are ignored.
- `ZoomControl` (in `Lens.swift`) holds what was asked for as a level: log2 of the zoom.

### Easing
`OverlayWindow.zoom` starts a `CADisplayLink`. Each frame, `zoomFrame` moves the zoom on screen a
fixed share of the remaining *ratio* toward the one asked for (`ZoomControl.eased`, time constant
`LensLook.zoomTime / 4`), so 2x to 4x moves like 4x to 8x, and pauses the link once it lands.
Every frame redraws the glass, so the window keeps changing for as long as it runs (section 18).
Reduce Motion jumps straight there.

### The Lens (`Lens`)
A value for one frame: `zoom`, `focus` (the point it enlarges around: the middle of the pixel under
the cursor, or for a guide the pixel boundary it is on) and `middle` (where the lens's own middle is on
screen: a corner of that pixel).
- `shown(_:)` maps a window point to where it shows in the flat middle: `middle + (point − focus) × zoom`.
- `path(from:to:)` is a line of the window as it crosses the whole lens, and `reach(of:)` how far out
  the end of a crosshair arm shows. Everything a tool draws in the lens goes through these (see Lines
  in the Lens).
- The diameter opens to 440pt over the first doubling (eased) and grows 60pt with every further
  one: 500 at 4x, 560 at 8x, 620 at 16x.
- `flatRadius` is 75% of the radius: the flat middle, where pixels are exactly where they show.
- `LensLook` holds the look's numbers, as settled in a browser prototype. Settle changes there first.
- `aimLens(at:)` puts the lens on a spot of the screenshot on every mouse move, before the subclass
  handles the move; the lens is drawn after. The spot is `lensSpot(for:)`: the cursor's pixel, which
  Guides overrides to center the lens on its guide. Measure aims it again at the pixel its detector read
  (`edges.origin`), so the lens and the reading can't be a pixel apart.

### The Glass (`LensRenderer`)
A Metal shader, compiled from source at run time. Every point of the circle looks up one screenshot
pixel (nearest, never averaged, so nothing blurs). In the flat middle the lookup is exact. Toward
the edge the glass curves and the lookup bends back toward the middle (`bend`), red, green and blue
a little apart (`colorFringe`), with a highlight and a shade (`depth`) and a ring of ticks that
turns 45° per doubling, like a focus ring.
- The system's glass (`NSGlassEffectView`, regular or clear) can't be the lens: it blurs whatever
  is under it. It stays in the hint bar.
- It draws off screen into one of two `IOSurface`s, and the `glass` layer shows that surface (two,
  because a layer only notices new contents when the object changes). No `CAMetalLayer`: a
  drawable can be held back by the display and block the main thread.
- The surface is tagged with the screenshot's color space and the texture holds the screenshot's
  bytes as they are, so the enlarged pixels have the colors of the screen around them.
- The lens's middle is the middle of the surface, a pixel boundary: at a whole zoom every
  screenshot pixel covers whole pixels of the screen.
- The shader compiles when the first overlay opens (about 160ms, in the background). The
  screenshot goes to the GPU when the lens first opens on that screen and is let go when it closes
  for good (`releaseGlass`): most sessions never zoom, and it is a screen's worth of memory.
- Until the glass is ready, and on a Mac with no GPU to draw with, `ZoomLens` shows the same
  enlarged pixels in a plain masked layer.
- One draw takes about 0.3ms. `draw` waits for it, so the picture and the layers change together.

### Layers (`ZoomLens`)
`root` holds, bottom to top: the shadow, the plain fallback, the glass and two mark groups.
`OverlayWindow.addLens(to:)` puts it over every view added before; a tool moves what must stay readable
out from under it:
- **Measure**: over the crosshair, the selections and their sizes, under the crosshair's own size, which
  sits off the lens's lower right while it is open.
- **Alignment Guides**: over every guide and the preview's pill, which sits past the lens, along the line.

The zoom is told in the tool's pill, on a plate in front of W and H (or X, Y): three digits always, "2.00",
"16.0", so nothing changes width. `Lens.toldZoom` has it from the moment the lens opens until it starts to
close. While the pill is hidden (a drag, a hovered selection) or red ("Remove"), the zoom isn't told.

The mark groups (`marks`, blended by difference as one group, and `colors`, unblended) are clipped
to the lens and use the window's coordinates. Tools draw in them:
- Measure: the crosshair on the middle of the measured pixel with its arms on the enlarged edges
  (green end marks in `colors`), every selection's outline, and a grid of points.
- Guides: every guide and the preview line.

### Lines in the Lens (`LensLines`)
Every line runs from rim to rim and meets itself outside. In the flat middle it is exactly on the
enlarged picture. From there to the rim it comes back to its real place on screen, so a guide off the
middle bows out around it like a meridian on a globe.
- Lines don't follow the picture through the curved edge: the glass turns that around at 0.85 of the
  radius and shows it again, mirrored, and lines drawn that way curl up into loops (tried).
- `LensLines.place(shownAt:)` is the curve (a cubic from the flat middle to the rim), `shown` its inverse.
- An edge gets its end mark only where the lens shows it, in the flat middle (`Lens.reach`). In the curved
  edge a mark points at nothing. An arm to an edge that isn't shown runs to the rim, and the line outside
  carries on if the edge is out there. A selection's sides stop the same way (`Lens.shownPart`).
  With the lens open the lines outside start from its middle, not from the cursor (up to half a point
  off), so the two meet.
- Guides sit on pixel boundaries (`AlignmentGuidesWindow.capturePoint`), at 1x too, and the lens is
  centered on the preview's. Placed anywhere in a pixel, the line drew soft and was up to 4 points off
  the middle at 16x.
- A line on an axis would cancel out the tick at the rim (both invert what's under them): tools say
  where theirs run (`ZoomLens.arms`) and the shader leaves those ticks out.

The grid is one square per point, the unit sizes are shown in (two screenshot pixels on a Retina
display), on the screen's own point boundaries. It comes in between 4x and 8x and fades toward the
edge of the flat middle.

### Hooks and Reset
- `lensDidChange()` runs on every frame of a zoom change, before the lens is redrawn: subclasses
  redraw what they show in the lens, say where their lines run (`arms`), and move what it would cover.
- `trackCursor(to:)` keeps the lens on the cursor for events that aren't plain moves (Measure's
  clicks and drags: the lens follows a drag and shows its corner enlarged).
- `resetZoom()` closes the lens at once and lets go of the glass. `OverlayCoordinator` calls it on
  exit and when the cursor leaves for another screen: each window has its own lens.
- The hint bar's Z keycap flashes the zoom a Z press asked for (`flashZoom`).

### What the Lens Hides
On the cursor it covers a ring of the page that it doesn't show: at 4x, what lies between 47pt
(what the flat middle reaches) and 250pt (its radius) from the cursor. W × H still reads right.

### Left Over
Alignment Guides still passes a `ZoomState` through its line code, always 1x with no pan
(`ZoomState.swift`). It changes nothing and is to be removed with those parameters.

---

## 9. Rendering Performance Rules

### CAShapeLayer Updates (GPU-composited)
- No `draw()` override — only CALayer property updates on mouse move
- `CATransaction.instant { }` for instant updates (every mouse move)
- `CATransaction.animated(duration:) { }` for animated transitions
- `contentsScale = backingScaleFactor` on ALL layers for Retina sharpness
- Lines + feet in one `CATransaction.instant` block
- Pills are glass views, moved by their layer, never by their frame (`GlassPill.move`): at 70 moves a
  second a view's frame costs 10 to 15% of a CPU, its layer under 3%
- Compare the cost of a mouse move by instructions (`proc_pid_rusage`, `ri_instructions`), not CPU
  percent: work this light moves between fast and slow cores, and the same build read 1.2% and 5.9%
- Raw `CATransaction.begin()`/`commit()` only for blocks needing `setCompletionBlock`

### Wrapper Layer Pattern for Shadows
When `masksToBounds = true` is needed for clipping (e.g., rounded corners),
shadows cannot render on the same layer. Use a parent wrapper layer for the
shadow, with the clipped content layer as a sublayer.

### The Fade Over Text and Icons (MeasureWindow)
- One plain `CALayer` per rectangle of ink (a color, no contents), in a container between the
  screenshot and the crosshair view. A few hundred of them, built when the screen's mask arrives:
  nothing per mouse move, no bitmap the size of the screen
- The container has `allowsGroupOpacity = false`: its rectangles never overlap, so fading it
  (T) fades each by itself and needs no offscreen the size of the screen

### HintBarView (static, renders ONCE)
- Override `wantsUpdateLayer` → `true`
- Render into NSBitmapImageRep, set as `layer.contents`
- Guard: `if layer.contents != nil { return }`
- Set `wantsLayer = true` when creating the view

### Target: <5% CPU During Mouse Movement

---

## 10. Hint Bar Behavior

### Layout
- Liquid Glass with adaptive brightness sampling (dark/light mode aware)
- One SwiftUI view, `HintBarGlassRoot`, in an `NSHostingView`: its `GlassEffectContainer` morphs
  the expanded bar into the two collapsed ones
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
- Measure mode: arrow keys, Shift, Z, T ("Toggle text")
- Alignment Guides mode: Tab, Space, Z

### Critical Setup Order
`HintBarView.setMode()` MUST be called BEFORE `configure()`.
`OverlayWindow.setupHintBar()` enforces this order automatically.
The SwiftUI content follows `state.mode` by itself; what needs the order is `configure()`, which
measures the bar for the mode it has and samples the screenshot behind that width.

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
| corrections | String | unset | Read and written as `AppPreferences.countsBorders`: the Count 1px Borders switch (Measure tab, on by default). "none" is off, anything else on ("own" once the switch is used), so a choice from the Smart / Always / Never menu it replaced carries over: Never as off, the other two as on |
| passesThroughText | Bool | unset | Lines Pass Through Text (Measure tab): what a Measure session starts with. Unset means on. T in the overlay switches it for that session only |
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
- **Text and icons**: lines pass through them to the edge of what they sit in, and they show at
  half strength. They are found a few tenths of a second after launch: they fade, and where one
  was in the way the arms glide on to the box. With the cursor on a letter or an icon, the reading
  is that box. A plain swatch or dot is a box itself: it stays, and stops a line
- **T**: text and icons count again (they come back to full strength and lines stop at them), or
  pass again. For this session and every screen; a session starts with the Lines Pass Through Text setting
- **Arrow keys**: skip to next edge in that direction, stopping once the line reaches the
  screen edge. Text that counts is skipped a line or a label at a time
- **Shift+arrow**: un-skip (bring edge closer)
- **Mouse move**: resets all skip counts
- **Drag**: select region with snap-to-edges; the snap follows Count 1px Borders like a hover does.
  A drag under 4x4pt is dropped; one with no object inside shakes. The zoom lens follows the drag.
  Text and icons are objects to a drag: around a paragraph it snaps to the paragraph
- **Selection's size**: W and H in the middle of the selection, below it (above near the bottom of the
  screen) if there's no room inside
- **Hover selection**: pointing hand cursor, the two plates flow into a red "Clear", click to remove
- **Scroll, pinch or Z**: zoom, a lens on the cursor up to 16x. The crosshair shows again inside
  it, and the size sits beside it. Text isn't faded in the lens: it shows the screenshot's pixels
- **ESC**: exits silently, restores the cursor, closes the lens
- **Pill flip**: animates 0.15s easeOut when swapping sides near edges

### Alignment Guides
- **Launch**: captures all screens, fullscreen overlays, Snap plays and turns into the preview line.
  Starts dynamic + vertical; with Remember Color and Direction on it starts with
  the color and direction the last session ended with (preview, resize cursor, pill, every screen)
- **Tab**: toggle preview direction (vertical ↔ horizontal)
- **Spacebar**: cycle color (dynamic → red → green → orange → blue)
- **Click**: place guide line at cursor (with position pill showing X or Y coord)
- **Hover placed line**: within 5px of it, line turns red+dashed, "Remove" pill,
  pointing hand cursor
- **Click hovered line**: removes it (it opens at the click and runs off both edges)
- **Conflict resolution**: hover-first — clicking a hovered line removes it;
  clicking where no line is hovered places a new one
- **Scroll, pinch or Z**: zoom, a lens on the cursor; every guide shows again inside it
- **ESC**: exits, closes the lens

### Shared
- Multi-monitor: one window per screen, mouse enter/exit activates
- Zoom: a lens per window, closed when the cursor leaves that screen
- Zoom feedback: a plate in front of the pill; the hint bar's Z keycap flashes it on a Z press
- Hint bar: expanded → collapsed after 3s, bottom ↔ top slide
- 10-minute inactivity watchdog auto-exits
- SIGTERM during a session restores the cursor, then quits the app. `handleExit()` restores `SIG_DFL` so the app is killable between sessions
- No warmup capture; if no screen could be captured the session aborts (`onSessionEnd`)

---

## 13. Animations

All animations use Core Animation (GPU-composited, ~0 CPU cost).

### Glass Pills (GlassPill)
Every pill is an `NSGlassEffectContainerView` with three `NSGlassEffectView` plates, one per `Slot`: the zoom
(only while the lens is open), the main thing (W, X, "Clear") and H, 2pt apart. A plate the pill has no use
for lies under the main one while it morphs, and is hidden at rest.
- **Split** (`split`, `glassSplit` 0.55s): one round drop stretches, necks and parts into the plates, which
  swing 10pt apart, then settle. The text comes in once there is room. The launch animations bring their
  pill in this way, a selection its size, and the color ring's end the position pill. A single plate just
  grows out of the drop.
- **Morph** (`show(_:morphs:anchor:)`, `glassMorph` 0.32s), when the pill gets other plates: the zoom parts
  from the front as the lens opens and flows back in as it closes, with W and H readable all the way
  (`keepsText`); a selection's two plates flow into one red "Clear" and back.
- Plates join while they are within the container's `spacing`: 16 while they morph, 0 from the widest point
  of the swing on, or they would neck again as they come back to 2pt.
- The frames are set on every frame of a display link: glass takes no Core Animation keyframes.
- Flipping to the cursor's other side near a screen edge slides the pill there (0.15s, `move(glides:)`).
- With Reduce Motion pills just appear.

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
`reveal(over:)` grows the arms and their end marks out of the center and splits the pill out of a drop.
The launch animation calls it; with Reduce Motion it runs at once. A mouse move on the way completes
the arms.

### Edge Glide (CrosshairView)
Arrow-key skips slide the arm and its end mark to the new edge over `edgeGlide` (0.12s easeOut);
the numbers change at once. A mouse move stops it instantly.

### Text Fade (MeasureWindow)
Text and icons that lines pass through show at half strength: over each rectangle of ink lies a
rectangle of the color it sits on, half transparent (in the capture's own color space, or it
wouldn't match). The ink blends halfway into its background and the background doesn't change, so
no pixel of the screenshot is touched. Ink on a gradient fades a letter at a time, each into the
color around it.
- The rectangles fade in over 0.2s when the screen's mask arrives. T fades the whole container out
  and in over 0.2s. With Reduce Motion both are instant
- When the small marks came first and the whole mask after (Vision was late), a rectangle already
  there keeps its place and its fade (they are kept by place, not color), and one that takes over
  from another is there at once
- When the reading under a still cursor changes (the mask arrived, T), the arms glide to their new
  edges like an arrow-key skip (`rereadAtCursor`)

### Selection Snap (SelectionOverlay)
When a drag-to-select snaps to a detected edge, the selection boundary
animates to the snapped position, and its size splits out of a drop in its middle.

### Selection Shake (SelectionOverlay)
When the snap finds no object inside the drag, a shake animation provides
feedback before the selection is dismissed. A drag under 4x4pt is dropped without one.

### Placing and Removing a Guide (GuideLine)
A placed guide grows out of the click to both edges (`drawOut`, `guideDraw` 0.32s easeOut). The
preview line underneath is hidden until the cursor moves on: it would hide the growth, and two dynamic
lines cancel out. A removed guide opens at the click and its halves run off the screen (`part`,
`guidePart` 0.22s easeIn).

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

### Zoom Lens (OverlayWindow)
A change of zoom eases frame by frame on a display link (section 8): the lens opens out of the
cursor over the first doubling, grows with each further one, and its ring of ticks turns with it.
Mouse movement never waits for it.

### Zoom Level Flash (HintBarContent)
The Z keycap cross-fades between "Z" and the level text ("x2", "x4", "x8", "x16", "x1") over
0.2s easeOut: outgoing glyph scales to 0.6 with a 4pt blur while the incoming
level text fades in. Driven by the `zoomFlashText` published property, cleared
on a timer.

### Launch Animations (Launch/)
Every tool opens with its own, on the cursor's screen only: a small drawing around the cursor that puts
together the tool's own instrument and then hands over to it. They share `DesignTokens.Animation.launch`
(0.9s), thin white lines under a difference blend, and tiny labels with real numbers, so they read as one
family. Tuned in a browser prototype; the values live in each file's `Look`.
- **Barrel** (Measure): one tick grows and unrolls into a scale on each axis, as if engraved around the
  loupe's barrel (positions go by `sin` of the angle, so ticks bunch up at the ends). It rolls four ticks to
  rest, then its ends slide onto the detected edges while the crosshair's arms grow to meet them. The
  labels are the distances to the edges. Text found on the way moves those edges: until its ends start
  to slide (0.49s in) the scale looks the same wherever it is going, so `retarget` bakes it again for
  the new edges on the same clock (`LaunchAnimation.rebuild`); later than that it finishes as it was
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
  Layers hold their final values, so nothing jumps when the animation is removed. Every animation
  begins at the launch's own start time (`beginTime`), so a second bake carries on where the first was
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
    MeasureCoordinator.shared.run(hideHintBar: !prefs.showHintBar, countsBorders: prefs.countsBorders,
                                  passesThroughText: prefs.passesThroughText)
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

`applicationDidFinishLaunching` also calls `MeasureCoordinator.prepareTextFinding()`: the system
prepares Vision's text models once per app, and that should be over before the first overlay (section 6).

---

## 17. App Architecture

### Session Lifecycle
`OverlayCoordinator.run()` sets a session up and returns; the app's event loop runs it, and
`handleExit()` ends it without quitting the app.

Session guards prevent overlapping invocations:
- `isSessionActive` — per-coordinator instance guard
- `OverlayCoordinator.anySessionActive` — cross-coordinator static guard
- `CursorManager.shared.restore()` runs at the start of every new session

Measure's `handleExit()` first cancels its search for text, which can still be running.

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
  (macOS 27 SDK only). Check that a new SF Symbol exists on macOS 26.0 (year 2025 or earlier; 2025.1
  is already macOS 26.1) in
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
- Three renders per variant, with less detail as it shrinks: large from 128px up, small at 32 and
  64px, tiny at 16px. `scripts/make-app-icon.swift <large> <small> <tiny>
  App/Resources/Assets.xcassets` cuts them to the macOS tile, adds the shadow and writes
  `AppIcon.appiconset`, `GraticuleIcon` and `GraticuleIconSmall`. macOS takes the tile as a native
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
  (Count 1px Borders switch, with a short explanation of what on or off does; Lines Pass Through Text
  switch → `passesThroughText`, for text and icons alike, whose explanation also follows the switch and names the T key; the footer
  says the green tick `CrosshairView` draws marks an edge whose border was counted, with "green" in that color)
- Alignment: header, Keyboard Shortcut row (same), Guides (Remember Color and Direction →
  `remembersGuideStyle`)
- Builds that can't update themselves (`AppBuild.canAutoUpdate` false: no Team ID, i.e. the
  unsigned beta) disable Check for Updates and the auto-update toggle, and the toggles' footer links
  to GitHub Releases
- Every row uses `SettingLabel`: title and a one-line explanation, no icon.
  Count 1px Borders' explanation follows the switch. `ShortcutRow(command:)` wraps
  `ShortcutRecorder`, which rejects the other command's shortcut (read from KeyboardShortcuts, so it
  works across the Measure and Alignment tabs and in onboarding); the row replaces its explanation
  with an orange warning
- `AppPreferences` is `@Observable` singleton with computed properties over `UserDefaults`
- Preferences read in `AppDelegate.launchMeasure()` / `launchAlignmentGuides()` (at invocation
  time, not capture time), shared by the menu bar and hotkey callbacks
- Lines Pass Through Text is what a session starts with. T in the overlay switches it for that
  session only (`MeasureCoordinator` holds it for every screen) and never writes the setting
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
    `CFBundleVersion` is stamped and `LSMinimumSystemVersion` is there, `codesign --verify`,
    `check-library-validation.sh`), test DMG
    uploaded as a 14-day artifact, then a launch smoke test of the app copied out of the DMG.
    Needs no secrets
  - `build-release.yml`: a `vX.Y.Z` tag (three numbers: milestone tags like `v1.2` don't
    match) → draft release. With all six Developer ID secrets: archive, sign, notarize, staple,
    `Graticule-X.Y.Z.dmg`. Without them: the ci.yml-style ad-hoc build (hardened runtime off),
    `Graticule-X.Y.Z-unsigned.dmg`, and install notes ahead of the change list.
    Both paths build with `-disableAutomaticPackageResolution` and check the bundle's version,
    build number and minimum system, `codesign --verify` and library validation. The change list comes from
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
    characters of base64 before it goes into `$GITHUB_ENV`. The appcast's
    `sparkle:minimumSystemVersion` is the `LSMinimumSystemVersion` of the app in the DMG (Xcode
    writes it from the deployment target), so Sparkle never offers a release to a Mac it won't
    run on, and the number is only typed in `project.yml` and `Core/Package.swift`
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

- **Building with an SDK older than macOS 26**: the deployment target is macOS 26 and the hint
  bar uses `GlassEffectContainer` and `.glassEffect`, so the build needs the macOS 26 SDK
  (Xcode 26) or later. CI and release jobs run on `macos-26`. `update-appcast.yml` builds nothing
  and runs on `macos-15`, whose Xcode 16.4 couldn't.

- **Ad-hoc signing with hardened runtime on**: dyld's library validation only loads
  frameworks signed with the app's own Team ID, and ad-hoc code has none ("not set" never
  matches, even ad-hoc to ad-hoc). The app then dies at launch: "Library not loaded:
  @rpath/Sparkle.framework … mapping process and mapped file (non-platform) have different
  Team IDs". The ad-hoc CI test build therefore sets `ENABLE_HARDENED_RUNTIME=NO`;
  `scripts/check-library-validation.sh` guards both workflows. The CI launch smoke test can't
  catch it: GitHub's macOS runners have SIP disabled, so library validation isn't enforced.

- **Letter shortcuts by keyCode**: keyCode 6 is Z only on QWERTY (W on AZERTY, Y on
  QWERTZ). Match letters by `charactersIgnoringModifiers`, falling back to the keyCode
  only for layouts without Latin letters.

- **Uncancellable completion timers**: a nested `asyncAfter` that clears an "animating" flag can
  fire during a newer animation and clear its flag midway (the old full-screen zoom and its peek
  did). Guard such callbacks with a generation counter, or drive the animation frame by frame as
  the zoom lens does.

- **Measure without `initCursorPosition()`**: `lastCursorPosition` stays (0,0) until the
  first mouse move, so a zoom before moving opens the lens at the bottom-left corner. Both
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
  holds with timers, or frame by frame as the zoom lens does). Only lone animations were tested: delayed starts that overlap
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

- **Drawing the crosshair's arms from the cursor**: distances are measured from the corner of the
  cursor's pixel, and the cursor can be anywhere on that pixel. Arms drawn at cursor ± distance × zoom
  ended up to a pixel off their edges: half a point at 1x, 2pt at 4x, changing as the cursor crossed
  the pixel. Anchor them to `edges.origin` mapped to the window (section 6).

- **The system's glass over pixels that must stay sharp**: `NSGlassEffectView` blurs whatever is under
  it, in its regular and its clear style: as a magnifying lens it turned an enlarged button into a
  smear. The lens's glass is our own shader (`LensRenderer`), which looks pixels up and never
  averages them.

- **Hiding the lens's marks with the crosshair, showing only the crosshair again**: `reveal()`,
  which brings the crosshair in after the launch animation, didn't bring back the marks
  `hideForDrag()` had hidden, so the lens opened empty until the first drag. Whatever hides or
  shows the crosshair must treat its copy in the lens alike.

- **Redrawing the lens's marks only where the crosshair is drawn**: over a hovered selection the
  mouse-move handler returns before the crosshair, and the selections' outlines in the lens stayed
  where the lens had been. Every path of a mouse move has to update what shows in the lens.

- **Guessing whether a border counts from the size it gives**: Smart took the first mix of counted
  and uncounted borders whose size landed on the 4pt grid. A bordered box then read its outer size,
  its inner size or neither by its size modulo 4 (320 read 320, 322 read 320, 321 read 320 with one
  border of two), a 10pt gap between two bordered buttons read 12, and Always added the neighbors'
  borders to every gap. Whose border it is decides (section 6): on a page of 141 points with known
  answers Smart agreed with that on 83, Always on 102. What went with Smart: a box whose inside is
  on the grid with its border around it (82 × 34 for 80 × 32) reads its outer size; turn the switch
  off for insides.

- **Looking past a line's end for its turn**: the first version of `side(ofBorderAt:)` looked a few
  points beyond the end of a border for its color turning one way, and took a neighbor for the turn
  (a box a point lower, 8pt away). Read the turn at the line's own end: its last pixels, the next
  row, or the line itself followed into its curve.

- **Asking the color behind a border to settle**: a tight shadow's first pixel stands apart from
  the next like a border does, so the scan only called a line a border when the color behind it
  settled. Behind the border of a card that also has a shadow it never does: under Smart and Always
  a 320 × 124 card read 318 × 123 (no border counted where the shadow follows it), and a gap
  beside it read up to 4 points off, in every browser (Smart and Always were the modes then). 0.2.3 had those borders right (and counted
  bare shadows as borders). A border is told from a shadow by being exactly one color for a point
  with a break behind it, on three rows of pixels, or further along the line (section 6).

- **Treating a 1px border's proof as a matter of one row**: the same border reads differently a
  few points away, where the shadow behind it is lighter or darker (near a corner, or on the side
  the shadow is offset from), so a card read 120 in its middle and 118 near its corners. Whether
  a line is a border is a property of the line: follow it along its box before giving up, and
  don't stop where a divider inside the card touches it (`BorderUnderShadowTests`).

- **A snap that ignores Count 1px Borders**: the drag snap always took the outer box, so a field
  80 × 32 inside a 1px border read 80 × 32 hovered and 82 × 34 dragged under Smart. The snap applies
  the mode as a hover does (`ColorMap.snap`).

- **A lone threshold on the trend**: CoreGraphics doubles a gradient's step now and then (2.5 levels
  where its neighbors are 1.2 apart), and with dither on top one pixel lands just past 3.5 levels off
  the trend. A miss under 5.5 has to last a second pixel; real edges do.

- **Taking a tilted border for a ramp that runs on**: a 1px border whose color lies between its
  box's and the page's (a dark card with a lighter border on a light page: 43, 61, 237) breaks the
  trend at its first pixel. Where the capture's dither puts its second pixel a level higher (one
  row in five), or a rounded corner's anti-aliasing does, the two looked like a ramp still rising
  toward the page and the scan ran over the border: the box read a point too large on that side
  with Count 1px Borders off (326 read 327). A small rise after a large break isn't enough to tell
  a line from a ramp: beside a rounded corner, anti-aliasing holds a shadow's last pixel back the
  same way (a step of 11, a step of 1, then the card; seen in a web view under tight shadows and
  Tailwind's default one). What tells the border is that the color goes on the same way past it,
  where a card turns back from its shadow (`ColorMap.rampRunsOn`, the `contrast` scene,
  `BorderBetweenTests`).

- **Test dither added to rounded colors**: ±1 on top of 8-bit pixels puts a gradient's pixels 3
  levels apart at its rounding steps, more than any capture does, and fails tests for no reason.
  Dither the exact color: `Scene.image(scale:dither:)` draws at 16 bits first, then rounds with a
  level of triangular noise, which matches the display (a flat 204 comes back 203 or 205 one time in
  eight each).

- **Moving a view by its layer's transform**: AppKit resets it whenever it lays the view out, so the pill
  jumped to the window's corner. `GlassPill` has a backing layer of its own class that keeps the offset.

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
  frozen overlay showed windows without shadows. `captureImage(in:)` matches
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
  them in. SwiftUI picks Form metrics by the SDK the binary says it was built with, and SwiftPM
  writes its package's deployment target there, whatever Xcode built it (`vtool -show-build`:
  `sdk 26.0` for a package on `.macOS("26.0")`). A preview binary from a package with an older
  platform draws footers flush with the cards. Give a preview package the app's platform, or stamp
  the release SDK (`vtool -set-build-version macos 26.0 26.5 -replace`, then re-sign ad hoc),
  before judging layout from its binary.

- **Reading a whole screen with Vision**: it shrinks a large image before reading it, and small text
  goes missing: read whole, a 5120 × 2880 capture loses 34 of 190 text runs, and the fast level
  loses more than half on a MacBook's screen. Read tiles of at most 2600 × 1700 pixels
  (`TextFinder.tiles`). Cut each tile out instead of setting a region of interest: with one, boxes
  come back relative to the region, in `RecognizeTextRequest` as in `VNRecognizeTextRequest`.

- **Vision's defaults for other writing**: without `automaticallyDetectsLanguage` it boxes Latin,
  Cyrillic and Greek only: no Arabic, Chinese, Japanese, Korean, Thai or Hindi. With it they are
  found, for up to 0.1 s more per tile. Hebrew isn't found either way.

- **Counting on Vision to be ready**: the system prepares each text model the first time a program
  asks for it, and again after a macOS update: about 45 s for the three that Latin text takes, a
  minute and a half for all five. The cache is per program (`~/Library/Caches/<bundle ID or
  executable name>/com.apple.e5rt.e5bundlecache/<macOS build>`), so a test tool, `xctest` and the
  app each pay it once. Until a model is ready every request in the process waits behind it:
  sessions get no text at all. The app prepares them at launch (`prepareTextFinding`); a new
  measuring tool has to read something first and wait, or its timings mean nothing. Model
  preparation aside, a first request in a process takes about 0.15 s longer than later ones, and
  Vision lets go of what it loaded after half a minute.

- **Judging text by the box Vision draws around it**: the first version passed a box of text if
  the ring of pixels just around it was one color. Vision draws its boxes a few pixels loose or
  tight, differently for each line: the ring ran through the icon beside a label, the end of a
  pill, a descender. On twelve real pages that dropped 82 of 870 runs of text, three times what
  Vision missed, and five of ten folder names in one list, all styled alike. Icons passed only
  where a box happened to take one in. The box only says where to look; which pixels are ink is
  read from the capture (`Ink`), and the same reading finds the icons.

- **Smooth areas joined at one level**: a wide-gamut display's capture puts 4 to 11% of neighboring
  pixels 2 levels apart in what an AppKit view draws. Joined at 1 the ground broke into specks,
  and the specks strung letters together into marks too wide to be letters ("ges" of "Save
  changes" stayed in the way). Areas join at 2 levels.

- **Counting the ink's fringe as its ground**: joined at 2 levels, the faint end of a letter's
  anti-aliasing belongs to the ground's area, and a line of text on white read as sitting on 4
  levels of gray: no one color, so every letter got a rectangle of its own. The pixel next to ink
  is left out when a rectangle's ground is judged (`Ink.ground(of:in:)`).

- **Taking one area all around for one ground**: a gradient that fades into its page is one area
  with the page. A speck of anti-aliasing on its hard edge then has that one area on both sides,
  at two colors, and was passed as a mark: the line ran on through the edge. A mark has to stand
  out by more than its ground varies around it.

- **Telling a plain shape by its largest area**: a small circle's anti-aliased rim is a fifth of
  its pixels, so "one area holds 90% of it" took an 8-point dot for an icon. A plain shape is
  told by its inside, two pixels in: one color, and nothing else in the mark but that color's
  blend into the ground (`Ink.isPlainBox`).

- **Text requests while Vision's models are prepared**: a `RecognizeTextRequest` made during the
  minute and a half the system takes doesn't return, can't be cancelled, and holds a thread of
  the pool Swift's tasks and GCD's global queues share. Each Measure session made four a screen.
  As many as the Mac has cores stall everything in the app that runs on that pool (16 on a
  12-core Mac: a half-second timer fired after 15 s), the next session's capture included: two or
  three sessions in the first minute after an install. Only the warm-up's one request is ever
  made before the models are back (`TextFinder.Warm`), and `Ink` is read on a queue of its own.

- **A steep gradient as the test of "no one ground"**: a web view dithers its gradients, which
  joins rows 2 or 3 levels apart into one area after all: text on it passed in the web capture
  and stayed in the others. The marks scene uses stripes.

- **Keeping the fade's rectangles by color**: a second mask can move a rectangle's color by a
  level (more ink known around it), and a rectangle looked up by place and color was then made
  again, at full strength at once, while its neighbors were still fading in. They are kept by
  place (`TextArea.place`).

- **A text mask coarser than the pixels**: a mask of one byte per 4 × 4 pixels would put the far
  side of some text up to 3 pixels past its ink: on a tight badge that is past the badge's own
  edge, and the line would run on. One bit a pixel costs a megabyte a screen and makes the first
  pixel past any ink a pixel of its ground.

- **Measuring `run()` or the overlay from a new binary without thinking of its first run**: the
  first session of a process takes 100 to 190 ms in `run()` (30 to 50 after), and see the model
  preparation above. Compare like with like: the same session number, alternating builds.

---

## 19. Testing Checklist

### Measure
- [ ] Launches on the screen where cursor is (not always main)
- [ ] No visible focus steal (capture-before-window works)
- [ ] Screenshot is crisp (Retina)
- [ ] Window shadows and the menu bar look the same in the overlay as on screen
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
- [ ] Dragging around a bordered button shows the same W × H as hovering inside it (Count 1px Borders on and off)
- [ ] `swift test --package-path Core` passes
- [ ] Lines run through gradients and soft shadows and stop at the hard edge behind: a gradient
  button reads its full size, the gap between two shadowed cards reads card to card
- [ ] A solid shape in a native (AppKit-drawn) window reads its full size on a MacBook's own display
- [ ] A dark box with a 1px lighter border on a light background (and a light one on dark) in such
  a window reads its inside with Count 1px Borders off, the same on every row
- [ ] No green tick on a pill's rounded end or on a shadow; a hairline border adds half a point
- [ ] A card with a 1px border and a shadow (most cards on the web) reads its full size with Count
  1px Borders on and its inside with it off, the same in its middle and near its corners; the gap
  between two such cards reads card to card; a drag around one reads what a hover inside reads
- [ ] Dragging around a shadowed card or a window snaps to it, not to its shadow
- [ ] Hover selection shows pointing hand, click removes
- [ ] Text and icons fade to half strength a moment after the overlay opens, all at once, in light
  and dark pages alike, with no box or halo around them; text on a photo stays as it is
- [ ] Every row of a list fades alike: no name or icon left at full strength among others like it
  (a file list with folder icons, a sidebar, a toolbar, tight badges)
- [ ] A plain color swatch or a status dot doesn't fade and stops a line; hovering inside a swatch
  reads the swatch. A checkbox fades, ticked or not
- [ ] With the cursor in a button's padding, on its label or its icon, or beside a paragraph,
  W × H is the button's or the card's: the lines run through text and icons, with no end mark on them
- [ ] Opening Measure with text in the way: the crosshair comes in on the box behind the text, and
  Barrel's ends land on its end marks
- [ ] T brings text and icons back to full strength and lines stop at them; an arrow press then
  skips a whole label or line; T again fades them and passes through. Holding T does nothing more.
  T works by letter on AZERTY/QWERTZ
- [ ] Dragging around a paragraph snaps to the paragraph, with text passing or counting
- [ ] In the zoom lens text shows at full strength
- [ ] Lines Pass Through Text off in Settings: a session opens with text at full strength and
  stopping lines; T still switches it, and the next session starts off again
- [ ] On a second screen the text fades too, and T switches both screens
- [ ] First launch after an install or a macOS update: the app works at once, small text and
  icons pass from the first session, and opening Measure many times in the first minute never
  hangs; large letters start passing within a minute and a half (the models being prepared), in an
  open session too
- [ ] Count 1px Borders on: a bordered box reads its outer size whatever the number (101 wide reads
  101), green ticks at both ends, square and rounded corners alike; a gap between two bordered
  boxes reads the gap, no ticks; a divider (a header's bottom line, a sidebar's edge, a table's
  grid line) gets no tick
- [ ] Count 1px Borders off: no ticks anywhere, a bordered box reads its inside
- [ ] Scrolling (wheel and two fingers) and pinching open the lens straight to 2x, zoom smoothly up to
  16x, and close it from 2x: never anything in between, and a light touch does neither; Z steps
  2x, 4x, 8x, 16x and back to 1x
- [ ] The lens opens out of the cursor, grows with the zoom, and its ticks turn with it; it closes
  back into the cursor
- [ ] A zoom before moving the mouse opens the lens on the cursor (not the bottom-left corner)
- [ ] Z works by letter on AZERTY/QWERTZ layouts; holding Z does not keep stepping
- [ ] Pixels in the lens are crisp, with no blur anywhere, and the same colors as around it
- [ ] W×H is the same at every zoom, and sits off the lens's lower right while it is open
- [ ] In the lens the crosshair is on the middle of the measured pixel and its end marks sit
  exactly on the enlarged edges, wherever the cursor is on that pixel
- [ ] In the lens the arms reach the rim and meet the lines outside, with no gap, step or missing tick;
  end marks show only on edges the lens shows, never in its curved edge
- [ ] A selection's outline is black on light and white on dark, while dragging, after the snap and after a
  hover; its size splits out of a drop inside it, or below a small one; hovering turns it into "Clear"
- [ ] The grid shows one square per point, comes in between 4x and 8x, and fades toward the edge
- [ ] Arrow keys still move the arms while zoomed, inside the lens and outside it
- [ ] Drag-to-select and hover-to-remove work while zoomed; the lens follows the drag and shows the
  selection's outline enlarged
- [ ] Moving the mouse fast with the lens open stays smooth (CPU under 5%)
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
- [ ] Zooming opens the lens; every guide and the preview line show inside it on the same pixels
- [ ] The guide on the cursor runs straight through the lens; the others bow out around the middle and meet
  themselves at the rim, at every zoom
- [ ] The position pill stays readable past the lens, and over guides placed earlier
- [ ] ESC exits silently

### Shared
- [ ] Multi-monitor: windows on all screens, cursor activates correct one
- [ ] Zoom is per-screen; leaving a screen closes that window's lens
- [ ] The hint bar's Z keycap flashes the zoom on each Z press
- [ ] Nothing outside the lens scales or moves when zooming
- [ ] Hint bar expanded → collapsed after 3s: the glass morphs from one bar into two, with the tool's
  own keycaps (arrows, Shift and T for Measure, Tab and Space for Alignment Guides); the T keycap
  dips on a press, and the expanded bar fits a 1280pt-wide screen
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
- [ ] Measure opens on the real W × H under the cursor, without moving the mouse
- [ ] Pill animates smoothly when flipping sides near edges
- [ ] Opening the lens parts a third plate from the front of the pill, "× 2.00", before W and H (X or Y in
  Guides); it always has three digits, follows a scroll, and flows back in as the lens closes
- [ ] On launch the size pill grows out of a drop and parts into W and H with a neck between them, with no
  pop at the end; white text reads on white, black and colored pages
- [ ] Hint bar slides (not jumps) when swapping top/bottom
- [ ] Measure opens with Barrel: the ends of the scale land on the crosshair's end marks; labels match
  the distances. Alignment Guides opens with Snap: no blink or jump when the pieces become the line
- [ ] Both show on light, dark and mid-tone backgrounds; Snap in every guide color, vertical and horizontal
- [ ] Moving a little keeps the launch playing around the cursor; a real move, click, arrow, Tab, Space
  or Z shows the live tool at once; a click mid-launch places exactly one guide
- [ ] Neither freezes the overlay on the built-in display (hint bar on and off)
- [ ] Skipped with Reduce Motion: crosshair and pill, or guide and pill, right away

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
- [ ] Menu bar dropdown items show no icons (macOS 26 and 27), Settings… included, with every
  title aligned
- [ ] ESC exits overlay but app stays running (menu bar icon still visible)
- [ ] Second overlay session launches cleanly after ESC (no residual state)
- [ ] Settings window opens from menu bar, persists across multiple opens
- [ ] Settings shows General / Measure / Alignment toolbar tabs, selected tab tinted, the selected
  tab's name as the window title, and only the close button, at the top above the tabs
- [ ] Section footers line up with the section headers and the rows' titles
- [ ] Switching tabs resizes the window to the tab (animated, top edge fixed; instant with Reduce
  Motion), no tab clipped; opens at the right height with no jump
- [ ] Changing Show Hint Bar, Count 1px Borders or Lines Pass Through Text in Settings takes effect on next
  session; Show Hint Bar is on by default, and a Hide Hint Bar choice from an older version carries over (inverted)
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
- [ ] Count 1px Borders is a switch, on by default; a Never from an older version shows as off,
  Smart and Always as on
- [ ] Count 1px Borders' explanation follows the switch; the footer's "green" matches the
  overlay's green tick
- [ ] Lines Pass Through Text is a switch under it, on by default; its explanation follows the
  switch and names the T key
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
