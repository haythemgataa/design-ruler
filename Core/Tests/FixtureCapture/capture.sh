#!/bin/sh
# Recapture the test scenes into GraticuleCoreTests/Fixtures. Needed after a change to a scene's
# boxes (Support/Scenes.swift): the captures have to show what the scenes describe.
#
# Run it on a MacBook, from a terminal that is allowed to record the screen. It shows each scene
# for about a second at the top left of the built-in display.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
tests="$here/../GraticuleCoreTests"
tool="$(mktemp -d)/capture"
swiftc -O -target "$(uname -m)-apple-macos26.0" \
  "$tests/Support/Scene.swift" "$tests/Support/Scenes.swift" "$here/main.swift" -o "$tool"
"$tool" "$tests/Fixtures" "$@"
