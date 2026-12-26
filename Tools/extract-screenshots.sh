#!/bin/bash
# Pull the named screenshots out of a UI-test result bundle.
#
# The screenshots in docs/ are produced by the UI tests rather than taken by
# hand, so a screen cannot change without a test either updating or failing.
#
#   Tools/extract-screenshots.sh <result-bundle> <output-dir>
set -euo pipefail

BUNDLE="${1:?usage: extract-screenshots.sh <result-bundle> <output-dir>}"
OUT="${2:?usage: extract-screenshots.sh <result-bundle> <output-dir>}"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

xcrun xcresulttool export attachments --path "$BUNDLE" --output-path "$STAGING" >/dev/null
mkdir -p "$OUT"

python3 - "$STAGING" "$OUT" <<'PY'
import json, pathlib, re, shutil, sys

staging, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
manifest = json.loads((staging / "manifest.json").read_text())
copied = 0

def walk(node):
    global copied
    if isinstance(node, dict):
        for attachment in node.get("attachments", []) or []:
            name = attachment.get("suggestedHumanReadableName") or ""
            source = attachment.get("exportedFileName")
            # Only the deliberately named captures; the runner also attaches
            # diagnostics and a screen recording.
            # The runner appends its own suffix, e.g.
            # "03-templates_0_<uuid>.png"; keep the part the test named.
            match = re.match(r"^(\d\d-[a-z-]+)(?:_\d+_[0-9A-F-]+)?\.png$", name)
            if source and source.endswith(".png") and match:
                shutil.copy(staging / source, out / f"{match.group(1)}.png")
                copied += 1
        for value in node.values():
            walk(value)
    elif isinstance(node, list):
        for value in node:
            walk(value)

walk(manifest)
print(f"{copied} screenshots -> {out}")
PY
