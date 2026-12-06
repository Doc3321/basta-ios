#!/usr/bin/env bash
# App Store screenshots of Epona Business (Basta AI) on a Mac with Xcode 26.
# Handoff: docs/runbooks/ios-release-handoff.md. Normal path, from the repository root:
#
#   apps/ios/scripts/capture-store-screenshots.sh
#
# What it does:
#   1. Preflight: macOS, Xcode 26+, an iOS 26+ simulator runtime, the device types Apple's sizes
#      need, XcodeGen, python3, disk. Anything missing is printed with the exact fix. `--preflight`
#      stops here.
#   2. Plans the display classes from the app's device families (iPhone + iPad = iPhone 6.3"
#      required, iPhone 6.9" recommended, iPad 13" required) and prints device, locale and pixels.
#   3. Builds the RELEASE configuration for the simulator (production API, no Debug menus),
#      unsigned: no certificates, profiles or Apple account are used.
#   4. Creates (or reuses) its OWN simulators named "Epona Store <class>"; your other simulators
#      are never booted, changed or erased. Installs and launches the app, Hebrew first.
#   5. Signs in with the App Review account (synthetic demo chain). With TEST_RUNNER_REVIEW_EMAIL /
#      _PASSWORD / _CODE exported it signs in through the UI test (values never printed);
#      otherwise it waits for you to sign in by hand once per simulator (the session persists).
#   6. Opens each screen through the app's launch arguments (-EponaTab / -EponaScreen, the same
#      routing as a push tap), captures the simulator's display as PNG, strips the alpha channel,
#      checks the pixels against Apple's accepted sizes and records it in the manifest.
#      `--interactive` (or any screen that can't be opened) asks you to open it and press Enter.
#
# Output (git-ignored): apps/ios/screenshots/runs/<UTC time>/<class>/<locale>/NN-<screen>.png with
# manifest.json + manifest.md; apps/ios/screenshots/latest points at the newest run. Reruns add a
# new run folder and never delete an old one.
#
# Options:
#   --preflight            only check prerequisites
#   --interactive          you open every screen yourself, Enter captures
#   --locales "he en"      locales to capture (default: he en; Hebrew is the primary language)
#   --classes "iphone63 ipad13"  limit display classes (default: all this app needs)
#   --skip-build           reuse the last build in apps/ios/build/store-screenshots
#   --wait N               seconds to let a screen load before capturing (default 8)
#   -h, --help
#
# Never: distribution signing, a production sign-in bypass, promotional video, or another
# simulator's data. Screens are the real app with the review account's demo data.

set -euo pipefail

# ------------------------------------------------------------------ settings

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
HELPER="$SCRIPT_DIR/store_shots.py"
BUILD_DIR="$IOS_DIR/build/store-screenshots"
OUT_ROOT="$IOS_DIR/screenshots"
SCHEME="EponaBusiness-Screenshots"
CONFIG="Release"
BUNDLE_ID="com.eponaapp.business"   # Release EPONA_BUNDLE_ID (Config/Release.xcconfig)
SIM_PREFIX="Epona Store"
PLISTBUDDY="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"

LOCALES="he en"
ONLY_CLASSES=""
INTERACTIVE=0
PREFLIGHT_ONLY=0
SKIP_BUILD=0
WAIT=8

# Store screens, strongest first: order|file|how to open|what the operator should see.
# tab:<AppTab raw value> (MainTabView) or screen:<office path> (DeepLink.route(forWebPath:)).
SHOTS=(
  "1|01-today|tab:today|Home / control center: today's revenue, cash-Bit-PayBox cards, live stands"
  "2|02-sale|tab:sale|The till (רישום מכירה) with product tiles"
  "3|03-stock|tab:stock|Stock: units left per stand and when each runs out"
  "4|04-transfers|screen:/ops/transfers|Transfers between stands with the smart suggestion"
  "5|05-day-end|screen:/ops/day-end|End of Day (סגירת יום) report and checklist"
)

