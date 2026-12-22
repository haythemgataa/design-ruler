#!/bin/bash
# Fetch XcodeGen at a pinned version, for CI and for regenerating the committed Xcode project.
# Usage: scripts/install-xcodegen.sh <dir>, then put <dir>/xcodegen/bin on PATH.
# Pinned, not brew-installed: CI fails when the committed project isn't what XcodeGen writes, and
# XcodeGen versions write different projects, so a new release would break unrelated pull requests.
# To update: change both values, regenerate the project and commit it.
set -euo pipefail

VERSION=2.49.1
SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  # xcodegen.zip
DIR="$1"

mkdir -p "$DIR"
curl -fsSL "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip" -o "$DIR/xcodegen.zip"
# Fails on a mismatch, before anything is extracted
echo "$SHA256  $DIR/xcodegen.zip" | shasum -a 256 -c
unzip -q "$DIR/xcodegen.zip" -d "$DIR"
rm "$DIR/xcodegen.zip"
