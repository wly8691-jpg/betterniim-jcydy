#!/bin/bash
# Line coverage, from the two runs that produce it.
#
#   swift test        the libraries, against the in-process printer simulator
#   xcodebuild test   the views, by driving the real app in a simulator
#
# These are reported separately and deliberately. They are built for different
# platforms — one for macOS, one for the iOS simulator — so their profiles
# cannot be merged: llvm-profdata rejects them with a counter mismatch, because
# the same function has a different shape in each binary. A merged number here
# would be a number that could not be produced.
#
# It is not much of a loss, because each run measures the layer it exercises. A
# SwiftUI view body is only ever run by the UI tests, and everything below the
# views is only ever run by the package tests.
#
#   Tools/coverage.sh [--unit-only]
set -euo pipefail

cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

UNIT_ONLY=0
[[ "${1:-}" == "--unit-only" ]] && UNIT_ONLY=1

report() {
  local label="$1" profile="$2"
  shift 2
  xcrun llvm-cov export \
    -instr-profile "$profile" \
    "$@" \
    -ignore-filename-regex='Tests/|\.build/|Tools/|DerivedData/' \
    --summary-only > "$WORK/coverage.json" 2>/dev/null

  python3 - "$WORK/coverage.json" "$label" <<'PY'
import collections, json, pathlib, sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text())
label = sys.argv[2]
by_target = collections.defaultdict(lambda: [0, 0])

for entry in data["data"][0]["files"]:
    path = entry["filename"]
    if "/Sources/" not in path:
        continue
    target = path.split("/Sources/", 1)[1].split("/", 1)[0]
    lines = entry["summary"]["lines"]
    by_target[target][0] += lines["covered"]
    by_target[target][1] += lines["count"]

print(f"\n{label}")
print("-" * 46)
covered = total = 0
for target, (c, t) in sorted(by_target.items()):
    if not t:
        continue
    print(f"  {target:<22} {t:>6} lines  {100 * c / t:5.1f}%")
    covered += c
    total += t
if total:
    print(f"  {'':<22} {total:>6} lines  {100 * covered / total:5.1f}%")
PY
}

echo "==> Package tests"
swift test --enable-code-coverage >/dev/null
report "Libraries, by the package tests" \
  ".build/arm64-apple-macosx/debug/codecov/default.profdata" \
  -object ".build/arm64-apple-macosx/debug/BetterNiimPackageTests.xctest/Contents/MacOS/BetterNiimPackageTests"

if [[ "$UNIT_ONLY" -eq 1 ]]; then
  exit 0
fi

echo
echo "==> UI tests"
DD="$WORK/dd"
xcodebuild test \
  -project App/BetterNiim.xcodeproj \
  -scheme BetterNiim \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath "$DD" \
  -enableCodeCoverage YES \
  CODE_SIGNING_ALLOWED=NO >/dev/null

# Newest wins: there is one profile directory per device the scheme has run on.
UI_PROFILE="$(find "$DD" -name "Coverage.profdata" -exec stat -f '%m %N' {} + 2>/dev/null \
  | sort -rn | head -1 | cut -d' ' -f2- || true)"
# The debug dylib, not the app stub: with a debug build the code lives there and
# the stub carries no coverage data at all.
UI_BINARY="$(find "$DD/Build/Products" -name "BetterNiim.debug.dylib" 2>/dev/null | head -1 || true)"

if [[ -z "$UI_PROFILE" || -z "$UI_BINARY" ]]; then
  echo "    (no UI coverage profile found)"
  exit 0
fi

report "Views, by the UI tests" "$UI_PROFILE" -object "$UI_BINARY"