while [ $# -gt 0 ]; do
  case "$1" in
    --preflight) PREFLIGHT_ONLY=1 ;;
    --interactive) INTERACTIVE=1 ;;
    --locales) LOCALES="$2"; shift ;;
    --classes) ONLY_CLASSES="$2"; shift ;;
    --skip-build) SKIP_BUILD=1 ;;
    --wait) WAIT="$2"; shift ;;
    -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)"; exit 2 ;;
  esac
  shift
done

say() { printf '\n▸ %s\n' "$*"; }
ok() { printf '  ✓ %s\n' "$*"; }
bad() { printf '  ✗ %s\n' "$*"; }
fix() { printf '      fix: %s\n' "$*"; }

TMP="$(mktemp -d "${TMPDIR:-/tmp}/epona-shots.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# ------------------------------------------------------------------ 1. preflight

say "Preflight"
missing=0

if [ "$(uname -s)" != "Darwin" ]; then
  bad "This needs macOS with Xcode (found $(uname -s))."
  fix "Run it on the Mac. On Windows/Linux only the checks in docs/runbooks/ios-release-handoff.md run."
  exit 1
fi
ok "macOS $(sw_vers -productVersion)"

XCODE_VER=""
if xcodebuild -version >/dev/null 2>&1; then
  XCODE_VER="$(xcodebuild -version | awk 'NR==1{print $2}')"
  major="${XCODE_VER%%.*}"
  if [ "$major" -ge 26 ] 2>/dev/null; then
    ok "Xcode $XCODE_VER ($(xcode-select -p))"
  else
    bad "Xcode $XCODE_VER is selected; the app needs Xcode 26+ (iOS 26 SDK)."
    fix "Install Xcode 26 from the App Store, then: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
    missing=1
  fi
else
  bad "xcodebuild doesn't run (no full Xcode selected, or the license isn't accepted)."
  fix "Install Xcode 26, then: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept && xcodebuild -runFirstLaunch"
  missing=1
fi

if command -v python3 >/dev/null 2>&1 && python3 -c 'import json,zlib' 2>/dev/null; then
  ok "python3 $(python3 -c 'import platform; print(platform.python_version())')"
else
  bad "python3 is missing."
  fix "xcode-select --install   (Command Line Tools include python3)"
  missing=1
fi

if command -v xcodegen >/dev/null 2>&1; then
  ok "XcodeGen $(xcodegen --version 2>/dev/null | awk '{print $NF}')"
else
  bad "XcodeGen is missing (the .xcodeproj is generated from apps/ios/project.yml)."
  if command -v brew >/dev/null 2>&1; then
    fix "brew install xcodegen"
  else
    fix "Install Homebrew (https://brew.sh), then: brew install xcodegen"
  fi
  missing=1
fi

free_gb="$(df -g "$IOS_DIR" | awk 'NR==2{print $4}')"
if [ "${free_gb:-0}" -ge 15 ]; then
  ok "${free_gb} GB free"
else
  bad "Only ${free_gb:-?} GB free; the build and three simulators need about 15 GB."
  fix "Free space (e.g. Xcode → Settings → Components → delete old simulator runtimes you don't need)."
  missing=1
fi

# Device families from the project spec (confirmed again from the built Info.plist below).
FAMILIES="$(awk -F: '/TARGETED_DEVICE_FAMILY/{print $2; exit}' "$IOS_DIR/project.yml" | tr -d ' "')"
[ -n "$FAMILIES" ] || FAMILIES="1"
CLASSES="$(python3 "$HELPER" plan --families "$FAMILIES")"
if [ -n "$ONLY_CLASSES" ]; then CLASSES="$ONLY_CLASSES"; fi
ok "Device families $FAMILIES → display classes: $CLASSES"

