#!/usr/bin/env bash
# Compile and test apps/ios/EponaKit on Linux (no Xcode here). Copies the package to a scratch
# dir and patches only what Linux lacks: FoundationNetworking, CryptoKit -> swift-crypto, and the
# Linux-only URLSessionConfiguration gap. The repo itself is never modified.
#   apps/ios/scripts/linux-check.sh [build|test] [repo-root]
# Needs a Swift 6.2 toolchain for Linux (swift.org; set SWIFT_BIN to its usr/bin if not on PATH).
# The App target (SwiftUI) still needs Xcode; `swiftc -parse $(find apps/ios/App -name "*.swift")`
# at least catches syntax errors there.
set -euo pipefail
MODE="${1:-test}"
ROOT="${2:-$(cd "$(dirname "$0")/../../.." && pwd)}"
SWIFT_BIN="${SWIFT_BIN:-$(dirname "$(command -v swift 2>/dev/null || echo /usr/bin/swift)")}"
export PATH="$SWIFT_BIN:$PATH"
WORK="${TMPDIR:-/tmp}/eponakit-linux/"$(echo "$ROOT" | md5sum | cut -c1-8)
mkdir -p "$WORK"
PKG="$WORK/apps/ios/EponaKit"
mkdir -p "$PKG" "$WORK/packages" && find "$PKG" -mindepth 1 -maxdepth 1 ! -name .build -exec rm -rf {} + && (cd "$ROOT/apps/ios/EponaKit" && tar cf - --exclude=.build .) | (cd "$PKG" && tar xf -)
ln -sfn "$ROOT/packages/api-client" "$WORK/packages/api-client"   # SpecConformanceTests reads the spec relative to the repo
cd "$PKG"

python3 - <<'EOF'
import re, pathlib
pkg = pathlib.Path(".")
manifest = pkg / "Package.swift"
m = manifest.read_text()
m = m.replace('    targets: [', '    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")],\n    targets: [', 1)
m = m.replace('name: "EponaKit",\n            path: "Sources/EponaKit",', 'name: "EponaKit",\n            dependencies: [.product(name: "Crypto", package: "swift-crypto")],\n            path: "Sources/EponaKit",')
m = m.replace('dependencies: ["EponaKit"],', 'dependencies: ["EponaKit", .product(name: "Crypto", package: "swift-crypto")],')
manifest.write_text(m)
for f in list(pkg.glob("Sources/**/*.swift")) + list(pkg.glob("Tests/**/*.swift")):
    s = f.read_text()
    s2 = s.replace("import CryptoKit", "import Crypto")
    if "URLSession" in s2 or "URLRequest" in s2 or "HTTPURLResponse" in s2 or "HTTPCookie" in s2 or "URLResponse" in s2:
        s2 = "#if canImport(FoundationNetworking)\nimport FoundationNetworking\n#endif\n" + s2
    if s2 != s:
        f.write_text(s2)
ac = pkg / "Sources/EponaKit/API/APIClient.swift"
ac.write_text(ac.read_text().replace("config.waitsForConnectivity = false", "// waitsForConnectivity: get-only on Linux"))
oq = pkg / "Sources/EponaKit/Offline/OfflineQueue.swift"
oq.write_text(oq.read_text().replace("public struct QueueCipher: Sendable", "public struct QueueCipher: @unchecked Sendable"))  # swift-crypto's SymmetricKey isn't Sendable
EOF

if [ "$MODE" = build ]; then
  swift build 2>&1 | grep -E "error:|warning: unre|Compiling|Build complete|Build of" | grep -v "^\[" | tail -80
else
  swift build --build-tests -Xlinker --allow-shlib-undefined 2>&1 | grep -E "error:|Build complete" | tail -80
  swift test --skip-build -Xlinker --allow-shlib-undefined 2>&1 | grep -E "error|failed|Executed|Test Suite 'All tests'|✘|issue|Test run with" | tail -80
fi
