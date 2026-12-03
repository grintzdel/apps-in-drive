#!/bin/bash
set -euo pipefail

usage() {
  cat <<USAGE
Usage: test.sh [<folder holding an image/ sparsebundle folder>]

Mounts the folder through the passthrough FSKit module, attaches its image with hdiutil the way apps-in-drive does
(read-only bands, shadow file on this Mac), and compares read speed with the same image attached directly.
Without a folder it makes a 2 GB test image in a temporary folder first.
USAGE
}
[ "${1:-}" = -h ] && { usage; exit 0; }

WORK=$(mktemp -d)
SRC=${1:-$WORK/src}
MNT=$WORK/mnt
mkdir -p "$MNT"
cleanup() {
  for d in "$WORK"/direct "$WORK"/fskit; do hdiutil detach -quiet "$d" 2>/dev/null || true; done
  umount "$MNT" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

if [ -z "${1:-}" ]; then
  mkdir -p "$SRC/image"
  hdiutil create -quiet -size 3g -type SPARSEBUNDLE -fs APFS -volname probe "$WORK/probe"
  hdiutil attach -quiet -nobrowse -mountpoint "$WORK/fill" "$WORK/probe.sparsebundle"
  head -c 2000000000 /dev/urandom >"$WORK/fill/big.bin"
  hdiutil detach -quiet "$WORK/fill"
  cp -R "$WORK/probe.sparsebundle/." "$SRC/image/"
fi

readall() {
  local root=$1 start end bytes
  sync && purge 2>/dev/null || true
  start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  bytes=$(find "$root" -type f -print0 | xargs -0 -n 64 -P 8 cat | wc -c | tr -d ' ')
  end=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  awk -v b="$bytes" -v s="$start" -v e="$end" 'BEGIN { printf "%.0f MB in %.1f s, %.0f MB/s\n", b/1e6, e-s, b/1e6/(e-s) }'
}

echo "== direct"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$WORK/direct" "$SRC/image"
readall "$WORK/direct"
hdiutil detach -quiet "$WORK/direct"

echo "== FSKit"
mount -F -t passthrough "$SRC" "$MNT"
mount | grep " $MNT "
echo "-- Q1: hdiutil attach with a shadow file, as apps-in-drive does"
hdiutil attach -nobrowse -noverify -shadow "$WORK/probe.shadow" -mountpoint "$WORK/fskit" "$MNT/image"
echo "-- Q2: read the whole image"
readall "$WORK/fskit"
echo "-- Q3: detach, unmount, mount again"
hdiutil detach "$WORK/fskit"
umount "$MNT"
mount -F -t passthrough "$SRC" "$MNT" && echo "remount ok"