if [ "$missing" = 0 ] || xcrun simctl help >/dev/null 2>&1; then
  xcrun simctl list -j >"$TMP/simctl.json" 2>/dev/null || echo '{}' >"$TMP/simctl.json"
  if python3 "$HELPER" pick --simctl "$TMP/simctl.json" --classes "$CLASSES" >"$TMP/pick.json" 2>"$TMP/pick.err"; then
    ok "Simulator runtime: $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runtime"]["name"])' "$TMP/pick.json")"
    for cls in $CLASSES; do
      dev="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))[sys.argv[2]]; print(d["device"] if d else "")' "$TMP/pick.json" "$cls")"
      if [ -n "$dev" ]; then
        ok "$cls: $dev"
      else
        bad "$cls: no simulator device type for this display class in the newest iOS runtime."
        fix "Xcode → Settings → Components → install the latest iOS 26 simulator (it brings iPhone 17 Pro / Pro Max and iPad Pro 13-inch)."
        missing=1
      fi
    done
  else
    bad "No iOS 26+ simulator runtime is installed."
    fix "xcodebuild -downloadPlatform iOS   (or Xcode → Settings → Components → iOS 26)"
    missing=1
  fi
fi

if [ -n "${TEST_RUNNER_REVIEW_EMAIL:-}" ] && [ -n "${TEST_RUNNER_REVIEW_PASSWORD:-}" ] && [ -n "${TEST_RUNNER_REVIEW_CODE:-}" ]; then
  AUTO_SIGN_IN=1
  ok "Review account in the environment (values not shown): automatic sign-in"
else
  AUTO_SIGN_IN=0
  ok "No review account in the environment: you'll sign in by hand once per simulator"
  printf '      (optional: export TEST_RUNNER_REVIEW_EMAIL, TEST_RUNNER_REVIEW_PASSWORD, TEST_RUNNER_REVIEW_CODE)\n'
fi

if [ "$missing" != 0 ]; then
  echo
  echo "Preflight failed: fix the ✗ lines above and run the same command again."
  exit 1
fi
if [ "$PREFLIGHT_ONLY" = 1 ]; then
  echo; echo "Preflight passed."; exit 0
fi

# ------------------------------------------------------------------ 2. plan

say "Plan (sizes from Apple's screenshot specifications)"
printf '  %-10s %-24s %-8s %-11s %s\n' CLASS DEVICE LOCALES PIXELS NEED
for cls in $CLASSES; do
  python3 - "$TMP/pick.json" "$cls" "$LOCALES" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))[sys.argv[2]]
need = "required" if d["required"] else "recommended"
print(f"  {sys.argv[2]:<10} {d['device']:<24} {sys.argv[3]:<8} {d['expected']:<11} {need} (accepted: {', '.join(d['accepted'])})")
PY
done
printf '  Screens:\n'
for shot in "${SHOTS[@]}"; do
  IFS='|' read -r order file _ what <<<"$shot"
  printf '    %s. %s: %s\n' "$order" "$file" "$what"
done

# ------------------------------------------------------------------ 3. build (Release, simulator, unsigned)

APP="$BUILD_DIR/Build/Products/$CONFIG-iphonesimulator/EponaBusiness.app"
SIGN=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" "DEVELOPMENT_TEAM=" "PROVISIONING_PROFILE_SPECIFIER=")
if [ "$SKIP_BUILD" = 1 ] && [ -d "$APP" ]; then
  say "Reusing the last build ($APP)"
else
  say "Building $CONFIG for the simulator (unsigned; 5–15 minutes the first time)"
  (cd "$IOS_DIR" && xcodegen generate --quiet)
  log="$BUILD_DIR/build.log"; mkdir -p "$BUILD_DIR"
  if ! (cd "$IOS_DIR" && xcodebuild -project EponaBusiness.xcodeproj -scheme "$SCHEME" \
        -configuration "$CONFIG" -destination "generic/platform=iOS Simulator" \
        -derivedDataPath "$BUILD_DIR" "${SIGN[@]}" build-for-testing >"$log" 2>&1); then
    grep -E "error:|BUILD FAILED|TEST BUILD FAILED" "$log" | head -30 || true
    echo "Build failed. Full log: $log"
    exit 1
  fi
