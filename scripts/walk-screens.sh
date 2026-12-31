#!/usr/bin/env bash
# Every main screen on a simulator, saved as pictures to look at (made-up businesses, no network:
# demo-api/replay.py answers the app). On a Mac with Xcode 26, from anywhere:
#
#   scripts/walk-screens.sh --device "iPhone SE (3rd generation)" --locale he --roles "owner worker" --out /tmp/walk
#
# Needs `127.0.0.1 app.epona.localhost` in /etc/hosts. Builds the Release app with EPONA_ENV=local.
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="iPhone 17 Pro Max"; LOCALE=he; ROLES="owner worker salon barber"; OUT="$PWD/build/walk"; AUDIT=0; PLANS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --device) DEVICE="$2"; shift ;; --locale) LOCALE="$2"; shift ;; --roles) ROLES="$2"; shift ;;
    --out) OUT="$2"; shift ;; --audit) AUDIT=1 ;; --plans) PLANS=1 ;; *) echo "Unknown option $1"; exit 2 ;;
  esac; shift
done
mkdir -p "$OUT"; DD="$PWD/build/walk-dd"
SIGN=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" "DEVELOPMENT_TEAM=" "PROVISIONING_PROFILE_SPECIFIER=" EPONA_ENV=local)
runtime="$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and x["platform"]=="iOS"]; print(sorted(r,key=lambda x:[int(n) for n in x["version"].split(".")])[-1]["identifier"])')"
udid="$(xcrun simctl create "Basta walk" "$DEVICE" "$runtime")"
trap 'xcrun simctl delete "$udid" >/dev/null 2>&1 || true; kill "${REPLAY:-0}" 2>/dev/null || true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
python3 demo-api/replay.py --misses "$OUT/misses.txt" & REPLAY=$!
xcodegen generate --quiet
xcodebuild -project EponaBusiness.xcodeproj -scheme EponaBusiness-Screenshots -configuration Release \
  -destination "id=$udid" -derivedDataPath "$DD" "${SIGN[@]}" build-for-testing >"$OUT/build.log" 2>&1 \
  || { grep -E "error:|FAILED" "$OUT/build.log" | sort -u | head -40; exit 1; }
rc=0
walk() {  # role, signed in, test names…
  local role="$1" inside="$2"; shift 2; local only=()
  for t in "$@"; do only+=("-only-testing:EponaBusinessUITests/ScreenWalkTests/$t"); done
  curl -sf -X POST localhost:3000/__role -d "{\"role\":\"$role\",\"signed_in\":$inside}" >/dev/null
  xcrun simctl uninstall "$udid" com.eponaapp.business 2>/dev/null || true
  xcrun simctl keychain "$udid" reset 2>/dev/null || true
  TEST_RUNNER_WALK_ROLE="$role" TEST_RUNNER_WALK_LOCALE="$LOCALE" TEST_RUNNER_WALK_DIR="$OUT" \
    xcodebuild -project EponaBusiness.xcodeproj -scheme EponaBusiness-Screenshots -configuration Release \
    -destination "id=$udid" -derivedDataPath "$DD" "${SIGN[@]}" "${only[@]}" test-without-building \
    >"$OUT/$role-$LOCALE-$1.log" 2>&1 || { rc=1; grep -E "error:" "$OUT/$role-$LOCALE-$1.log" | head -20; }
}
for role in $ROLES; do
  walk "$role" true testScreens testMenus testFlows
  [ "$role" = owner ] && walk owner false testSignIn
  [ "$AUDIT" = 1 ] && walk "$role" true testAudit
done
if [ "$PLANS" = 1 ]; then  # buying the business's plan from a local App Store
  TEST_RUNNER_WALK_PLANS=1 TEST_RUNNER_WALK_LOCALE="$LOCALE" TEST_RUNNER_WALK_DIR="$OUT" \
    xcodebuild -project EponaBusiness.xcodeproj -scheme EponaBusiness-Screenshots -configuration Release \
    -destination "id=$udid" -derivedDataPath "$DD" "${SIGN[@]}" \
    -only-testing:EponaBusinessUITests/PlanScreenTests test-without-building \
    >"$OUT/plans-$LOCALE.log" 2>&1 || { rc=1; grep -E "error:" "$OUT/plans-$LOCALE.log" | head -20; }
fi
ls "$OUT"/*-"$LOCALE" | wc -l
[ -f "$OUT/misses.txt" ] && sort "$OUT/misses.txt" | uniq -c | sort -rn | head -60
exit $rc
