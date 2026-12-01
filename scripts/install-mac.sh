#!/bin/zsh
# Builds the Mac app (Release) and puts it in /Applications as "What to Cook.app".
# Run it again after a code change. The recipes and the pantry stay: they live in the folder
# the user picked (iCloud Drive > What to Cook), not in the app bundle.
# It quits and replaces only the app with bundle id com.alperenelbiz.WhatToCook. An app with another
# bundle id at the target is never touched: the script stops with exit 1.
# --dry-run prints the decisions and runs nothing. APPLICATIONS_DIR (default /Applications) is a seam for checks.
set -e -o pipefail
cd "${0:A:h:h}"
ID="com.alperenelbiz.WhatToCook"
DIR="${APPLICATIONS_DIR:-/Applications}"
APP="$DIR/What to Cook.app"
DRY=0
case "$1" in
  "") ;;
  --dry-run) DRY=1 ;;
  *) echo "usage: scripts/install-mac.sh [--dry-run]" >&2; exit 1 ;;
esac
[[ $# -le 1 ]] || { echo "usage: scripts/install-mac.sh [--dry-run]" >&2; exit 1; }

bundle_id() { [[ -f "$1/Contents/Info.plist" ]] && /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true; }

HERE=""
if [[ -e "$APP" || -L "$APP" ]]; then
  HERE="$(bundle_id "$APP")"
  if [[ "$HERE" != "$ID" ]]; then
    echo "Another app is at $APP (bundle id '${HERE:-none}'). It is not What to Cook; remove or move it first." >&2
    exit 1
  fi
fi

if (( DRY )); then
  echo "dry run: nothing is built, quit or copied"
  echo "target: $APP"
  if [[ -z "$HERE" ]]; then echo "at the target: nothing; it would install"
  else echo "at the target: this app ($HERE); it would quit it if it runs and replace it"; fi
  exit 0
fi

xcodegen generate >/dev/null
xcodebuild -project WhatToCook.xcodeproj -scheme WhatToCook -configuration Release \
  -destination 'platform=macOS' -derivedDataPath build build | grep -E "error|BUILD (SUCCEEDED|FAILED)"
# "is running" never launches the app; a plain quit could start it (or the Debug build) to quit it.
# Exit status of osascript is checked: a failed check is "cannot tell", never "not running".
running() {
  local out
  # An id LaunchServices does not know (first install on a clean Mac) fails with -1728: not running.
  out="$(osascript -e "application id \"$ID\" is running" 2>&1)" || {
    [[ "$out" == *"-1728"* ]] && return 1
    echo "Cannot tell if What to Cook runs (osascript failed). Nothing was changed." >&2; exit 1; }
  [[ "$out" == "true" ]]
}
# Nothing installed at the target: no copy of this app to quit, so skip the check.
if [[ -n "$HERE" ]] && running; then
  osascript -e "tell application id \"$ID\" to quit" 2>/dev/null || true
  for _ in {1..20}; do running || break; sleep 0.5; done
  if running; then
    echo "What to Cook is still running after 10 s. Quit it and run this script again. Nothing was changed." >&2
    exit 1
  fi
fi
# Copy first, then swap with the old copy kept aside until the new one is in place.
rm -rf "$APP.new" "$APP.old"
if ! ditto build/Build/Products/Release/WhatToCook.app "$APP.new"; then
  rm -rf "$APP.new"
  echo "The copy failed. Nothing was changed." >&2
  exit 1
fi
if [[ -e "$APP" || -L "$APP" ]]; then
  mv "$APP" "$APP.old" || { rm -rf "$APP.new"; echo "Could not move the installed app aside. Nothing was changed." >&2; exit 1; }
fi
if ! mv "$APP.new" "$APP"; then
  [[ -e "$APP.old" ]] && mv "$APP.old" "$APP"
  rm -rf "$APP.new"
  echo "Could not put the new app in place; the old app was put back." >&2
  exit 1
fi
rm -rf "$APP.old"
# ditto keeps the build's dates, so Finder and the Dock can keep a stale (blank) icon for the replaced bundle:
# give the bundle a new date and register it again with LaunchServices.
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true
echo "installed $APP"
