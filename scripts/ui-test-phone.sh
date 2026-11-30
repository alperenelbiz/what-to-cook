#!/bin/zsh
# Runs the iPhone UI tests (scheme WhatToCookPhoneUI) in the iOS Simulator and exports their screenshots.
# Every test runs the Debug app on a temporary copy of the folder-basic fixture: never the real iCloud folder.
# Usage: scripts/ui-test-phone.sh [output dir]   (default: build/ui-phone)
# Output: <dir>/ui.xcresult, <dir>/xcodebuild.log, <dir>/shots/*.png (+ manifest.json).
set -e -o pipefail
cd "${0:A:h:h}"
OUT="${1:-build/ui-phone}"

rm -rf "$OUT/ui.xcresult" "$OUT/shots"
mkdir -p "$OUT"
xcodegen generate >/dev/null

STATUS=0
xcodebuild test -project WhatToCook.xcodeproj -scheme WhatToCookPhoneUI -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath build -resultBundlePath "$OUT/ui.xcresult" >"$OUT/xcodebuild.log" 2>&1 || STATUS=$?
grep -E "error:|Test Case .* failed" "$OUT/xcodebuild.log" | sort -u || true
grep -E "Executed [0-9]+ tests?, with" "$OUT/xcodebuild.log" | tail -1 || true
grep -E "TEST (SUCCEEDED|FAILED)" "$OUT/xcodebuild.log" || true

if [[ -d "$OUT/ui.xcresult" ]]; then
  xcrun xcresulttool export attachments --path "$OUT/ui.xcresult" --output-path "$OUT/shots" >/dev/null || true
  # One line per picture: test, attachment name, file (needs jq; without it the listing is skipped, the status stays).
  if ! command -v jq >/dev/null; then
    echo "jq not found: pictures are in $OUT/shots, listing skipped"
  else
    jq -r '.[] | .testIdentifier as $test | .attachments[]
         | select(.exportedFileName | endswith(".png"))
         | "\($test)  \(.suggestedHumanReadableName)  '"$OUT"'/shots/\(.exportedFileName)"' "$OUT/shots/manifest.json" || true
  fi
fi
exit $STATUS