fi
[ -d "$APP" ] || { echo "No app at $APP"; exit 1; }
built_families="$("$PLISTBUDDY" -c 'Print :UIDeviceFamily' "$APP/Info.plist" 2>/dev/null | grep -Eo '[0-9]+' | paste -sd, - || true)"
ok "Built $("$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$APP/Info.plist") ($("$PLISTBUDDY" -c 'Print :CFBundleIdentifier' "$APP/Info.plist")), UIDeviceFamily: ${built_families%,}"
if [ -z "$ONLY_CLASSES" ]; then
  planned="$(python3 "$HELPER" plan --families "${built_families:-$FAMILIES}")"
  if [ "$planned" != "$CLASSES" ]; then
    echo "  The built app's device families ($built_families) need: $planned. Using that."
    CLASSES="$planned"
  fi
fi
REQUIRED_CLASSES="$(python3 "$HELPER" plan --families "${built_families:-$FAMILIES}" --required-only)"

# ------------------------------------------------------------------ 4–6. per display class

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)"
RUN="$OUT_ROOT/runs/$RUN_ID"
mkdir -p "$RUN"
: >"$RUN/manifest.jsonl"

launch_args() {   # locale -> launch arguments
  case "$1" in
    he) echo "-AppleLanguages (he) -AppleLocale he_IL -EponaStoreShots YES" ;;
    en) echo "-AppleLanguages (en) -AppleLocale en_IL -EponaStoreShots YES" ;;
    *) echo "-AppleLanguages ($1) -EponaStoreShots YES" ;;
  esac
}

prompt_enter() {  # message -> 0 capture, 1 skip
  local answer
  printf '%s\n' "$1"
  read -r -p "    Enter = capture, s = skip: " answer </dev/tty
  [ "$answer" != "s" ]
}

for cls in $CLASSES; do
  IFS=$'\t' read -r device devicetype expected < <(python3 - "$TMP/pick.json" "$cls" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))[sys.argv[2]]
