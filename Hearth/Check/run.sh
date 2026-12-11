#!/bin/zsh
# Hearth/Check/run.sh: compiles the house rules check with Hearth/App/HearthRules.swift and runs it (order CGH) [via Engineer].
# Order CGI [via Ultra]: also Hearth/App/HearthShelfRules.swift and Hearth/UITests/HearthHiddenTable.swift.
# Order CGJ [via Ultra]: also Hearth/App/HearthPlayRules.swift.
# Order CGK [via Ultra]: also Hearth/App/HearthSwitchRules.swift.
# Order CGL [via Engineer]: also Hearth/App/HearthHouseRules.swift.
# Order CJJ [via Engineer]: also Hearth/App/HearthFilterRules.swift.
# Order CJO [via Engineer]: also Hearth/App/Filter/HearthFiltersRules.swift.
# Order CJP [via Ultra]: also Hearth/App/Filter/HearthPlayerFiltersRules.swift.
# Order CJQ [via Engineer]: also Hearth/App/Filter/HearthWordsRules.swift.
# Order CLB [via Engineer]: also Hearth/App/HearthSeriesRules.swift.
# Order CLC [via Engineer]: also Hearth/App/HearthSeriesShelfRules.swift.
# Order CPV [via Archiver]: also Hearth/App/HearthLiveRules.swift.
# Order DAZ [via Engineer]: also Hearth/App/HearthOfflineRules.swift.
# Order DBB [via Engineer]: also Hearth/App/HearthOfflineTimerRules.swift.
# Order DBD [via Engineer]: also Hearth/App/HearthOfflineListRules.swift.
# Order DHA [via Archiver]: also Hearth/App/HearthGuideRules.swift.
# Order DQC [via Alfred seat]: also Hearth/App/HearthStopRules.swift.
# Order DHC [via Engineer]: also Hearth/App/HearthGuideGridRules.swift.
# Order FZG [via Ultra]: also Hearth/App/HearthAboutRules.swift.
# Order GKB [via Engineer]: also Hearth/App/HearthConfig.swift, and HEARTH_CONFIG names the house file the check reads
#   (XcodeConfig/House.xcconfig when it is there, else the stand-ins of House.example.xcconfig).
# Order GAO [via Engineer]: also Hearth/App/HearthNameCardRules.swift.
# Order GAQ [via Ultra]: also Hearth/App/HearthPeopleRules.swift.
# Order GAR [via Ultra]: also Hearth/App/HearthOwnRules.swift.
# Order GAS [via Ultra]: also Hearth/App/HearthOutsideShelfRules.swift.
# Order IBK [via Engineer]: also Hearth/App/HearthPictureRules.swift.
#   ~/build/HearthWatch/Hearth/Check/run.sh [user script]
# The script defaults to ~/build/HearthWatch-tools/USER-SCRIPT.md (copied from the desk by copy_to_mac.sh).
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${TMPDIR:-/tmp}/hearthcheck-$$"
xcrun swiftc -O -module-name HearthCheck "$ROOT/Hearth/App/HearthConfig.swift" "$ROOT/Hearth/App/HearthRules.swift" "$ROOT/Hearth/App/HearthShelfRules.swift" "$ROOT/Hearth/App/HearthPlayRules.swift" "$ROOT/Hearth/App/HearthSwitchRules.swift" "$ROOT/Hearth/App/HearthHouseRules.swift" "$ROOT/Hearth/App/HearthFilterRules.swift" "$ROOT/Hearth/App/Filter/HearthFiltersRules.swift" "$ROOT/Hearth/App/Filter/HearthPlayerFiltersRules.swift" "$ROOT/Hearth/App/Filter/HearthWordsRules.swift" "$ROOT/Hearth/App/HearthSeriesRules.swift" "$ROOT/Hearth/App/HearthSeriesShelfRules.swift" "$ROOT/Hearth/App/HearthLiveRules.swift" "$ROOT/Hearth/App/HearthOfflineRules.swift" "$ROOT/Hearth/App/HearthOfflineTimerRules.swift" "$ROOT/Hearth/App/HearthOfflineListRules.swift" "$ROOT/Hearth/App/HearthGuideRules.swift" "$ROOT/Hearth/App/HearthGuideGridRules.swift" "$ROOT/Hearth/App/HearthStopRules.swift" "$ROOT/Hearth/App/HearthAboutRules.swift" "$ROOT/Hearth/App/HearthNameCardRules.swift" "$ROOT/Hearth/App/HearthOutsideRules.swift" "$ROOT/Hearth/App/HearthPeopleRules.swift" "$ROOT/Hearth/App/HearthOwnRules.swift" "$ROOT/Hearth/App/HearthOutsideShelfRules.swift" "$ROOT/Hearth/App/HearthPictureRules.swift" \
  "$ROOT/Hearth/UITests/HearthHiddenTable.swift" "$ROOT/Hearth/Check/main.swift" -o "$OUT" 2>&1 \
  | grep -v "^$" || true
[ -x "$OUT" ] || { echo "the check did not compile"; exit 2; }
set +e
if [ -f "$ROOT/XcodeConfig/House.xcconfig" ]; then export HEARTH_CONFIG="$ROOT/XcodeConfig/House.xcconfig"; else export HEARTH_CONFIG="$ROOT/XcodeConfig/House.example.xcconfig"; fi
echo "house file: ${HEARTH_CONFIG##*/}"
"$OUT" "$ROOT" "${1:-$HOME/build/HearthWatch-tools/USER-SCRIPT.md}"
rc=$?
rm -f "$OUT"
exit $rc
