#!/bin/bash
# Usage: strings.sh [--check]: brings Localizable.xcstrings in step with the code; --check only reports the gaps.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
CATALOG="$HERE/Sources/AppsInDrive/Resources/Localizable.xcstrings"
cd "$HERE"

BUILD=(swift build --product AppsInDrive)
if swift build --help 2>/dev/null | /usr/bin/grep -q swiftbuild; then BUILD+=(--build-system swiftbuild); fi
"${BUILD[@]}" >/dev/null
LIST=$(mktemp)
WORK=$(mktemp -d)
trap 'rm -rf "$LIST" "$WORK"' EXIT

find "$HERE/.build" -name '*.stringsdata' -path '*/Debug/*' -print0 2>/dev/null |
  xargs -0 python3 -c '
import json, os, sys
root = sys.argv[1]
for path in sys.argv[2:]:
    source = json.load(open(path)).get("source", "")
    if source.startswith(root) and os.path.exists(source):
        print(path)
' "$HERE/Sources/" >"$LIST" || true

if [ ! -s "$LIST" ]; then
  echo "This Swift toolchain writes no .stringsdata files: the catalog cannot be checked here." >&2
  [ -z "${CI:-}" ] || exit 1
  exit 0
fi

ARGS=()
while IFS= read -r file; do ARGS+=(--stringsdata "$file"); done <"$LIST"
cp "$CATALOG" "$WORK/Localizable.xcstrings"
xcrun xcstringstool sync "$WORK/Localizable.xcstrings" "${ARGS[@]}"
python3 - "$WORK/Localizable.xcstrings" <<'PY'
import json, sys
path = sys.argv[1]
catalog = json.load(open(path))
catalog["strings"] = {key: value for key, value in catalog["strings"].items() if value.get("extractionState") != "stale"}
for value in catalog["strings"].values():
    value.pop("extractionState", None)
with open(path, "w") as out:
    json.dump(catalog, out, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
    out.write("\n")
PY

if [ "${1:-}" = --check ]; then
  python3 - "$CATALOG" "$WORK/Localizable.xcstrings" <<'PY'
import json, sys
committed = set(json.load(open(sys.argv[1]))["strings"])
code = set(json.load(open(sys.argv[2]))["strings"])
missing, dropped = sorted(code - committed), sorted(committed - code)
for key in missing:
    print(f"not in the catalog: {key!r}")
for key in dropped:
    print(f"no longer in the code: {key!r}")
if missing or dropped:
    print("Run macos/strings.sh, then translate what it added.")
    sys.exit(1)
PY
else
  cp "$WORK/Localizable.xcstrings" "$CATALOG"
fi
