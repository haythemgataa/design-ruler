<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/banner-dark.png">
    <img src="docs/banner.png" width="100%" alt="Graticule">
  </picture>

  # Graticule

  **Pixel-perfect measurement and alignment for macOS.**

  Graticule gives you two fullscreen overlay tools for inspecting UI: one for measuring pixel distances with automatic edge detection, and one for placing alignment guides anywhere on screen. A zoom lens up to 16x lets you work pixel by pixel. Works across all monitors.

  <a href="https://github.com/haythemgataa/graticule/releases"><img src="https://img.shields.io/github/v/release/haythemgataa/graticule?include_prereleases&label=download" alt="Download"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-lightgrey" alt="macOS 26+">
</div>

---

## Download & Install

**[Download the latest DMG](https://github.com/haythemgataa/graticule/releases)** from GitHub Releases. Requires macOS 26 Tahoe or later.

1. Open the DMG and drag **Graticule** to Applications.
2. Open it. The beta isn't signed with a Developer ID yet, so macOS blocks it the first time: go to **System Settings → Privacy & Security** and click **Open Anyway**, or run:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Graticule.app"
   ```
3. A short welcome walks you through **Screen Recording** and keyboard shortcuts. Each new beta build needs Screen Recording again: if an older build was installed, remove Graticule from **System Settings → Privacy & Security → Screen Recording** with **−**, then add it again with **+**.

Graticule lives in the menu bar, with no Dock icon or Cmd+Tab entry. Change keyboard shortcuts in **Settings**. The beta can't update itself yet: **Check GitHub for Updates** in the menu bar opens the releases page.

---

## Commands

### <img src="docs/icons/measure.svg" width="22" valign="middle" alt=""> Measure

Freeze your screen and measure pixel distances between any two edges — instantly.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/measure-01-dark.png"><img src="docs/screenshots/measure-01.png" width="49%" alt="Hover to measure anything: the crosshair in a card reads W 160 × H 96"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/measure-02-dark.png"><img src="docs/screenshots/measure-02.png" width="49%" alt="Drag to measure areas: selections around a search field and a button group read 200 × 32 and 88 × 32"></picture>
</p>

- **Fullscreen overlay** with a frozen screenshot as background — no visual disruption
- **Automatic edge detection** scans outward from your cursor in all 4 directions
- **Live W × H pill** updates as you move, showing exact pixel dimensions
- **Crosshair renders in difference blend mode** — always visible on light and dark backgrounds
- **Lines pass through text and icons** — a label isn't an edge of its button, and neither is the icon beside it: lines run through both to the edge of what they sit in, wherever you point. What lines pass through shows faded; press **T** to make it count again
- **Arrow keys** skip to the next detected edge; **Shift + Arrow** brings it back
- **Drag to select a region** — snaps to detected edges and shows its size inside, shakes if there's nothing to snap to
- **Hover a selection** and click to remove it
- **Count 1px borders** — a box measures with its own 1px border; its neighbors' borders and dividers stay out, so a gap reads the gap. A green tick marks an edge where a border was counted. Switch it off to measure insides
- **Zoom lens** — shows the crosshair and selections over the enlarged pixels and follows a drag, with W × H beside it. Past 4x, a grid shows one square per point

### <img src="docs/icons/alignment-guides.svg" width="22" valign="middle" alt=""> Alignment Guides

Place horizontal and vertical guide lines anywhere on screen to check element alignment.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/alignment-guides-01-dark.png"><img src="docs/screenshots/alignment-guides-01.png" width="49%" alt="Line things up: vertical and horizontal guides in different colors along a sidebar, with the color ring"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/alignment-guides-02-dark.png"><img src="docs/screenshots/alignment-guides-02.png" width="49%" alt="Know where every guide sits: a horizontal guide under two buttons with its Y 417 position pill"></picture>
</p>

- **Fullscreen overlay** — click anywhere to place a guide line
- **Tab** toggles between vertical and horizontal guide orientation
- **Spacebar** cycles through 5 color presets: dynamic, red, green, orange, blue
- **Color ring** turns around the cursor, with the current color on the guide, and folds away after ~1 second
- **Hover a placed line** to enter remove mode — it turns red and dashed with a "Remove" pill
- **Click a hovered line** to remove it
- **Position pill** on the line you're placing shows its exact X or Y coordinate
- **Zoom lens** — every guide and the line you're placing show inside it, and the position pill moves clear of it

---

## Shared Features

### Zoom

Scroll, pinch or press **Z** in either command to open a lens: a glass circle on the cursor that enlarges the pixels under it.

- **2x to 16x** — scrolling and pinching open the lens at 2x and zoom smoothly from there; Z steps 2x, 4x, 8x, 16x and back to 1x
- **Only the lens zooms** — the rest of the screen doesn't scale or move, and your lines run on through the glass
- **Crisp pixels** — never blurred; the middle of the lens is exact, and only its edge curves like glass
- **Zoom level** — shown in the pill, in front of the size or position; the hint bar's Z keycap also flashes it when you press Z
- **Per-screen** — each monitor has its own lens, and moving to another screen closes the one you left
- **Resets on exit** — ESC closes the lens

### Overlay Behavior

- **Multi-monitor support** — one overlay window per screen; cursor determines which is active
- **Hint bar** — glass panel with keyboard shortcut illustrations, expands on launch then collapses
- **Inactivity watchdog** — auto-exits after 10 minutes
- **ESC** to exit from either command, cleanly restoring cursor state
- **Low CPU** — all rendering via Core Animation GPU compositing, target <5% during mouse movement

---

## App Features

### Menu Bar
Click the Graticule icon in the menu bar to launch either command, open Settings, or check for updates. Assigned keyboard shortcuts show next to each command.

### Global Keyboard Shortcuts
Assign custom hotkeys to Measure and Alignment Guides in Settings. Hotkeys work from any application. Press the same hotkey while an overlay is active to dismiss it, or press the other command's hotkey to switch.

### Settings
Open from the menu bar dropdown. Three tabs:
- **General** — version info and manual update check, Launch at Login, Show Hint Bar, Check for Updates Automatically, GitHub link
- **Measure** — Measure shortcut, Count 1px Borders, Lines Pass Through Text
- **Alignment** — Alignment Guides shortcut, Remember Color and Direction

### Updates
Signed releases update themselves with [Sparkle](https://sparkle-project.org), automatically or from **Check for Updates…** in the menu bar. The current beta builds are unsigned and can't: **Check GitHub for Updates…** opens the releases page instead.

---

## Preferences

| Setting | Tab | Options | Description |
|---|---|---|---|
| Launch at Login | General | On / Off | Start Graticule when you log in |
| Show Hint Bar | General | On (default) / Off | Show the keyboard shortcut hint bar (both commands) |
| Check for Updates Automatically | General | On / Off | Sparkle automatic update checks |
| Measure Shortcut | Measure | Key combo | Global hotkey for Measure |
| Count 1px Borders | Measure | On (default) / Off | A box measures with its own 1px border, not its neighbors' or a divider; off, no border counts. A green tick marks an edge where a border was counted |
| Lines Pass Through Text | Measure | On (default) / Off | Lines run through text and icons to the edge of what they sit in, and those show faded; off, lines stop at them. **T** in the overlay switches it for the session. A plain filled square or circle (a color swatch, a status dot) is a box and always stops a line. Everything is found on your Mac: icons and ordinary text from the pixels, large headlines with Apple's Vision, which takes about a minute and a half to get ready the first time after installing or a macOS update |
| Alignment Guides Shortcut | Alignment | Key combo | Global hotkey for Alignment Guides |
| Remember Color and Direction | Alignment | On / Off (default) | Start each session with the guide color and direction you used last |

---

## Keyboard Reference

### <img src="docs/icons/measure.svg" width="18" valign="middle" alt=""> Measure

| Key | Action |
|---|---|
| Arrow keys | Skip to next detected edge |
| Shift + Arrow | Un-skip (move edge closer) |
| Mouse move | Reset all skip counts |
| Drag | Select a region (snaps to edges) |
| T | Text and icons count, or lines pass through them |
| Z | Step the zoom (2x → 4x → 8x → 16x → 1x) |
| ESC | Exit |

### <img src="docs/icons/alignment-guides.svg" width="18" valign="middle" alt=""> Alignment Guides

| Key | Action |
|---|---|
| Tab | Toggle guide direction (vertical ↔ horizontal) |
| Spacebar | Cycle color preset |
| Click | Place guide line |
| Click (on hovered line) | Remove guide line |
| Z | Step the zoom (2x → 4x → 8x → 16x → 1x) |
| ESC | Exit |

---

## Building from Source

**Requirements:** macOS 26 or later, and Xcode 26 or later to build

```bash
xcodebuild -project Graticule.xcodeproj -scheme Graticule -configuration Debug \
  -derivedDataPath DerivedData build
open DerivedData/Build/Products/Debug/Graticule.app
```

Debug builds are ad-hoc signed, so macOS may ask for Screen Recording permission again after a rebuild. If the overlay comes up black, run `tccutil reset ScreenCapture cv.haythem.graticule` and relaunch.

The app lives in `App/`, and everything the overlays do (capture, edge detection, rendering) in the `GraticuleCore` Swift package in `Core/`, which also builds on its own with `swift build --package-path Core`.

`Graticule.xcodeproj` is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) and committed. After adding, moving or removing files in `App/`, or editing `project.yml`, regenerate it with the version CI checks against:

```bash
scripts/install-xcodegen.sh .build/xcodegen
```

```bash
.build/xcodegen/xcodegen/bin/xcodegen generate
```

### Test Builds
Every push to `main` and every pull request builds an unsigned test DMG. Download it from the workflow run's **Artifacts** section under [Actions → CI](https://github.com/haythemgataa/graticule/actions/workflows/ci.yml). macOS blocks unsigned apps on first open: use **System Settings → Privacy & Security → Open Anyway**, or run `xattr -dr com.apple.quarantine "/Applications/Graticule.app"`. Screen Recording permission has to be granted again for each new test build: if an older build was installed, remove Graticule from **System Settings → Privacy & Security → Screen Recording** with **−**, then add it again with **+**.
