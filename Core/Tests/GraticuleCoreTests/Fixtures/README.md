# Captured test scenes

Screenshots of the scenes in `Support/Scenes.swift`, taken from a MacBook Pro's built-in display
(wide gamut, 2x) the way the app takes them: `SCScreenshotManager.captureImage(in:)`, cropped to
the scene. Each file holds the capture's own bytes and color profile.

- `<scene>-web-builtin.png`: the scene in a web view. Flat colors come back flat; WebKit dithers
  its gradients by a level.
- `<scene>-appkit-builtin.png`: the scene drawn by an AppKit view (`draw(_:)`). The display's
  capture dithers everything such a view draws: each channel lands a level low or high now and then.

They show only these test scenes. To retake them after changing a scene, run
`../../FixtureCapture/capture.sh` (it says what it needs).
