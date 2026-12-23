#!/bin/bash
# Builds Daylark as a Mac app, puts Daylark.app in this folder and opens it.
# Needs Xcode 16 or later and macOS 14.5 or later.
set -euo pipefail
cd "$(dirname "$0")"
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Xcode is not ready. Install it from the App Store, open it once, then run:"
  echo "  sudo xcode-select -s /Applications/Xcode.app"; exit 1
fi
# Built outside Documents, because iCloud Drive can add file tags that break signing.
work="$HOME/Library/Caches/DaylarkBuild"
echo "Building Daylark. The first time takes a few minutes..."
xcodebuild -project Daylark.xcodeproj -scheme Daylark -configuration Release \
  -destination 'generic/platform=macOS,variant=Mac Catalyst' -derivedDataPath "$work" \
  -quiet CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
rm -rf Daylark.app
ditto "$work/Build/Products/Release-maccatalyst/Daylark.app" Daylark.app
echo "Done: $PWD/Daylark.app"
open Daylark.app
