#!/bin/bash
# Fetch create-dmg at a pinned commit, for the workflows (locally, `brew install create-dmg`).
# Usage: scripts/install-create-dmg.sh <dir>, then put <dir> on PATH.
# Pinned, not brew-installed: the release job holds the Developer ID identity, so it runs no code
# whose version a package index picks at run time. The commit hash names the exact content.
set -euo pipefail

COMMIT=a2b71d0fda6d0df2a86dc7f67082d4d73e84c59f  # v1.3.0
DIR="$1"

git -c init.defaultBranch=main init --quiet "$DIR"
git -C "$DIR" fetch --quiet --depth 1 https://github.com/create-dmg/create-dmg "$COMMIT"
git -C "$DIR" checkout --quiet FETCH_HEAD
