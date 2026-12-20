#!/usr/bin/env bash
# Dry run of scripts/capture-store-screenshots.sh on Linux/CI with stub macOS tools (no Xcode):
# checks the control flow, the dedicated-simulator rule, the manifest and the size check.
# It proves nothing about the real build or simulator; that needs the Mac.
#   bash apps/ios/scripts/tests/capture_smoke.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
IOS="$(cd "$SCRIPTS/.." && pwd)"
WORK="$(mktemp -d)"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT
BIN="$WORK/bin"; mkdir -p "$BIN"
LOG="$WORK/calls.log"; : >"$LOG"
export STUB_LOG="$LOG" STUB_WORK="$WORK" STUB_HELPER="$SCRIPTS/store_shots.py"

cat >"$WORK/simctl.json" <<'JSON'
{"runtimes":[{"name":"iOS 26.1","identifier":"rt.iOS-26-1","version":"26.1","platform":"iOS","isAvailable":true}],
 "devicetypes":[{"name":"iPhone 17 Pro","identifier":"t.17pro"},{"name":"iPhone 17 Pro Max","identifier":"t.17promax"},
                {"name":"iPad Pro 13-inch (M5)","identifier":"t.ipad13"}],
 "devices":{"rt.iOS-26-1":[{"name":"iPhone 17 Pro","udid":"PERSONAL-SIM","isAvailable":true}]}}
JSON

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"; chmod +x "$BIN/$1"; }
stub uname 'echo Darwin'
stub sw_vers 'echo 26.1'
stub xcode-select 'echo /Applications/Xcode.app/Contents/Developer'
stub xcodegen 'echo "Version: 2.44.1"'
stub open 'exit 0'
stub df 'echo "Filesystem 1G-blocks Used Available"; echo "/dev/disk 500 100 400"'
# The built app reports the device families project.yml asks for (2 = iPad).
IPAD=0; grep -q "TARGETED_DEVICE_FAMILY:.*2" "$IOS/project.yml" && IPAD=1
if [ "$IPAD" = 1 ]; then FAM="    1\n    2\n"; else FAM="    1\n"; fi
stub plistbuddy "case \"\$2\" in *UIDeviceFamily*) printf \"Array {\n$FAM}\n\";; *Short*) echo 1.0.0;; *) echo com.eponaapp.business;; esac"
stub xcodebuild '
echo "xcodebuild $*" >>"$STUB_LOG"
if [ "$1" = -version ]; then echo "Xcode 26.1"; echo "Build version 17B1"; exit 0; fi
for a in "$@"; do case "$a" in build-for-testing)
  mkdir -p "$PWD/build/store-screenshots/Build/Products/Release-iphonesimulator/EponaBusiness.app";;
esac; done; exit 0'
# xcrun simctl: list from the fixture (plus created devices), screenshots as RGBA PNGs of the
# device type'"'"'s native size.
stub xcrun '
echo "xcrun $*" >>"$STUB_LOG"
[ "$1" = simctl ] || exit 0; shift
case "$1" in
  help) exit 0;;
  list) python3 - "$STUB_WORK" <<PY
import json, sys, pathlib
w = pathlib.Path(sys.argv[1]); d = json.loads((w/"simctl.json").read_text())
for line in (w/"created.txt").read_text().splitlines() if (w/"created.txt").exists() else []:
    name, udid = line.split("\t"); d["devices"]["rt.iOS-26-1"].append({"name": name, "udid": udid, "isAvailable": True})
print(json.dumps(d))
PY
  ;;
  create) udid="SIM-$(echo "$3" | tr -dc a-z0-9)"; printf "%s\t%s\n" "$2" "$udid" >>"$STUB_WORK/created.txt"; echo "$udid";;
  io) file="${@: -1}"; udid="$2"
      case "$udid" in *ipad*) w=2064; h=2752;; *promax*) w=1320; h=2868;; *) w=1206; h=2622;; esac
      python3 - "$STUB_HELPER" "$file" "$w" "$h" <<PY
import sys, struct, zlib, importlib.util
spec = importlib.util.spec_from_file_location("ss", sys.argv[1]); ss = importlib.util.module_from_spec(spec); spec.loader.exec_module(ss)
w, h = int(sys.argv[3]), int(sys.argv[4])
row = b"\x00" + bytes([30, 91, 71, 255]) * w
c = lambda t, b: struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b))
open(sys.argv[2], "wb").write(ss.PNG_SIG + c(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + c(b"IDAT", zlib.compress(row * h)) + c(b"IEND", b""))
PY
  ;;
  *) exit 0;;
