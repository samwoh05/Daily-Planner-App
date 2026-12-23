#!/bin/bash
# Builds Daylark once, opens it on each iPhone and iPad simulator you have installed,
# photographs every screen and opens the results in the browser. Needs Xcode 16 or later.
#   ./run-on-devices.sh            all devices
#   ./run-on-devices.sh "iPhone"   only devices whose name contains this text
set -euo pipefail
cd "$(dirname "$0")"
want="${1:-}"; out="screenshots"; app_id="com.example.daylark"
work="$HOME/Library/Caches/DaylarkBuild"

if ! xcrun simctl help >/dev/null 2>&1; then
  echo "Xcode is not ready. Install it from the App Store, open it once, then run:"
  echo "  sudo xcode-select -s /Applications/Xcode.app"; exit 1
fi

devices=$(xcrun simctl list devices available -j | WANT="$want" python3 -c '
import json, os, re, sys
seen = {}
for runtime, items in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m or (int(m[1]), int(m[2])) < (17, 5): continue
    for d in items:
        n = d["name"]
        if re.match("iPhone|iPad", n) and os.environ["WANT"].lower() in n.lower():
            v = (int(m[1]), int(m[2]))
            if n not in seen or v > seen[n][0]: seen[n] = (v, d["udid"], d["state"])
for n in sorted(seen): print(seen[n][1] + "|" + seen[n][2] + "|" + n)')
if [ -z "$devices" ]; then
  echo "No matching simulator with iOS 17.5 or later. Add one in Xcode > Settings > Components."; exit 1
fi

echo "Building..."
xcodebuild -project Daylark.xcodeproj -scheme Daylark -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$work" -quiet build
app="$work/Build/Products/Debug-iphonesimulator/Daylark.app"

mkdir -p "$out"; page="$out/index.html"
echo '<!DOCTYPE html><meta charset="utf-8"><title>Daylark on every device</title><style>body{font:16px system-ui;margin:24px}div{display:flex;gap:16px;overflow-x:auto;padding-bottom:16px}img{height:520px;border-radius:20px;border:1px solid #ccd}</style>' > "$page"

while IFS='|' read -r id state name <&3; do
  echo "$name"
  [ "$state" = "Booted" ] || xcrun simctl boot "$id"
  xcrun simctl bootstatus "$id" >/dev/null
  xcrun simctl install "$id" "$app"
  slug=$(echo "$name" | tr -cs 'A-Za-z0-9' '-' | sed 's/-*$//')
  echo "<h2>$name</h2><div>" >> "$page"
  for screen in today calendar-week calendar-month calendar-year goals coaches notes; do
    xcrun simctl launch --terminate-running-process "$id" "$app_id" -demo YES -tab "${screen%%-*}" -cal "${screen#*-}" >/dev/null
    sleep 3
    xcrun simctl io "$id" screenshot "$out/$slug-$screen.png" >/dev/null 2>&1
    echo "<img src=\"$slug-$screen.png\" alt=\"$name, $screen\">" >> "$page"
  done
  echo "</div>" >> "$page"
  # Leave alone any simulator that was already open.
  [ "$state" = "Booted" ] || xcrun simctl shutdown "$id"
done 3<<< "$devices"

echo "Done: $PWD/$page"
open "$page"
