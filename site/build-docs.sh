#!/bin/bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/site/docs}
mkdir -p "$OUT"

cd "$ROOT"
page() {
  pandoc "$1" --from gfm --to html5 --standalone --template "$ROOT/site/docs-template.html" \
    --lua-filter "$ROOT/site/links.lua" --toc --toc-depth 2 --metadata title="$2" \
    --variable "page-$3" ${4:+--variable "edit=$4"} \
    --output "$OUT/$3.html"
}

page README.md "Guide" index README.md
page docs/compatibility.md "Compatibility" compatibility docs/compatibility.md
page docs/providers.md "Storage providers" providers docs/providers.md
page SECURITY.md "Security" security SECURITY.md

if [ -n "${GH_TOKEN:-}" ]; then
  { printf '# Changelog\n\n'
    gh release list --repo grintzdel/apps-in-drive --limit 50 --json tagName --jq '.[].tagName' |
    while read -r tag; do
      gh release view "$tag" --repo grintzdel/apps-in-drive --json name,publishedAt,body \
        --jq '"## " + .name + "\n\n_" + (.publishedAt[0:10]) + "_\n\n" + .body + "\n"'
    done; } >"$OUT/changelog.md"
  page "$OUT/changelog.md" "Changelog" changelog
  rm "$OUT/changelog.md"
fi