esac'

# Run on a copy of apps/ios so the real screenshots/ and build/ folders are never touched.
COPY="$WORK/ios"; mkdir -p "$COPY"
cp -R "$IOS/project.yml" "$IOS/scripts" "$COPY/"
export PATH="$BIN:$PATH" PLISTBUDDY="$BIN/plistbuddy" TMPDIR="$WORK"
export TEST_RUNNER_REVIEW_EMAIL=x TEST_RUNNER_REVIEW_PASSWORD=x TEST_RUNNER_REVIEW_CODE=x

bash "$COPY/scripts/capture-store-screenshots.sh" --wait 0 >"$WORK/out.txt" 2>&1 || { cat "$WORK/out.txt"; echo "FAIL: script exited non-zero"; exit 1; }

fail() { cat "$WORK/out.txt"; echo "FAIL: $*"; exit 1; }
run="$(cd "$COPY/screenshots/latest" && pwd -P)"
[ -f "$run/manifest.json" ] || fail "no manifest"
n="$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["screenshots"]))' "$run/manifest.json")"
want=$(( IPAD ? 30 : 20 ))
[ "$n" = "$want" ] || fail "expected $want screenshots (classes × 2 locales × 5 screens), got $n"
python3 - "$run/manifest.json" "$IPAD" <<'PY' || fail "manifest content"
import json, sys
s = json.load(open(sys.argv[1]))["screenshots"]
assert s[0]["class"] == "iphone63" and s[0]["order"] == 1
ipad = sys.argv[2] == "1"
assert {x["class"] for x in s} == ({"iphone63", "iphone69"} | ({"ipad13"} if ipad else set()))
assert all(x["file"].endswith(".png") for x in s)
sizes = {(x["class"], x["width"], x["height"]) for x in s}
want = {("iphone63", 1206, 2622), ("iphone69", 1320, 2868)} | ({("ipad13", 2064, 2752)} if ipad else set())
assert sizes == want, sizes
PY
# Captured PNGs have no alpha channel left.
color="$(python3 "$SCRIPTS/store_shots.py" png-info "$run/iphone63/he/01-today.png" | awk '{print $3}')"
[ "$color" = 2 ] || fail "alpha not stripped (color type $color)"
# The personal simulator is never booted, installed to, erased or deleted.
if grep -q "PERSONAL-SIM" "$LOG"; then fail "touched the personal simulator"; fi
if grep -Eq "simctl (erase|delete)" "$LOG"; then fail "erased or deleted a simulator"; fi
grep -q 'simctl create Epona Store iphone63 t.17pro rt.iOS-26-1' "$LOG" || fail "no dedicated iPhone 6.3 simulator"
grep -q -- '-configuration Release' "$LOG" || fail "not a Release build"
if grep -Eq 'DEVELOPMENT_TEAM=[^ ]|archive|exportArchive' "$LOG"; then fail "signing/distribution used"; fi
# No review value reached the output.
grep -q "TEST_RUNNER_REVIEW_PASSWORD=" "$WORK/out.txt" && fail "secret printed"

# Second run reuses the dedicated simulators and keeps the first run.
bash "$COPY/scripts/capture-store-screenshots.sh" --wait 0 --skip-build --classes iphone63 --locales he >"$WORK/out2.txt" 2>&1 \
  || { cat "$WORK/out2.txt"; fail "rerun failed"; }
[ "$(grep -c 'simctl create' "$LOG")" = "$(( IPAD ? 3 : 2 ))" ] || fail "rerun created another simulator"
[ "$(ls "$COPY/screenshots/runs" | wc -l | tr -d ' ')" -ge 1 ] || fail "runs folder"
[ -f "$run/manifest.json" ] || fail "rerun removed the earlier run"

# Preflight alone, and a failing preflight with recovery steps.
bash "$COPY/scripts/capture-store-screenshots.sh" --preflight >"$WORK/pre.txt" 2>&1 || fail "preflight"
rm "$BIN/xcodegen"
if bash "$COPY/scripts/capture-store-screenshots.sh" --preflight >"$WORK/pre2.txt" 2>&1; then fail "preflight passed without xcodegen"; fi
grep -q "brew install xcodegen\|https://brew.sh" "$WORK/pre2.txt" || { cat "$WORK/pre2.txt"; fail "no recovery step"; }
echo "capture_smoke: OK ($n screenshots, dedicated simulators only, Release unsigned, alpha stripped)"
