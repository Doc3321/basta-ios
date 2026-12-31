#!/bin/bash
# An unsigned archive carries no entitlements, and the export copies them from the archive's signature. This gives the
# app an ad-hoc signature with its Release entitlements; the export replaces it with Apple's distribution signature.
set -euo pipefail
APP=$(ls -d "$1"/Products/Applications/*.app)
if [ -d "$APP/PlugIns" ]; then echo "::error::An extension has no known entitlements"; exit 1; fi
OUT="$RUNNER_TEMP/entitlements.plist"
sed 's/\$(APS_ENVIRONMENT)/production/g' App/EponaBusiness.entitlements > "$OUT"
plutil -lint "$OUT"
if grep -q '\$(' "$OUT"; then echo "::error::Unexpanded variable in the entitlements"; exit 1; fi
if [ -d "$APP/Frameworks" ]; then for f in "$APP"/Frameworks/*; do codesign --force --sign - "$f"; done; fi
codesign --force --sign - --entitlements "$OUT" --generate-entitlement-der "$APP"
SIGNED="$(codesign -d --entitlements - "$APP" 2>/dev/null)"
for key in aps-environment com.apple.developer.applesignin com.apple.developer.associated-domains; do
  grep -q "$key" <<<"$SIGNED" || { echo "::error::$key is missing after signing"; exit 1; }
done