print(d["device"], d["devicetype"], d["expected"], sep="\t")
PY
)
  runtime_id="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["runtime"]["identifier"])' "$TMP/pick.json")"
  sim_name="$SIM_PREFIX $cls"

  say "$device → \"$sim_name\" (expected ${expected})"
  xcrun simctl list -j >"$TMP/simctl.json"
  if udid="$(python3 "$HELPER" find-device --simctl "$TMP/simctl.json" --name "$sim_name")"; then
    ok "Reusing this script's simulator $udid"
  else
    udid="$(xcrun simctl create "$sim_name" "$devicetype" "$runtime_id")"
    ok "Created a dedicated simulator $udid"
  fi

  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  open -a Simulator --args -CurrentDeviceUDID "$udid" || true
  xcrun simctl ui "$udid" appearance light
  xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$APP"
  ok "Installed the $CONFIG build"

  # Sign in once per simulator; the session stays in this simulator's Keychain.
  xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
  if [ "$AUTO_SIGN_IN" = 1 ]; then
    printf '  Signing in with the review account…\n'
    if (cd "$IOS_DIR" && xcodebuild -project EponaBusiness.xcodeproj -scheme "$SCHEME" \
          -configuration "$CONFIG" -destination "id=$udid" -derivedDataPath "$BUILD_DIR" "${SIGN[@]}" \
          -only-testing:EponaBusinessUITests/EponaBusinessUITests/testSignInForScreenshots \
          test-without-building >"$RUN/signin-$cls.log" 2>&1); then
      ok "Signed in"
      rm -f "$RUN/signin-$cls.log"
    else
      bad "Automatic sign-in failed (log without secrets: $RUN/signin-$cls.log). Falling back to manual."
      # shellcheck disable=SC2046
      xcrun simctl launch "$udid" "$BUNDLE_ID" $(launch_args he) >/dev/null
      prompt_enter "  Sign in with the review account in the \"$sim_name\" window, wait for the home screen." || true
    fi
  else
    # shellcheck disable=SC2046
    xcrun simctl launch "$udid" "$BUNDLE_ID" $(launch_args he) >/dev/null
    prompt_enter "  In the \"$sim_name\" window: sign in with the App Review account (demo data loaded),
    dismiss the 'turn on alerts' card with 'later', wait for the home screen. Already signed in? Just Enter." || true
  fi

  for loc in $LOCALES; do
    dir="$RUN/$cls/$loc"; mkdir -p "$dir"
    for shot in "${SHOTS[@]}"; do
      IFS='|' read -r order file target what <<<"$shot"
      case "$target" in
        tab:*) nav="-EponaTab ${target#tab:}" ;;
        screen:*) nav="-EponaScreen ${target#screen:}" ;;
      esac
      xcrun simctl terminate "$udid" "$BUNDLE_ID" 2>/dev/null || true
      capture=1
      # shellcheck disable=SC2046,SC2086
      if [ "$INTERACTIVE" = 1 ]; then
        xcrun simctl launch "$udid" "$BUNDLE_ID" $(launch_args "$loc") >/dev/null || true
        prompt_enter "  [$cls/$loc] Open: $what" || capture=0
      elif ! xcrun simctl launch "$udid" "$BUNDLE_ID" $(launch_args "$loc") $nav >/dev/null; then
        bad "Couldn't launch with $nav"
        xcrun simctl launch "$udid" "$BUNDLE_ID" $(launch_args "$loc") >/dev/null || true
        prompt_enter "  [$cls/$loc] Open by hand: $what" || capture=0
      else
        sleep "$WAIT"
      fi
      if [ "$capture" = 0 ]; then
        printf '  – skipped %s\n' "$file"; continue
      fi
      png="$dir/$file.png"
      xcrun simctl io "$udid" screenshot --type=png --mask=ignored "$png" >/dev/null 2>&1 \
        || xcrun simctl io "$udid" screenshot --type=png "$png" >/dev/null
      python3 "$HELPER" flatten "$png" >/dev/null
      if python3 "$HELPER" add --run "$RUN" --order "$order" --screen "$what" --locale "$loc" \
           --cls "$cls" --device "$device" --file "$png"; then
        ok "$cls/$loc/$file.png ($(python3 "$HELPER" png-info "$png" | awk '{print $1"x"$2}'))"
      else
        bad "$file.png has the wrong size; kept for inspection, not in the manifest"
      fi
    done
  done
  xcrun simctl status_bar "$udid" clear || true
  xcrun simctl shutdown "$udid" 2>/dev/null || true
done

# ------------------------------------------------------------------ manifest

say "Manifest"
ln -sfn "runs/$RUN_ID" "$OUT_ROOT/latest"
expect=""
for c in $REQUIRED_CLASSES; do
  case " $CLASSES " in *" $c "*) expect="$expect $c" ;; esac
done
if python3 "$HELPER" manifest --run "$RUN" --expect "$expect"; then
  ok "$RUN/manifest.md"
else
  bad "The manifest is missing a display class Apple requires; rerun for it (--classes \"$REQUIRED_CLASSES\")."
  exit 1
fi
cat <<EOF

Done. Screenshots: $RUN
       (also: $OUT_ROOT/latest)
Before uploading, look at every image: the right screen, Hebrew right-to-left in he/, no error
banner, no real customer or personal data, no system alert. Upload the PNGs per display class
and locale in App Store Connect → the app → iOS version → Previews and Screenshots.
EOF
open "$RUN" 2>/dev/null || true
