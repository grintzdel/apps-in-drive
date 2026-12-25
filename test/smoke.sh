#!/bin/bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BIN="$HERE/../bin/apps-in-drive"
BACKEND=${1:-folder}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/apps-in-drive-test.XXXXXX")
WORK=$(cd "$WORK" && pwd -P)
export APPS_IN_DRIVE_HOME="$WORK/home"
export LC_ALL=C LANG= APPS_IN_DRIVE_LOCK_SETTLE=0 APPS_IN_DRIVE_KEEP_PREVIOUS=1
case $BACKEND in
  folder) export APPS_IN_DRIVE_ROOT="$WORK/cloud" APPS_IN_DRIVE_REMOTE="" ;;
  rclone)
    mkdir -p "$WORK/remote" "$APPS_IN_DRIVE_HOME"
    printf 'provider=rclone\nremote=%s\ncache_max=1G\n' "$WORK/remote" >"$APPS_IN_DRIVE_HOME/drive.conf"
    unset APPS_IN_DRIVE_REMOTE APPS_IN_DRIVE_ROOT
    APPS_IN_DRIVE_ROOT="$APPS_IN_DRIVE_HOME/drive"
    ;;
  s3)
    mkdir -p "$WORK/s3/apps" "$WORK/s3/spare" "$WORK/fakebin" "$APPS_IN_DRIVE_HOME"
    printf '#!/bin/sh\necho "$*" >>"%s/keychain.log"\nexit 44\n' "$WORK" >"$WORK/fakebin/security"
    chmod +x "$WORK/fakebin/security"
    : >"$WORK/rclone.conf"
    export PATH="$WORK/fakebin:$PATH" RCLONE_CONFIG="$WORK/rclone.conf"
    export APPS_IN_DRIVE_ACCESS_KEY_ID=smoke-key APPS_IN_DRIVE_SECRET_ACCESS_KEY=smoke-secret
    unset APPS_IN_DRIVE_REMOTE APPS_IN_DRIVE_ROOT
    APPS_IN_DRIVE_ROOT="$APPS_IN_DRIVE_HOME/drive"
    ;;
  *) echo "usage: $0 [folder|rclone|s3]" >&2; exit 2 ;;
esac

cleanup() {
  mount | sed -n "s| on \($WORK/[^(]*\) (.*|\1|p" | while IFS= read -r m; do
    hdiutil detach -quiet -force "$m" 2>/dev/null || true
  done
  mount | sed -n "s|^\(/dev/disk[0-9]*\)s[0-9]* on $WORK/.*|\1|p" | while IFS= read -r d; do
    hdiutil detach -quiet -force "$d" 2>/dev/null || true
  done
  for m in "$APPS_IN_DRIVE_HOME"/mnt/*; do
    [ -d "$m" ] && hdiutil detach -quiet -force "$m" 2>/dev/null || true
  done
  for k in "$WORK"/*/state/*.lock-keeper; do
    [ -f "$k" ] && kill "$(cat "$k")" 2>/dev/null || true
  done
  [ "$BACKEND" = rclone ] && umount "$WORK/other-mac/drive" 2>/dev/null || true
  [ "$BACKEND" = rclone ] && umount "$APPS_IN_DRIVE_ROOT" 2>/dev/null || true
  for m in "$WORK"/*/lanes/* "$WORK"/*/drives/*/lanes/*; do umount -f "$m" 2>/dev/null || true; done
  pkill -f "rclone serve nfs .*--cache-dir $WORK/" 2>/dev/null || true
  for m in "$APPS_IN_DRIVE_HOME"/drives/*/drive; do umount "$m" 2>/dev/null || true; done
  [ "$BACKEND" = s3 ] && umount "$APPS_IN_DRIVE_ROOT" 2>/dev/null || true
  [ -n "${S3_PID:-}" ] && kill "$S3_PID" 2>/dev/null || true
  case "$WORK" in */apps-in-drive-test.*) rm -rf -- "$WORK" ;; esac
}
trap cleanup EXIT

pass=0
check() {
  local label=$1 log="$WORK/check.log"
  shift
  if "$@" >"$log" 2>&1; then
    pass=$((pass + 1))
    printf '  ok  %s\n' "$label"
  else
    printf 'FAIL  %s\n' "$label" >&2
    sed 's/^/      /' "$log" >&2
    exit 1
  fi
}
fails() { ! "$@" >/dev/null 2>&1; }
fails_with() {
  local expected=$1
  shift
  local errors
  errors=$(APPS_IN_DRIVE_STEPS=1 "$@" 2>&1 >/dev/null | grep '^@error ' || true)
  printf 'got: %s\n' "$errors"
  test "$({ printf '%s\n' "$errors" | grep -v '^@error engine.unexpected' || printf '%s\n' "$errors"; } | tail -n 1)" = "@error $expected"
}

make_fake_app() {
  local app="$1/Hello World.app/Contents"
  mkdir -p "$app/MacOS" "$app/Resources/lib/v1"
  cat >"$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>hello</string>
  <key>CFBundleIdentifier</key><string>io.apps-in-drive.hello</string>
  <key>CFBundleShortVersionString</key><string>1.2.3</string>
</dict></plist>
PLIST
  printf '#!/bin/sh\necho hello-from-image\n' >"$app/MacOS/hello"
  chmod 755 "$app/MacOS/hello"
  head -c 20000000 /dev/urandom >"$app/Resources/blob.bin"
  printf 'lib' >"$app/Resources/lib/v1/data"
  ln -s v1 "$app/Resources/lib/current"
  xattr -w io.apps-in-drive.test kept "$app/Resources/blob.bin"
  codesign --force --deep -s - "$1/Hello World.app"
}

stored_bands() {
  if [ "$BACKEND" = rclone ]; then
    printf '%s/remote/hello-world/image/bands' "$WORK"
  else
    printf '%s/hello-world/image/bands' "$APPS_IN_DRIVE_ROOT"
  fi
}
bands_sum() { find "$(stored_bands)" -type f -exec shasum {} + | sort | shasum; }
cached_kb() { du -sk "$APPS_IN_DRIVE_HOME/cache" 2>/dev/null | cut -f1 || echo 0; }
field_of() { "$BIN" list --porcelain | awk -F'\t' -v n="$1" '$1 == n' | cut -f"$2"; }
field() { field_of hello-world "$1"; }
stored_dir() {
  if [ "$BACKEND" = rclone ]; then printf '%s/remote/%s' "$WORK" "$1"; else printf '%s/%s' "$APPS_IN_DRIVE_ROOT" "$1"; fi
}
drive_field() { "$BIN" drive --porcelain | cut -f"$1"; }
cached_bands() { find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/$1/image/bands/*" -type f 2>/dev/null | wc -l | tr -d ' '; }
band_meta() { find "$APPS_IN_DRIVE_HOME/cache/vfsMeta" -path "*/$1/image/bands" -type d; }
uncached_band() { comm -23 <(ls "$(stored_bands)" | sort) <(ls "$(band_meta hello-world)" | sort) | head -n 1; }
saved_record() { test -f "$(band_meta hello-world)/$1" && ! grep -qE '"Rs": *null' "$(band_meta hello-world)/$1"; }
cached_outside_startup() {
  comm -23 <(find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/$1/image/bands/*" -type f 2>/dev/null | sed 's#.*/##' | sort) \
    <(sort "$(stored_dir "$1")/startup-bands" 2>/dev/null) | wc -l | tr -d ' '
}
lane_mounts() { mount | grep -cF " on $APPS_IN_DRIVE_HOME/lanes/" || true; }
drive_servers() { pgrep -f "rclone serve nfs .*--cache-dir $APPS_IN_DRIVE_HOME/cache" | wc -l | tr -d ' '; }
startup_count() { wc -l <"$(stored_dir "$1")/startup-bands" 2>/dev/null | tr -d ' ' || echo 0; }
cache_report() {
  printf 'cached %s of %s bands: %s\n' "$(cached_bands "$1")" "$total_bands" "$(cached_names "$1" | tr '\n' ' ')"
  printf 'startup list on the drive: %s\n' "$(cat -v "$(stored_dir "$1")/startup-bands" 2>/dev/null | tr '\n' ' ')"
  printf 'startup list in the cache: %s\n' \
    "$(find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/$1/startup-bands" -type f -exec cat -v {} + | tr '\n' ' ')"
  printf 'drive started at %s\n' "$(stat -f %Fm "$APPS_IN_DRIVE_HOME/state/drive.started" 2>/dev/null)"
  find "$APPS_IN_DRIVE_HOME/cache/vfsMeta" -path "*/$1/*" -type f -exec grep -HE '"(ATime|Dirty)"' {} + | sed 's#.*/##' | sort
  grep -E 'startup-bands|ERROR' "$APPS_IN_DRIVE_HOME/rclone.log" 2>/dev/null | tail -n 40 || true
}
shrunk_to_startup() {
  test "$(cached_outside_startup "$1")" = 0 -a "$(cached_bands "$1")" -lt "$total_bands" || { cache_report "$1"; false; }
}
kept_startup_list() {
  test "$(cached_outside_startup "$1")" = 0 -a "$(cached_bands "$1")" = "$(startup_count "$1")" || { cache_report "$1"; false; }
}
cached_names() { find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/$1/image/bands/*" -type f 2>/dev/null | sed 's#.*/##' | sort; }
app_cache_kb() {
  local dir
  dir=$(find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/$1/image/bands" -type d 2>/dev/null)
  if [ -n "$dir" ]; then du -sk "$dir" | cut -f1; else echo 0; fi
}
under_limit() {
  printf 'app cache %s KB, limit %s KB\n' "$(app_cache_kb "$1")" "$2"
  test "$(app_cache_kb "$1")" -le "$2"
}
all_startup_cached() {
  comm -23 <(sort "$(stored_dir "$1")/startup-bands") <(cached_names "$1")
  test -z "$(comm -23 <(sort "$(stored_dir "$1")/startup-bands") <(cached_names "$1"))"
}
all_cached() {
  local name=$1 b
  shift
  for b; do cached_names "$name" | grep -qx "$b" || { echo "$b is not cached"; return 1; }; done
}
none_cached() {
  local name=$1 b
  shift
  for b; do ! cached_names "$name" | grep -qx "$b" || { echo "$b is cached"; return 1; }; done
}
non_startup_band() { comm -23 <(ls "$(stored_bands)" | sort) <(sort "$(stored_dir hello-world)/startup-bands") | sed -n "$1p"; }
read_band() { cat "$APPS_IN_DRIVE_ROOT/hello-world/image/bands/$1" >/dev/null; }
bands_kb() {
  local dir
  dir=$(find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/hello-world/image/bands" -type d)
  (cd "$dir" && stat -f '%b' "$@") | awk '{ kb += int(($1 + 1) / 2) } END { print kb }'
}
read_blob_tail() {
  local mnt
  mnt=$("$BIN" mount hello-world)
  tail -c 3000000 "$mnt/Hello World.app/Contents/Resources/blob.bin" >/dev/null
  "$BIN" eject hello-world >/dev/null
}
status_shows_all_bands_local() {
  local i
  for i in $(seq 1 90); do
    "$BIN" status "$1" | sed -n 's#.*(\([0-9]*\)/\([0-9]*\) bands).*#\1 \2#p' | awk '$1 > 0 && $1 == $2 { ok = 1 } END { exit !ok }' &&
      return 0
    sleep 1
  done
  return 1
}

stop_first_launch_midway() {
  local log=$1 slow="$WORK/slow-bin" i
  mkdir -p "$slow"
  printf '#!/bin/sh\ncase "$*" in */image/bands/*) sleep 1 ;; esac\nexec /bin/cat "$@"\n' >"$slow/cat"
  chmod +x "$slow/cat"
  PATH="$slow:$PATH" APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_PARALLEL=1 \
    perl -e 'setpgrp(0, 0); exec @ARGV' "$BIN" mount hello-world >/dev/null 2>"$log" &
  STOPPED_PID=$!
  for i in $(seq 1 300); do
    grep -qE '^@progress done=[1-9]' "$log" && break
    sleep 0.1
  done
  kill -TERM -- "-$STOPPED_PID"
  wait "$STOPPED_PID" 2>/dev/null || true
  sleep 1
}

echo "apps-in-drive smoke test, $BACKEND backend ($WORK)"
check "no variable name runs into a non-ASCII character (bash 3.2 reads it as part of the name)" \
  sh -c '! LC_ALL=C grep -nE "\\\$[A-Za-z_][A-Za-z0-9_]*[^ -~]" "$0"' "$BIN"
mkdir -p "$WORK/src"
make_fake_app "$WORK/src"
SRC="$WORK/src/Hello World.app"

if [ "$BACKEND" = s3 ]; then
  rclone serve s3 --auth-key smoke-key,smoke-secret --addr 127.0.0.1:0 --log-file "$WORK/s3.log" "$WORK/s3" &
  S3_PID=$!
  S3_PORT=""
  for i in $(seq 1 50); do
    S3_PORT=$(sed -n 's|.*Starting s3 server on \[http://127\.0\.0\.1:\([0-9]*\)/\].*|\1|p' "$WORK/s3.log" 2>/dev/null) || true
    [ -z "$S3_PORT" ] || break
    sleep 0.2
  done
  check "the local S3 server starts" test -n "$S3_PORT"
  printf 'provider=s3\nendpoint=http://127.0.0.1:%s\nregion=us-east-1\nbucket=apps\ncache_max=1G\n' "$S3_PORT" \
    >"$APPS_IN_DRIVE_HOME/drive.conf"
  BUCKET="$WORK/s3/apps"
  "$BIN" pack "$SRC" --band-mb 1 >/dev/null
  check "pack stores the image in the S3 bucket" test -f "$BUCKET/hello-world/image/Info.plist"
  check "pack puts the fingerprint in the bucket" test -s "$BUCKET/hello-world/image.md5"
  check "the drive stays mounted after pack" sh -c 'mount | grep -qF " on $0 ("' "$APPS_IN_DRIVE_ROOT"
  check "verify reads the fingerprint from the bucket while the drive is mounted" "$BIN" verify hello-world
  rm "$BUCKET/hello-world/image.md5"
  check "verify --deep works while the drive is mounted" "$BIN" verify hello-world --deep
  check "verify --deep writes the fingerprint to the bucket" test -s "$BUCKET/hello-world/image.md5"
  check "pack checks the bucket for the name while the drive is mounted" "$BIN" pack "$SRC" --name second --band-mb 1
  s3_v0=$(cat "$BUCKET/hello-world/image.md5")
  MNT=$("$BIN" mount hello-world --writable)
  echo update >"$MNT/Hello World.app/Contents/Resources/patched"
  check "a writable session ends while the drive is mounted" "$BIN" eject hello-world
  check "verify accepts the image changed by the writable session" "$BIN" verify hello-world
  s3_v1=$(cat "$BUCKET/hello-world/image.md5")
  s3_kept() {
    local b n=0 total
    total=$(ls "$BUCKET/hello-world/image/bands" | wc -l | tr -d ' ')
    for b in $(ls "$BUCKET/hello-world/previous/image/bands"); do
      ! cmp -s "$BUCKET/hello-world/previous/image/bands/$b" "$BUCKET/hello-world/image/bands/$b" || return 1
      n=$((n + 1))
    done
    echo "$n of $total bands kept"
    test "$n" -gt 0 -a "$n" -lt $((total / 2))
  }
  check "an update session keeps the previous version in the bucket" \
    test "$(cat "$BUCKET/hello-world/previous/image.md5" 2>/dev/null)" = "$s3_v0"
  check "the previous version in the bucket holds only the blocks the update changed" s3_kept
  check "the copy made for the update session leaves the bucket" \
    test -z "$(find "$BUCKET/hello-world/previous.new" -type f 2>/dev/null)"
  bucket_sum() { find "$BUCKET/hello-world/image" -type f -exec shasum {} + | sort | shasum; }
  s3_before=$(bucket_sum)
  "$BIN" mount hello-world --writable >/dev/null
  "$BIN" eject hello-world >/dev/null 2>&1
  check "an update session that changes nothing leaves the bucket as it was" test "$(bucket_sum)" = "$s3_before"
  check "an update session that changes nothing keeps the saved version" \
    test "$(cat "$BUCKET/hello-world/previous/image.md5")" = "$s3_v0"
  check "rollback works on an S3 drive" "$BIN" rollback hello-world
  check "rollback restores the fingerprint in the bucket" test "$(cat "$BUCKET/hello-world/image.md5")" = "$s3_v0"
  check "rollback keeps the version it replaced in the bucket" \
    test "$(cat "$BUCKET/hello-world/previous/image.md5")" = "$s3_v1"
  check "verify accepts the rolled back image" "$BIN" verify hello-world
  MNT=$("$BIN" mount hello-world)
  check "the rolled back app no longer has the file the update added" fails test -e "$MNT/Hello World.app/Contents/Resources/patched"
  check "the rolled back app reads correctly" cmp -s "$SRC/Contents/Resources/blob.bin" "$MNT/Hello World.app/Contents/Resources/blob.bin"
  check "the engine finds the cache rclone keeps for an S3 drive" test "$(field 5)" -gt 19000
  "$BIN" eject hello-world >/dev/null 2>&1
  check "the keychain is not read when the keys are in the environment" fails test -s "$WORK/keychain.log"
  mkdir -p "$APPS_IN_DRIVE_HOME/drives/spare"
  printf 'provider=s3\nendpoint=http://127.0.0.1:%s\nregion=us-east-1\nbucket=spare\n' "$S3_PORT" \
    >"$APPS_IN_DRIVE_HOME/drives/spare/drive.conf"
  check "a second S3 drive gets its own rclone remote" \
    test "$("$BIN" --drive spare drive --porcelain | cut -f2)" = aid_spare:spare
  check "a second drive does not use the main drive's keys" fails "$BIN" --drive spare check
  check "a second drive looks for its keys under its own name in the keychain" \
    grep -qF -- "-a spare/access_key_id" "$WORK/keychain.log"
  check "a second drive takes its keys from its own variables" \
    env APPS_IN_DRIVE_SPARE_ACCESS_KEY_ID=smoke-key APPS_IN_DRIVE_SPARE_SECRET_ACCESS_KEY=smoke-secret "$BIN" --drive spare check
  health() { "$BIN" "$@" check --porcelain | cut -f1; }
  check "check --porcelain reports a drive that works" test "$(health)" = ok
  check "check --porcelain counts the apps on the drive" test "$("$BIN" check --porcelain | cut -f3)" = 2
  check "check --porcelain gives the time the listing took" sh -c '"$0" check --porcelain | cut -f2 | grep -qxE "[0-9]+"' "$BIN"
  s3() {
    RCLONE_CONFIG_T_TYPE=s3 RCLONE_CONFIG_T_PROVIDER=Other RCLONE_CONFIG_T_ENDPOINT="http://127.0.0.1:$S3_PORT" \
      RCLONE_CONFIG_T_REGION=us-east-1 RCLONE_CONFIG_T_ACCESS_KEY_ID=smoke-key RCLONE_CONFIG_T_SECRET_ACCESS_KEY=smoke-secret \
      rclone "$@"
  }
  echo partial | s3 rcat t:apps/stray/image/band
  echo partial | s3 rcat t:apps/other-stray/write.lock
  check "check --porcelain lists the folders on the drive that hold no app" \
    test "$("$BIN" check --porcelain | cut -f5)" = "other-stray,stray"
  check "check --porcelain does not count leftover folders as apps" test "$("$BIN" check --porcelain | cut -f3)" = 2
  check "check names the leftover folders" sh -c '"$0" check 2>&1 | grep -q "stray"' "$BIN"
  s3 purge t:apps/stray
  s3 purge t:apps/other-stray
  check "check --porcelain lists no leftover on a clean drive" test -z "$("$BIN" check --porcelain | cut -f5)"
  check "check --porcelain reports keys that are refused" \
    test "$(APPS_IN_DRIVE_ACCESS_KEY_ID=wrong-key health)" = keys
  check "check names refused keys" sh -c 'APPS_IN_DRIVE_ACCESS_KEY_ID=wrong-key "$0" check 2>&1 | grep -q "keys were refused"' "$BIN"
  check "check --porcelain reports a drive with no keys on this Mac" test "$(health --drive spare)" = nokeys
  mkdir -p "$APPS_IN_DRIVE_HOME/drives/gone" "$APPS_IN_DRIVE_HOME/drives/closed" "$APPS_IN_DRIVE_HOME/drives/frozen"
  printf 'provider=s3\nendpoint=http://127.0.0.1:%s\nregion=us-east-1\nbucket=missing\n' "$S3_PORT" \
    >"$APPS_IN_DRIVE_HOME/drives/gone/drive.conf"
  check "check --porcelain reports a bucket that does not exist" \
    test "$(APPS_IN_DRIVE_GONE_ACCESS_KEY_ID=smoke-key APPS_IN_DRIVE_GONE_SECRET_ACCESS_KEY=smoke-secret health --drive gone)" = nobucket
  printf 'provider=s3\nendpoint=http://127.0.0.1:1\nregion=us-east-1\nbucket=apps\n' >"$APPS_IN_DRIVE_HOME/drives/closed/drive.conf"
  check "check --porcelain reports a drive that does not answer" \
    test "$(APPS_IN_DRIVE_CLOSED_ACCESS_KEY_ID=smoke-key APPS_IN_DRIVE_CLOSED_SECRET_ACCESS_KEY=smoke-secret health --drive closed)" = unreachable
  mkdir -p "$WORK/frozen"
  chmod 555 "$WORK/frozen"
  printf 'provider=rclone\nremote=%s\n' "$WORK/frozen" >"$APPS_IN_DRIVE_HOME/drives/frozen/drive.conf"
  check "check --porcelain reports a drive that can be read but not written" test "$(health --drive frozen)" = readonly
  chmod 755 "$WORK/frozen"
  echo "$pass checks passed"
  exit 0
fi

mkdir -p "$APPS_IN_DRIVE_HOME/shadows" "$APPS_IN_DRIVE_HOME/state"
echo stale >"$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
touch "$APPS_IN_DRIVE_HOME/state/hello-world.verified"
LEFTOVER="$APPS_IN_DRIVE_HOME/staging/hello-world"
mkdir -p "$LEFTOVER.mnt"
hdiutil create -quiet -size 10m -type SPARSEBUNDLE -fs APFS -volname leftover "$LEFTOVER.sparsebundle"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$LEFTOVER.mnt" "$LEFTOVER.sparsebundle"
leftover_mounted() { mount | grep -qF " on $(cd "$APPS_IN_DRIVE_HOME/staging" && pwd -P)/hello-world.mnt ("; }
check "a leftover image of an earlier move is still mounted" leftover_mounted
leftover_reported() {
  local errors
  errors=$(APPS_IN_DRIVE_STEPS=1 "$BIN" pack "$SRC" --band-mb 1 2>&1 >/dev/null || true)
  printf '%s\n' "$errors"
  printf '%s\n' "$errors" | grep -qE '^@error move.leftover name=hello-world bytes=[1-9][0-9]*$'
}
check "pack reports what an earlier move left behind and its size" leftover_reported
check "a pack refused for a leftover leaves it in place" test -d "$LEFTOVER.sparsebundle"
"$BIN" pack "$SRC" --band-mb 1 --remove-leftover >/dev/null
check "pack --remove-leftover ejects the leftover image" fails leftover_mounted
check "pack --remove-leftover deletes the leftover before moving" fails test -e "$LEFTOVER.sparsebundle"
CLEANED="$APPS_IN_DRIVE_HOME/staging/cleaned-app"
mkdir -p "$CLEANED.mnt" "$CLEANED"
hdiutil create -quiet -size 10m -type SPARSEBUNDLE -fs APFS -volname cleaned "$CLEANED.sparsebundle"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$CLEANED.mnt" "$CLEANED.sparsebundle"
"$BIN" clean cleaned-app >/dev/null
check "clean ejects the temporary image a stopped move left" fails sh -c 'mount | grep -qF "/cleaned-app.mnt ("'
check "clean deletes what a stopped move left on this Mac" fails test -e "$CLEANED.sparsebundle" -o -e "$CLEANED" -o -e "$CLEANED.mnt"
check "clean with nothing left does nothing" "$BIN" clean cleaned-app
mkdir -p "$WORK/broken-ditto"
printf '#!/bin/sh\nexit 1\n' >"$WORK/broken-ditto/ditto"
chmod +x "$WORK/broken-ditto/ditto"
copy_failure_reported() {
  local errors
  errors=$(PATH="$WORK/broken-ditto:$PATH" APPS_IN_DRIVE_STEPS=1 "$BIN" pack "$SRC" --name copy-fails --band-mb 1 2>&1 >/dev/null || true)
  printf '%s\n' "$errors"
  printf '%s\n' "$errors" | grep -qE '^@error move.copy-failed name=copy-fails bytes=[1-9][0-9]*$'
}
check "a copy that fails says how much temporary data it left" copy_failure_reported
"$BIN" clean copy-fails >/dev/null
check "clean removes what a failed copy left" fails test -e "$APPS_IN_DRIVE_HOME/staging/copy-fails.sparsebundle"
check "pack drops local writes left by an older image of the same name" fails test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
check "pack forgets that an older image was verified" fails test -e "$APPS_IN_DRIVE_HOME/state/hello-world.verified"
check "pack stores the image on the drive" test -f "$(stored_bands)/../Info.plist"
check "clean leaves an app that is on the drive alone" sh -c '"$0" clean hello-world >/dev/null && test -f "$1/../Info.plist"' "$BIN" "$(stored_bands)"
if [ "$BACKEND" = folder ]; then
  check "the image is a plain folder, not a package iCloud syncs as one block" \
    sh -c 'mdls -name kMDItemContentType "$0" | grep -q public.folder' "$APPS_IN_DRIVE_ROOT/hello-world/image"
else
  check "pack leaves nothing in the local staging area" test -z "$(ls -A "$APPS_IN_DRIVE_HOME/staging" 2>/dev/null)"
  check "the drive is mounted from the remote" sh -c 'mount | grep -qF " on $0 ("' "$APPS_IN_DRIVE_ROOT"
  check "freshly packed bands are not in the local cache" test "$(cached_kb)" -lt 1000
fi
check "pack leaves no write lock on the drive" fails test -e "$(stored_dir hello-world)/write.lock"
check "pack records the app name" grep -qx 'app=Hello World.app' "$APPS_IN_DRIVE_ROOT/hello-world/apps-in-drive.conf"
check "pack records the bundle id" grep -qx 'bundle_id=io.apps-in-drive.hello' "$APPS_IN_DRIVE_ROOT/hello-world/apps-in-drive.conf"
check "pack refuses a second app with the same name" fails "$BIN" pack "$SRC" --band-mb 1
check "pack rejects a path that is not an .app" fails "$BIN" pack "$WORK/src"
check "pack rejects a name that is not lowercase letters, digits and dashes" fails "$BIN" pack "$SRC" --name "Hello World"
check "a failure gives its code to the app" fails_with "move.name-taken name=hello-world" "$BIN" pack "$SRC" --band-mb 1
check "a path that is not an app has its code" fails_with check.not-an-app "$BIN" pack "$WORK/src"
check "a name in the wrong form has its code" fails_with move.name-format "$BIN" pack "$SRC" --name "Hello World"
check "the command line gets no codes" sh -c '! "$0" pack "$1" --band-mb 1 2>&1 | grep -q "^@error"' "$BIN" "$SRC"
check "an app not on the drive has its code" fails_with "launch.gone name=nope" "$BIN" run nope
mkdir -p "$WORK/odd/日本.app"
check "pack asks for a name when the app name gives none" \
  sh -c '"$0" pack "$1" 2>&1 | grep -qF -- "--name"' "$BIN" "$WORK/odd/日本.app"
check "list shows the packed app" sh -c '"$0" list | grep -q hello-world' "$BIN"
check "porcelain list gives one row per app" test "$("$BIN" list --porcelain | wc -l | tr -d " ")" = 1
check "porcelain list names the app and its version" test "$(field 2)|$(field 3)" = "Hello World.app|1.2.3"
check "porcelain list gives the image size on the drive" test "$(field 4)" -gt 19000
check "porcelain list says the app is not mounted" test "$(field 7)" = 0
check "porcelain list shows no write lock" test -z "$(field 14)$(field 15)$(field 16)"
check "pack leaves a fingerprint of the image on the drive" test -s "$(stored_dir hello-world)/image.md5"
check "pack checks the image on the drive after sending it" test -n "$(field 11)"
check "porcelain list says the image has a fingerprint" test "$(field 12)" = 1
DRIVE_KB=$(field 4)
printf '%s\n%s\n' "$(md5 -q "$(stored_dir hello-world)/image.md5")" 4242 >"$APPS_IN_DRIVE_HOME/state/hello-world.drive-kb"
check "porcelain list reuses the image size while the image does not change" test "$(field 4)" = 4242
printf '%s\n%s\n' "not-this-image" 4242 >"$APPS_IN_DRIVE_HOME/state/hello-world.drive-kb"
check "porcelain list measures the image again once it changed" test "$(field 4)" = "$DRIVE_KB"
if [ "$BACKEND" = rclone ]; then
  field 4 >/dev/null
  mkfile 2m "$(stored_bands)/from-other-mac"
  rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.drive-kb"
  check "porcelain list measures the image from the drive itself, not from the Mac's cached view of it" \
    test "$(field 4)" = $((DRIVE_KB + 2048))
  rm -f "$(stored_bands)/from-other-mac" "$APPS_IN_DRIVE_HOME/state/hello-world.drive-kb"
  check "the drive keeps its folder listings for hours instead of reading them again every 30 s" \
    sh -c 'ps -o command= -p "$(pgrep -f "rclone serve nfs .*--cache-dir $0/cache")" | grep -qE -- "--dir-cache-time [0-9]{4,}h"' "$APPS_IN_DRIVE_HOME"
  ls "$APPS_IN_DRIVE_ROOT" >/dev/null
  mkdir "$(stored_dir from-other-mac)"
  check "list sees an app folder another Mac added to the drive" \
    sh -c '"$0" list >/dev/null && test -d "$1/from-other-mac"' "$BIN" "$APPS_IN_DRIVE_ROOT"
  rmdir "$(stored_dir from-other-mac)"
  check "list sees that another Mac removed an app folder" \
    sh -c '"$0" list >/dev/null && ! test -e "$1/from-other-mac"' "$BIN" "$APPS_IN_DRIVE_ROOT"
  ls "$APPS_IN_DRIVE_ROOT/hello-world" >/dev/null
  : >"$(stored_dir hello-world)/from-other-mac"
fi
check "verify accepts an intact image" "$BIN" verify hello-world
check "a passing check says how many parts of the image it checked" \
  sh -c 'APPS_IN_DRIVE_STEPS=1 "$0" verify hello-world 2>&1 >/dev/null | grep -qE "^@checked files=[1-9][0-9]*$"' "$BIN"
check "porcelain list gives no failed check for an intact image" test -z "$(field 21)"
if [ "$BACKEND" = folder ]; then
  check "porcelain drive reports an iCloud-style folder drive" test "$(drive_field 1)" = icloud
else
  check "drive.conf selects the rclone remote" test "$(drive_field 1)|$(drive_field 2)" = "rclone|$WORK/remote"
  check "drive.conf sets the cache size" test "$(drive_field 4)" = 1G
fi
check "porcelain drive reports free space on the Mac" test "$(drive_field 5)" -gt 0

before=$(bands_sum)
MNT=$("$BIN" mount hello-world)
APP="$MNT/Hello World.app"
check "mount prints the mount point" test -d "$APP"
if [ "$BACKEND" = rclone ]; then
  check "the first mount downloads the whole image for the macOS check" test "$(cached_kb)" -gt 19000
  check "downloads go over connections of their own, so the app's reads never queue behind them" \
    test "$(lane_mounts)" -ge 2
  umount "$APPS_IN_DRIVE_HOME/lanes/1"
  check "the drive keeps working when one of those connections goes away" ls "$APPS_IN_DRIVE_ROOT/hello-world/image"
  check "opening an app reads its folder on the drive again" test -e "$APPS_IN_DRIVE_ROOT/hello-world/from-other-mac"
  rm "$(stored_dir hello-world)/from-other-mac"
fi
check "the signature survives the round trip" codesign --verify --deep --strict "$APP"
check "symlinks survive" test -L "$APP/Contents/Resources/lib/current"
check "extended attributes survive" sh -c 'xattr -p io.apps-in-drive.test "$0" | grep -qx kept' "$APP/Contents/Resources/blob.bin"
check "file content is identical" cmp -s "$SRC/Contents/Resources/blob.bin" "$APP/Contents/Resources/blob.bin"
check "the executable runs from the image" sh -c '"$0" | grep -qx hello-from-image' "$APP/Contents/MacOS/hello"
check "mounting twice returns the same path" test "$("$BIN" mount hello-world)" = "$MNT"
check "the app can write inside its bundle" sh -c 'echo cache >"$0"' "$APP/Contents/Resources/written-at-runtime"
check "status reports the mount" sh -c '"$0" status hello-world | grep -q "$1"' "$BIN" "$MNT"
check "porcelain list says the app is mounted" test "$(field 7)" = 1

"$BIN" eject hello-world >/dev/null
check "eject unmounts" fails test -d "$APP"
check "runtime writes never touch the drive image" test "$(bands_sum)" = "$before"
check "runtime writes land in the local shadow file" test -s "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
check "the first session on this Mac records no startup list" fails test -e "$(stored_dir hello-world)/startup-bands"
if [ "$BACKEND" = rclone ]; then
  check "after the first session the cache keeps nothing until the app's own reads are known" test "$(cached_kb)" -lt 1000
fi

if [ "$BACKEND" = rclone ]; then
  "$BIN" list >/dev/null
  check "the drive is mounted before a write to it" sh -c 'mount | grep -qF " on $0 ("' "$APPS_IN_DRIVE_ROOT"
  head -c 2000000 /dev/urandom >"$APPS_IN_DRIVE_ROOT/hello-world/saving-test"
  meta=$(find "$APPS_IN_DRIVE_HOME/cache/vfsMeta" -type d -name hello-world | head -n 1)
  check "the cache keeps what it knows about the app's files" test -n "$meta"
  printf finder >"$meta/.DS_Store"
  APPS_IN_DRIVE_STEPS=1 perl -e 'alarm shift; exec @ARGV' 120 "$BIN" evict hello-world >/dev/null 2>"$WORK/saving.log" || true
  check "saving changes to the drive says how many parts are left" grep -qE '^@saving left=[1-9][0-9]*$' "$WORK/saving.log"
  check "a file the Finder leaves in the cache is not taken for a change still going to the drive" fails test -e "$meta"
  rm -f "$WORK/remote/hello-world/saving-test"
fi
MNT=$("$BIN" mount hello-world)
check "runtime writes persist across mounts" test -f "$MNT/Hello World.app/Contents/Resources/written-at-runtime"
head -c 100000 "$MNT/Hello World.app/Contents/Resources/blob.bin" >/dev/null
"$BIN" eject hello-world >/dev/null
total_bands=$(find "$(stored_bands)" -type f | wc -l | tr -d " ")
read_bands=$(startup_count hello-world)
check "later sessions record the blocks they read" test "$read_bands" -gt 0
check "the startup list holds only the blocks read, not the whole image" test "$read_bands" -lt $((total_bands / 2))
if [ "$BACKEND" = rclone ]; then
  check "after a session the cache keeps only the blocks the app read" test "$(cached_outside_startup hello-world)" = 0
fi

check "set refuses an unknown cache rule" fails "$BIN" set hello-world cache sometimes
check "set refuses a cache limit that is not a size" fails "$BIN" set hello-world cache-limit lots
check "set refuses a cache limit in an unknown unit" fails "$BIN" set hello-world cache-limit 2X
check "set refuses a cache limit without a unit" fails "$BIN" set hello-world cache-limit 500
check "set refuses an empty cache limit" fails "$BIN" set hello-world cache-limit ""
check "set refuses a cache limit of zero" fails "$BIN" set hello-world cache-limit 0M
check "set refuses a negative cache limit" fails "$BIN" set hello-world cache-limit -5M
check "the refusal of a cache limit says how to write one" \
  sh -c '"$0" set hello-world cache-limit lots 2>&1 | grep -qF "cache-limit <size | none>"' "$BIN"
check "the usage of set names the cache limit" sh -c '"$0" set hello-world nothing 2>&1 | grep -qF "cache-limit"' "$BIN"
check "porcelain list gives 25 fields, the cache limit in the 17th, empty by default" \
  test "$("$BIN" list --porcelain | awk -F'\t' '$1 == "hello-world" { print NF }')|$(field 17)" = "25|"
check "porcelain list gives no previous version before any update" test -z "$(field 20)"
check "status says nothing about a previous version before any update" \
  sh -c '! "$0" status hello-world | grep -q previous' "$BIN"
check "rollback refuses an app without a previous version" fails "$BIN" rollback hello-world
check "an app without a previous version has its code" fails_with "rollback.none name=hello-world" "$BIN" rollback hello-world
check "the refusal says no previous version is kept yet" \
  sh -c '"$0" rollback hello-world 2>&1 | grep -q "no previous version"' "$BIN"
check "an unknown drive has its code" fails_with "drives.unknown id=nope" "$BIN" --drive nope list
mkdir -p "$APPS_IN_DRIVE_HOME/drives/broken"
printf 'provider=bogus\n' >"$APPS_IN_DRIVE_HOME/drives/broken/drive.conf"
check "a drive with unusable settings has its code" fails_with "drive.settings-invalid id=broken" "$BIN" --drive broken list
rm -rf "$APPS_IN_DRIVE_HOME/drives/broken"
if [ "$BACKEND" = folder ]; then
  check "freeing up space says what stays on the Mac when iCloud keeps some" \
    sh -c 'APPS_IN_DRIVE_STEPS=1 "$0" evict hello-world --no-release 2>&1 | grep -qE "^@freed kb=[0-9]+ left=[1-9][0-9]*$"' "$BIN"
fi
if [ "$BACKEND" = folder ]; then
  check "set refuses a cache limit on a folder drive" fails "$BIN" set hello-world cache-limit 1G
  check "the refusal says the cache limit is for rclone drives" \
    sh -c '"$0" set hello-world cache-limit 1G 2>&1 | grep -q rclone' "$BIN"
  check "a refused cache limit is not stored" test -z "$(field 17)"
  check "removing the cache limit works on a folder drive" "$BIN" set hello-world cache-limit none
fi
check "porcelain list shows the default cache rule" test "$(field 13)" = read
check "status names the default cache rule" sh -c '"$0" status hello-world | grep -q "cache .*what the app reads"' "$BIN"
"$BIN" set hello-world cache all >/dev/null
check "porcelain list shows an app kept on the Mac" test "$(field 13)" = all
if [ "$BACKEND" = rclone ]; then
  "$BIN" mount hello-world >/dev/null
  check "an app kept on the Mac is downloaded whole at mount" test "$(cached_bands hello-world)" = "$total_bands"
  "$BIN" eject hello-world >/dev/null
  check "an app kept on the Mac stays whole in the cache after a session" test "$(cached_bands hello-world)" = "$total_bands"
  check "status counts every band of an app kept on the Mac as local once rclone has closed them" \
    status_shows_all_bands_local hello-world
fi
"$BIN" set hello-world cache read >/dev/null
if [ "$BACKEND" = rclone ]; then
  read_blob_tail
  check "back to the default rule, a session keeps the cached blocks whose reads the drive may not have seen" \
    test "$(cached_bands hello-world)" = "$total_bands"
  check "the drive stops after that session so the next one sees what the app reads" \
    fails sh -c 'mount | grep -qF " on $0 ("' "$APPS_IN_DRIVE_ROOT"
  read_blob_tail
  check "the next session shrinks the cache to what the app read" shrunk_to_startup hello-world
  MNT=$("$BIN" mount hello-world)
  cached=$(cached_bands hello-world)
  tail -c 3000000 "$MNT/Hello World.app/Contents/Resources/blob.bin" >/dev/null
  check "the blocks read in the cache before that session stay in it" test "$(cached_bands hello-world)" = "$cached"
  "$BIN" eject hello-world >/dev/null
fi

if [ "$BACKEND" = rclone ]; then
  "$BIN" evict hello-world >/dev/null 2>&1
  check "evict empties the local cache of the app" test "$(cached_kb)" -lt 1000
  check "status reports nothing left on the Mac" sh -c '"$0" status hello-world | grep -q "0.0 KB on the Mac"' "$BIN"
  MNT=$("$BIN" mount hello-world)
  cached=$(cached_bands hello-world)
  check "a later mount only downloads the startup blocks" \
    test "$cached" -ge "$(startup_count hello-world)" -a "$cached" -gt 0 -a "$cached" -lt "$total_bands"
  check "the app still reads correctly after eviction" cmp -s "$SRC/Contents/Resources/blob.bin" "$MNT/Hello World.app/Contents/Resources/blob.bin"
  "$BIN" eject hello-world >/dev/null
  "$BIN" mount hello-world >/dev/null
  check "evict refuses while the app is mounted" fails "$BIN" evict hello-world
  check "an app in use has its code" fails_with "app.in-use name=hello-world" "$BIN" evict hello-world
  "$BIN" eject hello-world >/dev/null
  "$BIN" list >/dev/null
  band=$(uncached_band)
  cat "$APPS_IN_DRIVE_ROOT/hello-world/image/bands/$band" >/dev/null
  "$BIN" stop >/dev/null
  check "a block read just before the drive stops keeps its downloaded ranges" saved_record "$band"
  check "stopping the drive leaves none of its download connections mounted" test "$(lane_mounts)" = 0
  check "stopping the drive stops its server" test "$(drive_servers)" = 0
  startup_before=$(wc -l <"$(stored_dir hello-world)/startup-bands" | tr -d ' ')
  "$BIN" evict hello-world >/dev/null 2>&1
  "$BIN" prefetch hello-world >/dev/null 2>&1
  "$BIN" mount hello-world >/dev/null
  "$BIN" eject hello-world >/dev/null
  check "a session right after a full download leaves the startup list as it was" \
    test "$(wc -l <"$(stored_dir hello-world)/startup-bands" | tr -d ' ')" = "$startup_before"
  check "a session right after a full download keeps the downloaded app in the cache" \
    test "$(cached_bands hello-world)" = "$total_bands"
  "$BIN" stop >/dev/null
  rm "$(stored_dir hello-world)/startup-bands"
  MNT=$("$BIN" mount hello-world)
  dd if="$MNT/Hello World.app/Contents/Resources/blob.bin" of=/dev/null bs=1048576 skip=8 count=3 2>/dev/null
  "$BIN" eject hello-world >/dev/null
  check "a session learns the blocks it read that were in the cache before it started" \
    test "$(startup_count hello-world)" -gt 3
  check "the shrink after that session keeps those blocks and only them" \
    test "$(cached_outside_startup hello-world)" = 0 -a "$(cached_bands hello-world)" -lt "$total_bands"

  "$BIN" set hello-world cache-limit 1.5g >/dev/null 2>&1
  check "a cache limit is stored in KB, whatever the case of its unit" test "$(field 17)" = 1572864
  check "status shows the cache limit" sh -c '"$0" status hello-world | grep -q "cache .*at most 1.5 GB"' "$BIN"
  check "list shows the cache limit" sh -c '"$0" list | grep hello-world | grep -q "limit 1.5 GB"' "$BIN"
  "$BIN" set hello-world cache-limit none >/dev/null 2>&1
  check "none removes the cache limit" test -z "$(field 17)"
  check "a limit written as 2GB is accepted" "$BIN" set hello-world cache-limit 2GB
  "$BIN" set hello-world cache-limit none >/dev/null 2>&1

  startup_n=$(startup_count hello-world)
  older="$(non_startup_band 2) $(non_startup_band 3)"
  newer="$(non_startup_band 4) $(non_startup_band 5)"
  "$BIN" evict hello-world >/dev/null 2>&1
  "$BIN" list >/dev/null
  for b in $(cat "$(stored_dir hello-world)/startup-bands"); do read_band "$b"; done
  sleep 2
  for b in $older; do read_band "$b"; done
  sleep 2
  for b in $newer; do read_band "$b"; done
  check "the blocks read first take space in the cache" \
    test "$(bands_kb $(non_startup_band 2))" -gt 1 -a "$(bands_kb $(non_startup_band 3))" -gt 1
  limit=$(($(bands_kb $(cat "$(stored_dir hello-world)/startup-bands") $newer) + 1))
  "$BIN" set hello-world cache-limit "${limit}K" >/dev/null 2>&1
  check "a lower cache limit applies at once when the drive is idle" under_limit hello-world "$limit"
  check "the cache limit keeps the startup blocks first, even read long ago" all_startup_cached hello-world
  check "then the blocks read most recently" all_cached hello-world $newer
  check "and drops the blocks read before them" none_cached hello-world $older

  limit=$(((startup_n + 3) * 1024 + 512))
  "$BIN" set hello-world cache-limit "${limit}K" >/dev/null 2>&1
  "$BIN" evict hello-world >/dev/null 2>&1
  "$BIN" prefetch hello-world >/dev/null 2>"$WORK/prefetch.log"
  check "a full download under a cache limit keeps at most the limit" under_limit hello-world "$limit"
  check "a download prints no progress lines unless the app asks for steps" fails grep -q '^@progress' "$WORK/prefetch.log"
  check "a full download under a cache limit keeps the startup blocks" all_startup_cached hello-world

  "$BIN" evict hello-world >/dev/null 2>&1
  rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.verified"
  APPS_IN_DRIVE_STEPS=1 "$BIN" mount hello-world >/dev/null 2>"$WORK/first-launch.log"
  check "a first launch under a cache limit downloads no more than the limit" under_limit hello-world "$limit"
  check "a first launch reports its download from zero" grep -qE '^@progress done=0 total=[1-9][0-9]*$' "$WORK/first-launch.log"
  check "a first launch reports its download until it is complete" \
    awk -F'[ =]' '/^@progress / { d = $3; t = $5 } END { exit !(t > 0 && d == t) }' "$WORK/first-launch.log"
  check "a first launch reports its download as it goes" \
    test "$(grep -c '^@progress ' "$WORK/first-launch.log")" -gt 2
  check "a first launch under a cache limit downloads the startup blocks first" all_startup_cached hello-world
  check "a first launch says when the cache cannot hold the whole app" grep -q "only .* fit in the cache" "$WORK/first-launch.log"
  "$BIN" eject hello-world >/dev/null
  "$BIN" set hello-world cache-limit none >/dev/null 2>&1

  "$BIN" evict hello-world >/dev/null 2>&1
  rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.verified"
  stop_first_launch_midway "$WORK/stopped-launch.log"
  check "a stopped first launch leaves nothing running" test -z "$(pgrep -g "$STOPPED_PID" || true)"
  check "a stopped first launch leaves the app closed" test "$(field 7)" = 0
  check "a stopped first launch keeps what it downloaded" test "$(cached_bands hello-world)" -gt 0
  check "a stopped first launch releases the drive" test -z "$(ls "$APPS_IN_DRIVE_HOME/state/users" 2>/dev/null)"
  first_total=$(awk -F'[ =]' '/^@progress / { t = $5 } END { print t }' "$WORK/stopped-launch.log")
  MNT=$(APPS_IN_DRIVE_STEPS=1 "$BIN" mount hello-world 2>"$WORK/resumed-launch.log")
  check "a first launch after a stop opens the app" \
    cmp -s "$SRC/Contents/Resources/blob.bin" "$MNT/Hello World.app/Contents/Resources/blob.bin"
  resumed_total=$(awk -F'[ =]' '/^@progress / { t = $5 } END { print t + 0 }' "$WORK/resumed-launch.log")
  check "a first launch after a stop downloads only what is missing" \
    sh -c 'echo "first $1, after the stop $2"; test "$2" -lt "$1"' sh "$first_total" "$resumed_total"
  "$BIN" eject hello-world >/dev/null
  "$BIN" set hello-world cache all >/dev/null
  "$BIN" evict hello-world >/dev/null 2>&1
  "$BIN" stop >/dev/null
  APPS_IN_DRIVE_CACHE_MAX="${limit}K" "$BIN" mount hello-world >/dev/null 2>&1
  check "keeping the whole app never downloads more than the drive cache holds" under_limit hello-world "$limit"
  "$BIN" eject hello-world >/dev/null
  "$BIN" stop >/dev/null
  "$BIN" set hello-world cache read >/dev/null
  "$BIN" set hello-world cache-limit "${limit}K" >/dev/null 2>&1

  "$BIN" mount hello-world >/dev/null
  cached=$(cached_bands hello-world)
  limit=$((2 * 1024 + 512))
  "$BIN" set hello-world cache-limit "${limit}K" >/dev/null 2>&1
  check "a lower cache limit leaves the cache of a mounted app alone" test "$(cached_bands hello-world)" = "$cached"
  check "the startup list is longer than that limit" test "$startup_n" -gt 2
  "$BIN" eject hello-world >/dev/null
  check "the session ends with the cache under the limit set meanwhile" under_limit hello-world "$limit"
  check "the blocks kept under a cache limit come from the startup list" \
    test "$(cached_outside_startup hello-world)" = 0 -a "$(cached_bands hello-world)" -gt 0
  read_blob_tail
  check "every later session ends with the cache under the limit" under_limit hello-world "$limit"
  check "the cache limit leaves the startup list whole" test "$(startup_count hello-world)" -ge "$startup_n"

  "$BIN" set hello-world cache all >/dev/null
  check "a cache limit set while the whole app is kept says when it applies" \
    sh -c '"$0" set hello-world cache-limit "$1" 2>&1 | grep -qF "set hello-world cache read"' "$BIN" "${limit}K"
  check "porcelain list keeps the cache limit of an app kept whole" test "$(field 17)" = "$limit"
  check "status says the cache limit waits while the whole app is kept" \
    sh -c '"$0" status hello-world | grep "cache .*whole app" | grep -q "2.5 MB"' "$BIN"
  "$BIN" mount hello-world >/dev/null
  "$BIN" eject hello-world >/dev/null
  check "an app kept whole ignores its cache limit" test "$(cached_bands hello-world)" = "$total_bands"
  "$BIN" set hello-world cache read >/dev/null
  "$BIN" set hello-world cache-limit none >/dev/null 2>&1
  "$BIN" stop >/dev/null
  read_blob_tail
  check "without a cache limit a session keeps the whole startup list again" kept_startup_list hello-world
  check "once the limit is removed the cache holds more than it allowed" test "$(app_cache_kb hello-world)" -gt "$limit"

  "$BIN" evict hello-world >/dev/null 2>&1
  "$BIN" set hello-world cache-limit "${limit}K" >/dev/null 2>&1
  "$BIN" mount hello-world >/dev/null 2>"$WORK/limited-launch.log"
  check "a launch under a cache limit prefetches only the startup bands that fit in it" \
    sh -c 'cat "$0"; n=$(sed -n "s/^Prefetching startup bands: \([0-9]*\) bands.*/\1/p" "$0"); test "${n:-0}" -gt 0 -a "${n:-0}" -lt "$1"' \
    "$WORK/limited-launch.log" "$(startup_count hello-world)"
  "$BIN" eject hello-world >/dev/null
  "$BIN" set hello-world cache-limit none >/dev/null 2>&1

  "$BIN" stop >/dev/null
  stale=$(non_startup_band 1)
  printf '%s\n' "$stale" >>"$(stored_dir hello-world)/startup-bands"
  export APPS_IN_DRIVE_RECENT_SESSIONS=2
  "$BIN" mount hello-world >/dev/null
  "$BIN" eject hello-world >/dev/null
  check "the startup list keeps a block the app did not read in its last session" \
    grep -qx "$stale" "$(stored_dir hello-world)/startup-bands"
  "$BIN" mount hello-world >/dev/null
  "$BIN" eject hello-world >/dev/null
  check "the startup list forgets a block the app did not read in its last sessions" \
    fails grep -qx "$stale" "$(stored_dir hello-world)/startup-bands"
  check "the startup list keeps the blocks the app reads every session" test "$(startup_count hello-world)" -gt 0
  check "a block the startup list forgot leaves the Mac" none_cached hello-world "$stale"
  unset APPS_IN_DRIVE_RECENT_SESSIONS
fi

check "writable mount refuses to drop pending local writes" fails "$BIN" mount hello-world --writable
MNT=$("$BIN" mount hello-world --writable --discard-shadow)
echo update >"$MNT/Hello World.app/Contents/Resources/patched"
"$BIN" eject hello-world >/dev/null
check "writable mount discards the shadow file" fails test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
check "writable mount writes into the drive image" test "$(bands_sum)" != "$before"
MNT=$("$BIN" mount hello-world)
check "writable changes are visible on the next mount" test -f "$MNT/Hello World.app/Contents/Resources/patched"
"$BIN" eject hello-world >/dev/null
check "the Mac that made an update does not treat its next launch as a first launch" \
  test "$(tail -n 1 "$APPS_IN_DRIVE_HOME/state/hello-world.sessions" | cut -f2)" = normal
check "a writable session keeps the fingerprint in step with the image" "$BIN" verify hello-world

RES="Hello World.app/Contents/Resources"
MNT=$("$BIN" mount hello-world)
echo patched-by-the-launcher >"$MNT/$RES/added-by-launcher"
xattr -w io.apps-in-drive.test launcher "$MNT/$RES/added-by-launcher"
rm "$MNT/$RES/patched"
mkdir "$MNT/$RES/empty dir"
ln -s blob.bin "$MNT/$RES/new link"
chmod 600 "$MNT/$RES/lib/v1/data"
printf 'patched-in-place' | dd of="$MNT/$RES/blob.bin" bs=1 seek=12000000 conv=notrunc 2>/dev/null
cp "$SRC/Contents/Resources/blob.bin" "$WORK/blob.expected"
printf 'patched-in-place' | dd of="$WORK/blob.expected" bs=1 seek=12000000 conv=notrunc 2>/dev/null
check "keep-changes refuses while the app is mounted" fails "$BIN" keep-changes hello-world
check "keep-changes of an app in use has its code" fails_with "app.in-use name=hello-world" "$BIN" keep-changes hello-world
"$BIN" eject hello-world >/dev/null
before_keep=$(bands_sum)
check "status says the local writes can go to the drive" \
  sh -c '"$0" status hello-world | grep -qF "apps-in-drive keep-changes hello-world"' "$BIN"
check "keep-changes puts the changes made on this Mac into the image on the drive" \
  sh -c 'APPS_IN_DRIVE_KEEP_PREVIOUS= APPS_IN_DRIVE_STEPS=1 "$0" keep-changes hello-world 2>"$1"' "$BIN" "$WORK/keep.log"
check "keep-changes reports how far it is in setting the changes aside and writing them to the drive" \
  test "$(awk -F'[ =]' '/^@progress / && $5 > 0 && $3 == $5' "$WORK/keep.log" | wc -l)" -eq 2
check "keep-changes starts each of those from zero" \
  test "$(grep -cE '^@progress done=0 total=[1-9][0-9]*$' "$WORK/keep.log")" -eq 2
check "keep-changes sets aside what changed inside a file patched in place, not the whole file" \
  test "$(awk -F'[ =]' '/^@progress / { print $5; exit }' "$WORK/keep.log")" -lt 10000000
check "keep-changes drops the local writes once they are on the drive" \
  fails test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
check "keep-changes writes into the drive image" test "$(bands_sum)" != "$before_keep"
check "keep-changes leaves nothing behind in the staging folder" fails test -e "$APPS_IN_DRIVE_HOME/staging/hello-world.changes"
check "keep-changes keeps the fingerprint in step with the image" "$BIN" verify hello-world
check "once the image checks out, keep-changes deletes the version before it from the drive" test -z "$(field 20)"
check "nothing of the version before keep-changes is left on the drive" fails test -e "$(stored_dir hello-world)/previous"
MNT=$("$BIN" mount hello-world)
check "a file the app added on this Mac is in the image" grep -qx patched-by-the-launcher "$MNT/$RES/added-by-launcher"
check "the extended attributes of a file the app added are kept" \
  sh -c 'xattr -p io.apps-in-drive.test "$0" | grep -qx launcher' "$MNT/$RES/added-by-launcher"
check "a file the app removed on this Mac is gone from the image" fails test -e "$MNT/$RES/patched"
check "an empty folder the app made on this Mac is in the image" test -d "$MNT/$RES/empty dir"
check "a symlink the app made on this Mac stays a symlink" test "$(readlink "$MNT/$RES/new link")" = blob.bin
check "a permission the app changed on this Mac is in the image" test "$(stat -f %Lp "$MNT/$RES/lib/v1/data")" = 600
check "a file the app patched in place on this Mac is in the image as patched" cmp -s "$WORK/blob.expected" "$MNT/$RES/blob.bin"
check "the files the app did not touch are unchanged" cmp -s "$SRC/Contents/MacOS/hello" "$MNT/Hello World.app/Contents/MacOS/hello"
echo by-file >"$MNT/$RES/added-file-by-file"
"$BIN" eject hello-world >/dev/null
check "keep-changes can still put the changes on the drive file by file" \
  env APPS_IN_DRIVE_KEEP_BY_FILE=1 APPS_IN_DRIVE_KEEP_PREVIOUS= "$BIN" keep-changes hello-world
check "keep-changes file by file deletes the version before it too" fails test -e "$(stored_dir hello-world)/previous"
MNT=$("$BIN" mount hello-world)
check "a file put on the drive file by file is in the image" grep -qx by-file "$MNT/$RES/added-file-by-file"
"$BIN" eject hello-world >/dev/null
before_keep=$(bands_sum)
check "keep-changes with nothing changed on this Mac succeeds" "$BIN" keep-changes hello-world
check "keep-changes with nothing changed leaves the image as it was" test "$(bands_sum)" = "$before_keep"

bands_size() { find "$(stored_bands)" -type f ! -name '._*' -exec stat -f %z {} + | awk '{ s += $1 } END { print s + 0 }'; }
export APPS_IN_DRIVE_KEEP_PREVIOUS=
MNT=$("$BIN" mount hello-world --writable --discard-shadow)
head -c 30000000 /dev/urandom >"$MNT/$RES/temporary-big"
"$BIN" eject hello-world >/dev/null
MNT=$("$BIN" mount hello-world --writable --discard-shadow)
rm "$MNT/$RES/temporary-big"
"$BIN" eject hello-world >/dev/null
compacted=$(bands_size)
hdiutil compact "$APPS_IN_DRIVE_ROOT/hello-world/image" >/dev/null 2>&1 || true
check "an update session leaves no free space inside the image for a compaction to give back" test "$(bands_size)" = "$compacted"
check "the image matches its checksums after giving space back" "$BIN" verify hello-world
check "compact gives the free space inside an image back to the drive" "$BIN" compact hello-world
check "compact leaves the image matching its checksums" "$BIN" verify hello-world
check "compact leaves no version before it on the drive" fails test -e "$(stored_dir hello-world)/previous"
check "compact leaves no write lock on the drive" fails test -e "$(stored_dir hello-world)/write.lock"
MNT=$("$BIN" mount hello-world)
echo pending >"$MNT/$RES/pending-change"
"$BIN" eject hello-world >/dev/null
check "compact waits until the changes made on this Mac are on the drive" \
  fails_with "changes.pending name=hello-world" "$BIN" compact hello-world
"$BIN" keep-changes hello-world >/dev/null 2>&1
export APPS_IN_DRIVE_KEEP_PREVIOUS=1
MNT=$("$BIN" mount hello-world --writable --discard-shadow)
echo kept >"$MNT/$RES/kept-version"
"$BIN" eject hello-world >/dev/null
check "compact refuses while a previous version is kept, which it would leave unusable" \
  fails_with "compact.previous-kept name=hello-world" "$BIN" compact hello-world
check "the usage names the compact command" sh -c '"$0" help | grep -qF "compact <name>"' "$BIN"

mkdir -p "$WORK/apps/Taken.app"
check "link refuses to replace a real app" \
  fails_with "link.not-a-link name=hello-world path=$WORK/apps/Taken.app" "$BIN" link hello-world "$WORK/apps/Taken.app"
mkdir -p "$WORK/locked-apps"
ln -s "$WORK/old-place/Hello World.app" "$WORK/locked-apps/Hello.app"
chmod a-w "$WORK/locked-apps"
check "a link that cannot be written says so" \
  fails_with "link.failed name=hello-world path=$WORK/locked-apps/Hello.app" "$BIN" link hello-world "$WORK/locked-apps/Hello.app"
chmod u+w "$WORK/locked-apps"
"$BIN" link hello-world "$WORK/apps/Hello World.app" >/dev/null
check "link creates a symlink at the expected install path" test -L "$WORK/apps/Hello World.app"
MNT=$("$BIN" mount hello-world)
check "the install path opens the mounted app" sh -c '"$0/Contents/MacOS/hello" | grep -qx hello-from-image' "$WORK/apps/Hello World.app"
check "status shows the link" sh -c '"$0" status hello-world | grep -qF "$1"' "$BIN" "$WORK/apps/Hello World.app"
"$BIN" eject hello-world >/dev/null
check "porcelain list shows the link" test "$(field 8)" = "$WORK/apps/Hello World.app"
check "porcelain list says nothing about a link that leads to the image" test -z "$(field 25)"
ln -sfn "$WORK/old-place/Hello World.app" "$WORK/apps/Hello World.app"
check "porcelain list says when a link leads to an old place" test "$(field 25)" = stale
"$BIN" link hello-world "$WORK/apps/Hello World.app" >/dev/null
check "link repairs a link that led to an old place" test -z "$(field 25)"
check "run opens a linked app through its link" sh -c 'APPS_IN_DRIVE_OPEN=echo "$0" run hello-world 2>/dev/null | grep -qxF "$1"' "$BIN" "$WORK/apps/Hello World.app"
"$BIN" eject hello-world >/dev/null

printf '#!/bin/sh\nfor a; do last=$a; done\ntouch "$last/Contents/updated"\n' >"$WORK/fake-open"
chmod +x "$WORK/fake-open"
APPS_IN_DRIVE_OPEN="$WORK/fake-open" "$BIN" run hello-world --update >/dev/null 2>&1
check "an update session unmounts when the app quits" test "$(field 7)" = 0
check "an update session leaves no local writes" fails test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
MNT=$("$BIN" mount hello-world)
check "an update session writes into the drive image" test -f "$MNT/Hello World.app/Contents/updated"
"$BIN" eject hello-world >/dev/null
check "an update session releases the write lock when it ends" fails test -e "$(stored_dir hello-world)/write.lock"

OTHER="$WORK/other-mac"
mkdir -p "$OTHER"
if [ "$BACKEND" = rclone ]; then cp "$APPS_IN_DRIVE_HOME/drive.conf" "$OTHER/drive.conf"; fi
other() { APPS_IN_DRIVE_HOME="$OTHER" APPS_IN_DRIVE_LOCK_REFRESH=1 "$BIN" "$@"; }
LOCK="$(stored_dir hello-world)/write.lock"
HOST=$(scutil --get ComputerName)
lock_value() { sed -n "s/^$1=//p" "$LOCK"; }
utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
foreign_lock() { printf 'host_id=0000-far\nhost=Faraway Mac\npid=1\nsince=%s\nrefreshed=%s\n' "$2" "$2" >"$1"; }
eventually() { local i; for i in $(seq 1 "${EVENTUALLY_TRIES:-30}"); do "$@" && return 0; sleep 0.5; done; return 1; }
eventually_or_show() {
  local log=$1
  shift
  eventually "$@" || { cat "$log"; return 1; }
}
refreshed_since() { [ "$(lock_value refreshed)" != "$1" ]; }

check "this Mac has local writes before another Mac takes the lock" test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
other mount hello-world --writable >/dev/null
check "a writable mount takes the write lock on the drive" grep -qxF "host=$HOST" "$LOCK"
check "the Mac that writes sees its own lock in the porcelain list" \
  test "$(other list --porcelain | awk -F'\t' '$1 == "hello-world"' | cut -f16)" = mine
check "another Mac cannot mount the image for writing meanwhile" fails "$BIN" mount hello-world --writable --discard-shadow
check "a write lock of another Mac has its code and names that Mac" \
  fails_with "lock.held name=hello-world host=${HOST// /%20}" "$BIN" mount hello-world --writable --discard-shadow
check "the refusal says which Mac writes and since when" \
  sh -c '"$0" mount hello-world --writable --discard-shadow 2>&1 | grep -F "$1" | grep -q since' "$BIN" "$HOST"
check "another Mac cannot start an update session meanwhile" fails env APPS_IN_DRIVE_OPEN=true "$BIN" run hello-world --update
check "a refused update keeps the local writes of this Mac" test -e "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
check "status names the Mac that writes the app" sh -c '"$0" status hello-world | grep "write lock" | grep -qF "$1"' "$BIN" "$HOST"
if [ "$BACKEND" = folder ]; then
  check "the porcelain list of another Mac shows who writes the app" test "$(field 14)|$(field 16)" = "$HOST|other"
fi
check "a write lock that is still refreshed cannot be broken" \
  fails_with "lock.held name=hello-world host=${HOST// /%20}" "$BIN" unlock hello-world
check "the Mac that writes keeps refreshing its lock" eventually refreshed_since "$(lock_value refreshed)"
other eject hello-world >/dev/null
check "ejecting the image releases the write lock" fails test -e "$LOCK"
sleep 2
check "no late refresh brings a released lock back" fails test -e "$LOCK"
"$BIN" mount hello-world --writable --discard-shadow >/dev/null
check "once the lock is released another Mac can write the image" test "$(field 16)" = mine
check "unlock refuses the lock of an app this Mac writes" fails_with "app.in-use name=hello-world" "$BIN" unlock hello-world
"$BIN" eject hello-world >/dev/null
check "its writable session releases the lock too" fails test -e "$LOCK"

foreign_lock "$LOCK" "$(utc_now)"
check "a fresh write lock of another Mac cannot be broken" \
  fails_with "lock.held name=hello-world host=Faraway%20Mac" "$BIN" unlock hello-world
check "an app another Mac writes can still be launched read-only" \
  sh -c 'm=$("$0" mount hello-world 2>"$1") && test -d "$m/Hello World.app"' "$BIN" "$WORK/note.log"
if [ "$BACKEND" = folder ]; then
  check "a read-only launch says which Mac writes the app meanwhile" grep -q "Faraway Mac" "$WORK/note.log"
fi
"$BIN" eject hello-world >/dev/null
check "set refuses to change an app another Mac writes" fails "$BIN" set hello-world launch ""
check "verify refuses while another Mac writes the image" fails "$BIN" verify hello-world
foreign_lock "$LOCK" 2000-01-01T00:00:00Z
check "a writable mount never breaks an abandoned lock by itself" fails "$BIN" mount hello-world --writable --discard-shadow
check "the refusal says how to break an abandoned lock" \
  sh -c '"$0" mount hello-world --writable --discard-shadow 2>&1 | grep -qF "apps-in-drive unlock hello-world"' "$BIN"
check "status says when a lock looks abandoned" sh -c '"$0" status hello-world | grep "write lock" | grep -q abandoned' "$BIN"
check "an abandoned lock of another Mac can be broken explicitly" "$BIN" unlock hello-world
check "breaking a lock removes it from the drive" fails test -e "$LOCK"
check "unlock without a lock changes nothing" "$BIN" unlock hello-world

APPS_IN_DRIVE_LOCK_SETTLE=3 "$BIN" mount hello-world --writable --discard-shadow >/dev/null 2>"$WORK/race.log" &
racer=$!
eventually test -e "$LOCK"
foreign_lock "$LOCK" "$(utc_now)"
racer_failed() { ! wait "$racer"; }
check "a Mac that loses the race for the lock gives up" racer_failed
check "the Mac that lost the race says so" grep -q "same time" "$WORK/race.log"
check "the Mac that lost the race leaves the lock of the winner" grep -qx host_id=0000-far "$LOCK"
check "the Mac that lost the race does not mount the image" test "$(field 7)" = 0
rm -f "$LOCK"

mkdir -p "$(stored_dir packing)"
foreign_lock "$(stored_dir packing)/write.lock" "$(utc_now)"
check "pack refuses a name another Mac is packing" \
  sh -c '"$0" pack "$1" --name packing --band-mb 1 2>&1 | grep -q "Faraway Mac"' "$BIN" "$SRC"
rm -rf "$(stored_dir packing)"

mkdir -p "$WORK/apps/Launcher.app"
check "set refuses a launcher that does not exist" \
  fails_with "launch.launcher-missing name=hello-world launcher=nope" "$BIN" set hello-world launch "$WORK/nope.app"
"$BIN" set hello-world launch "$WORK/apps/Launcher.app" >/dev/null
check "porcelain list shows the launcher" test "$(field 9)" = "$WORK/apps/Launcher.app"
check "set leaves no write lock on the drive" fails test -e "$LOCK"
check "run announces when the app opens" sh -c 'APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_OPEN=true "$0" run hello-world 2>&1 >/dev/null | grep -qx @open' "$BIN"
"$BIN" eject hello-world >/dev/null
check "an app macOS cannot open has its code" fails_with "launch.open-failed name=hello-world" env APPS_IN_DRIVE_OPEN=false "$BIN" run hello-world
"$BIN" eject hello-world >/dev/null
check "an unexpected failure gives its step" fails_with "engine.unexpected step=open" env APPS_IN_DRIVE_OPEN=false "$BIN" run hello-world --wait
check "an unexpected failure on a full Mac says so" \
  fails_with "engine.unexpected step=open cause=mac-full" env APPS_IN_DRIVE_OPEN=false APPS_IN_DRIVE_MAC_FULL_MB=999999999 "$BIN" run hello-world --wait
"$BIN" eject hello-world >/dev/null
check "run opens the launcher instead of the app" sh -c 'APPS_IN_DRIVE_OPEN=echo "$0" run hello-world 2>/dev/null | grep -qxF "$1"' "$BIN" "$WORK/apps/Launcher.app"
"$BIN" eject hello-world >/dev/null
mv "$WORK/apps/Launcher.app" "$WORK/apps/Moved.app"
check "a launcher that is no longer on this Mac has its code and its name" \
  fails_with "launch.launcher-missing name=hello-world launcher=Launcher" env APPS_IN_DRIVE_OPEN=true "$BIN" run hello-world
check "a missing launcher is found before the image is mounted" test "$(field 7)" = 0
check "run --direct opens the app itself when its launcher is gone" \
  sh -c 'APPS_IN_DRIVE_OPEN=echo "$0" run hello-world --direct 2>/dev/null | grep -q "/Hello World.app$"' "$BIN"
"$BIN" eject hello-world >/dev/null
mv "$WORK/apps/Moved.app" "$WORK/apps/Launcher.app"

waits_for() {
  local tries=0
  until grep -qx "$1" "$2" || [ "$tries" -ge 40 ]; do
    sleep 0.5
    tries=$((tries + 1))
  done
  grep -qx "$1" "$2"
}
MNT=$("$BIN" mount hello-world)
sleep 60 <"$MNT/Hello World.app/Contents/Resources/blob.bin" &
holder=$!
check "eject refuses while another app still uses the image" fails "$BIN" eject hello-world
check "the refusal names the process that still uses the image" \
  sh -c 'APPS_IN_DRIVE_STEPS=1 "$0" eject hello-world 2>&1 | grep -qE "^@error eject.still-used name=hello-world by=([^ ]*,)?sleep(,|$)"' "$BIN"
APPS_IN_DRIVE_STEPS=1 "$BIN" eject hello-world --wait >"$WORK/eject-wait.log" 2>&1 &
ejecting=$!
check "eject --wait says which app it waits for" waits_for "@waiting app=sleep" "$WORK/eject-wait.log"
check "eject --wait keeps the image mounted while that app runs" test -d "$MNT/Hello World.app"
kill "$holder"
wait "$holder" 2>/dev/null || true
check "eject --wait ends once that app quits" wait "$ejecting"
check "eject --wait unmounts the image" fails test -d "$MNT/Hello World.app"

mkdir -p "$WORK/busybin"
printf '#!/bin/sh\nif [ "$1" = detach ] && [ ! -e "%s/busy-once" ]; then : >"%s/busy-once"; echo "hdiutil: couldn'"'"'t unmount - Resource busy" >&2; exit 16; fi\nexec /usr/bin/hdiutil "$@"\n' \
  "$WORK" "$WORK" >"$WORK/busybin/hdiutil"
chmod +x "$WORK/busybin/hdiutil"
MNT=$("$BIN" mount hello-world)
check "eject goes through when the volume is busy for a moment with no app holding it" \
  env PATH="$WORK/busybin:$PATH" "$BIN" eject hello-world
check "that eject unmounts the image" fails test -d "$MNT/Hello World.app"

MNT=$("$BIN" mount hello-world)
sleep 60 <"$MNT/Hello World.app/Contents/Resources/blob.bin" &
holder=$!
APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_OPEN=true "$BIN" run hello-world --wait >"$WORK/run-wait.log" 2>&1 &
running=$!
check "run --wait waits for an app that still uses the image after the app quit" waits_for "@waiting app=sleep" "$WORK/run-wait.log"
kill "$holder"
wait "$holder" 2>/dev/null || true
check "run --wait ejects once that app quits" wait "$running"
check "run --wait leaves the image unmounted" fails test -d "$MNT/Hello World.app"

APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_OPEN=echo "$BIN" run hello-world --attach >"$WORK/attach.out" 2>"$WORK/attach.log"
check "run --attach does not open the launcher again" test ! -s "$WORK/attach.out"
check "run --attach announces the app as open" grep -qx @open "$WORK/attach.log"
check "run --attach announces the app as started" grep -qx @started "$WORK/attach.log"
check "stop-background without a download in the background does nothing" "$BIN" stop-background hello-world
check "stop-background leaves no stop request without a download" test ! -e "$APPS_IN_DRIVE_HOME/state/hello-world.watcher.stop"
printf '999999\n' >"$APPS_IN_DRIVE_HOME/state/hello-world.watcher"
check "stop-background asks the download after a launch to stop" \
  sh -c '"$0" stop-background hello-world && test -e "$1"' "$BIN" "$APPS_IN_DRIVE_HOME/state/hello-world.watcher.stop"
rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.watcher" "$APPS_IN_DRIVE_HOME/state/hello-world.watcher.stop"
check "run --attach ejects once the launcher is not running" fails test -d "$MNT/Hello World.app"
mkdir -p "$WORK/apps/Launcher.app/Contents/MacOS"
ln -s /bin/sleep "$WORK/apps/Launcher.app/Contents/MacOS/launcher"
"$WORK/apps/Launcher.app/Contents/MacOS/launcher" 60 &
launcher=$!
APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_OPEN=false "$BIN" run hello-world --attach >/dev/null 2>"$WORK/attach-running.log" &
attached=$!
waits_for @open "$WORK/attach-running.log" || true
sleep 7
check "run --attach keeps the image mounted while the launcher runs" test -d "$MNT/Hello World.app"
kill "$launcher"
wait "$launcher" 2>/dev/null || true
check "run --attach ends once the launcher quits" wait "$attached"
check "run --attach then leaves the image unmounted" fails test -d "$MNT/Hello World.app"
MNT=$("$BIN" mount hello-world)
check "run --attach leaves an image already mounted to the session that mounted it" \
  env APPS_IN_DRIVE_OPEN=false "$BIN" run hello-world --attach
check "run --attach does not eject an image another session mounted" test -d "$MNT/Hello World.app"
"$BIN" eject hello-world >/dev/null
rm -rf "$WORK/apps/Launcher.app/Contents"

mkdir -p "$WORK/r2home"
printf 'provider=r2\nendpoint=https://acc.r2.cloudflarestorage.com\nbucket=apps\n' >"$WORK/r2home/drive.conf"
check "an R2 drive.conf maps to the r2 remote and its bucket" sh -c 'env -u APPS_IN_DRIVE_REMOTE -u APPS_IN_DRIVE_ROOT APPS_IN_DRIVE_HOME="$1" "$0" drive --porcelain | cut -f1,2 | grep -qx "r2	r2:apps"' "$BIN" "$WORK/r2home"
storage_of() { env -u APPS_IN_DRIVE_REMOTE -u APPS_IN_DRIVE_ROOT APPS_IN_DRIVE_HOME="$1" "$BIN" drive --porcelain | cut -f6; }
s3_home() {
  mkdir -p "$WORK/$1"
  printf 'provider=s3\nendpoint=%s\nbucket=apps\n' "$2" >"$WORK/$1/drive.conf"
  printf '%s/%s' "$WORK" "$1"
}
check "porcelain drive names Cloudflare as the storage of an R2 drive" test "$(storage_of "$WORK/r2home")" = cloudflare
check "porcelain drive recognizes Backblaze B2 from its S3 endpoint" \
  test "$(storage_of "$(s3_home b2home https://s3.eu-central-003.backblazeb2.com)")" = backblaze
check "porcelain drive recognizes Wasabi from its S3 endpoint" \
  test "$(storage_of "$(s3_home wasabihome https://s3.eu-central-2.wasabisys.com)")" = wasabi
check "porcelain drive recognizes Amazon S3 from its endpoint" \
  test "$(storage_of "$(s3_home awshome https://s3.eu-west-3.amazonaws.com)")" = aws
check "porcelain drive calls any other S3 storage other" \
  test "$(storage_of "$(s3_home miniohome http://nas.local:9000)")" = other
mkdir -p "$WORK/rchome"
printf '[wasabi]\ntype = s3\nprovider = Wasabi\naccess_key_id = secret-key\n[b2]\ntype = b2\naccount = secret-account\n' >"$WORK/rclone-storage.conf"
printf 'provider=rclone\nremote=wasabi:apps\n' >"$WORK/rchome/drive.conf"
check "porcelain drive reads the storage of an rclone remote from its config" \
  test "$(RCLONE_CONFIG="$WORK/rclone-storage.conf" storage_of "$WORK/rchome")" = wasabi
printf 'provider=rclone\nremote=b2:apps\n' >"$WORK/rchome/drive.conf"
check "porcelain drive recognizes a Backblaze B2 rclone remote" \
  test "$(RCLONE_CONFIG="$WORK/rclone-storage.conf" storage_of "$WORK/rchome")" = backblaze
[ "$BACKEND" != folder ] || check "check --porcelain reports a folder drive that works" \
  sh -c '"$0" check --porcelain | cut -f1 | grep -qx ok' "$BIN"

printf '#!/bin/sh\nexec env -u APPS_IN_DRIVE_ROOT -u APPS_IN_DRIVE_REMOTE HOME="%s/fresh" APPS_IN_DRIVE_HOME="%s/fresh/home" "%s" "$@"\n' \
  "$WORK" "$WORK" "$BIN" >"$WORK/fresh-bin"
chmod +x "$WORK/fresh-bin"
fresh() { "$WORK/fresh-bin" "$@"; }
mkdir -p "$WORK/fresh"
check "a fresh install has no drive until one is chosen" test "$(fresh drive --porcelain | cut -f1)" = none
check "a command that needs a drive fails on a fresh install" fails fresh pack "$SRC"
check "a fresh install says that no drive is set up" sh -c '"$0" pack "$1" 2>&1 | grep -q "no drive set up"' "$WORK/fresh-bin" "$SRC"
check "the porcelain list of a fresh install is empty" test -z "$(fresh list --porcelain)"
check "a fresh install does not create an iCloud folder" fails test -e "$WORK/fresh/Library/Mobile Documents"
check "check fails on a fresh install" fails fresh check
if command -v rclone >/dev/null; then
  mkdir -p "$WORK/candidate"
  printf 'provider=rclone\nremote=%s\n' "$WORK/candidate" >"$WORK/candidate.conf"
  check "check --conf tests settings that are not saved" \
    test "$(fresh check --porcelain --conf "$WORK/candidate.conf" | cut -f1)" = ok
  check "check --conf saves nothing" fails test -e "$WORK/fresh/home/drive.conf"
  check "check gives no speed unless asked" test -z "$(fresh check --porcelain --conf "$WORK/candidate.conf" | cut -f6)"
  check "check --speed gives the upload speed in bytes per second" \
    test -n "$(fresh check --porcelain --speed --conf "$WORK/candidate.conf" | cut -f6 | grep -xE "[1-9][0-9]*")"
  check "check --speed gives the download speed in bytes per second" \
    test -n "$(fresh check --porcelain --speed --conf "$WORK/candidate.conf" | cut -f7 | grep -xE "[1-9][0-9]*")"
  check "check --speed says the speeds" sh -c '"$0" check --speed --conf "$1" | grep -q "MB/s"' "$WORK/fresh-bin" "$WORK/candidate.conf"
  check "check --speed leaves no test file on the drive" test -z "$(ls -A "$WORK/candidate")"
fi
check "check --conf refuses a settings file that does not exist" fails fresh check --conf "$WORK/nowhere.conf"
mkdir -p "$WORK/fresh/Library/Mobile Documents/com~apple~CloudDocs/apps-in-drive"
check "an install that already uses its iCloud folder keeps it" test "$(fresh drive --porcelain | cut -f1)" = icloud
[ "$BACKEND" = s3 ] || check "porcelain drive gives no storage for a drive that is a folder" \
  test -z "$("$BIN" drive --porcelain | cut -f6)"
check "use records the chosen remote in drive.conf" sh -c 'env -u APPS_IN_DRIVE_REMOTE APPS_IN_DRIVE_HOME="$1" "$0" use "$2" 2>/dev/null && grep -qx "remote=$2" "$1/drive.conf"' "$BIN" "$WORK/usehome" "$WORK/src"

if [ "$BACKEND" = rclone ]; then
  "$BIN" mount hello-world >/dev/null
  ditto "$SRC" "$WORK/src2/Second.app"
  "$BIN" pack "$WORK/src2/Second.app" --name second --band-mb 1 >/dev/null 2>&1
  check "an app packed while another is mounted can be linked right away" \
    "$BIN" link second "$WORK/apps/Second.app"
  "$BIN" eject hello-world >/dev/null
  "$BIN" mount hello-world >/dev/null
  "$BIN" mount second >/dev/null
  "$BIN" eject second >/dev/null
  check "the cache of an app shrinks later while another app is mounted" test -f "$APPS_IN_DRIVE_HOME/state/second.shrink"
  check "porcelain list says a shrink waits for the app" test "$(field_of second 24)" = 1
  check "a pending shrink leaves the cache untouched meanwhile" test "$(cached_bands second)" -gt 0
  "$BIN" eject hello-world >/dev/null
  check "ejecting the last app applies the pending shrink" test "$(cached_bands second)" = 0
  check "no shrink stays pending once applied" fails test -e "$APPS_IN_DRIVE_HOME/state/second.shrink"
  check "porcelain list says no shrink waits once applied" test "$(field_of second 24)" = 0
  check "an app still reads correctly after a shrink" \
    sh -c 'm=$("$0" mount second) && cmp -s "$1" "$m/Second.app/Contents/Resources/blob.bin"' "$BIN" "$SRC/Contents/Resources/blob.bin"
  "$BIN" eject second >/dev/null 2>&1
  check "prefetch says how to keep the whole app after the next session" \
    sh -c '"$0" prefetch second 2>&1 | grep -q "set second cache all"' "$BIN"
  "$BIN" set second cache all >/dev/null
  "$BIN" mount second >/dev/null
  "$BIN" eject second >/dev/null 2>&1
  "$BIN" set second cache read >/dev/null
  "$BIN" mount second >/dev/null
  sleep 120 &
  busy=$!
  mkdir -p "$APPS_IN_DRIVE_HOME/state/users"
  : >"$APPS_IN_DRIVE_HOME/state/users/$busy"
  "$BIN" eject second >/dev/null 2>&1
  check "the shrink waits while another command uses the drive" test -f "$APPS_IN_DRIVE_HOME/state/second.shrink"
  check "the drive stays mounted while another command uses it" sh -c 'mount | grep -qF " on $0 "' "$APPS_IN_DRIVE_ROOT"
  kill "$busy"
  wait "$busy" 2>/dev/null || true
  "$BIN" set second cache all >/dev/null
  check "keeping an app on the Mac cancels its pending shrink" fails test -e "$APPS_IN_DRIVE_HOME/state/second.shrink"
  "$BIN" set second cache read >/dev/null
  mkdir "$APPS_IN_DRIVE_HOME/state/drive.lock"
  echo 999999 >"$APPS_IN_DRIVE_HOME/state/drive.lock/pid"
  check "a lock left by a command that died does not block the drive" "$BIN" list
  check "no command leaves the drive lock behind" fails test -e "$APPS_IN_DRIVE_HOME/state/drive.lock"
  sleep 300 &
  holder=$!
  mkdir "$APPS_IN_DRIVE_HOME/state/drive.lock"
  echo "$holder" >"$APPS_IN_DRIVE_HOME/state/drive.lock/pid"
  printf 'verify hello-world\n' >"$APPS_IN_DRIVE_HOME/state/drive.lock/task"
  check "a busy drive names the task that holds it" \
    fails_with "drive.busy task=verify name=hello-world" env APPS_IN_DRIVE_BUSY_WAIT=1 "$BIN" list
  kill "$holder"
  wait "$holder" 2>/dev/null || true
  rm -rf "$APPS_IN_DRIVE_HOME/state/drive.lock"
fi

BLOB="Hello World.app/Contents/Resources/blob.bin"
HERE_FILE="Hello World.app/Contents/Resources/written-here"
cp "$WORK/blob.expected" "$WORK/expected.bin"
update_elsewhere() {
  local mnt
  head -c 3000000 /dev/urandom >"$WORK/patch"
  dd if="$WORK/patch" of="$WORK/expected.bin" bs=1000000 conv=notrunc 2>/dev/null
  mnt=$(other mount hello-world --writable --discard-shadow)
  dd if="$WORK/patch" of="$mnt/$BLOB" bs=1000000 conv=notrunc 2>/dev/null
  other eject hello-world >/dev/null 2>&1
}
write_here() {
  local mnt
  mnt=$("$BIN" mount hello-world)
  cat "$mnt/$BLOB" >/dev/null
  echo "$1" >"$mnt/$HERE_FILE"
  "$BIN" eject hello-world >/dev/null 2>&1
}
sees_update() { cmp "$WORK/expected.bin" "$1/$BLOB"; }
cache_matches_drive() {
  local dir b n=0
  dir=$(find "$APPS_IN_DRIVE_HOME/cache/vfs" -path "*/hello-world/image/bands" -type d)
  for b in $(cached_names hello-world); do
    cmp -s "$dir/$b" "$(stored_bands)/$b" || { echo "band $b in the cache differs from the drive"; return 1; }
    n=$((n + 1))
  done
  echo "$n cached bands match the drive"
  test "$n" -gt 0
}

"$BIN" set hello-world cache all >/dev/null
write_here before
"$BIN" status hello-world >/dev/null
update_elsewhere
check "status says the image changed on the drive since this Mac last used it" \
  sh -c '"$0" status hello-world | grep -q "since this Mac last used it"' "$BIN"
MNT=$("$BIN" mount hello-world 2>"$WORK/follow.log")
check "right after another Mac's update, the next mount sees the new content" sees_update "$MNT"
check "the local writes made against the old image are dropped" fails test -e "$MNT/$HERE_FILE"
check "the mount says the local writes were dropped because of the update" grep -q "local writes" "$WORK/follow.log"
if [ "$BACKEND" = rclone ]; then
  check "no band of the old image stays in the cache" cache_matches_drive
fi
"$BIN" eject hello-world >/dev/null 2>&1
check "status no longer says the image changed once this Mac used it" \
  sh -c '! "$0" status hello-world | grep -q "since this Mac last used it"' "$BIN"

write_here kept
if [ "$BACKEND" = rclone ]; then cached=$(cached_bands hello-world); fi
MNT=$("$BIN" mount hello-world 2>"$WORK/follow.log")
check "without an update elsewhere the local writes are kept" grep -qx kept "$MNT/$HERE_FILE"
check "without an update elsewhere the mount says nothing about it" fails grep -q "local writes" "$WORK/follow.log"
if [ "$BACKEND" = rclone ]; then
  check "without an update elsewhere the cache is kept" test "$(cached_bands hello-world)" -ge "$cached" -a "$cached" -gt 0
fi
"$BIN" eject hello-world >/dev/null 2>&1

if [ "$BACKEND" = rclone ]; then
  "$BIN" stop >/dev/null
  update_elsewhere
  MNT=$("$BIN" mount hello-world 2>"$WORK/follow.log")
  check "after another Mac's update while the drive was stopped, the mount sees the new content" sees_update "$MNT"
  check "and no band of the old image stays in the cache" cache_matches_drive
  "$BIN" eject hello-world >/dev/null 2>&1

  write_here busy
  "$BIN" mount second >/dev/null
  update_elsewhere
  check "an app updated elsewhere does not mount while another app keeps the drive busy" fails "$BIN" mount hello-world
  check "the refusal says it can launch once the other apps are closed" \
    sh -c '"$0" mount hello-world 2>&1 | grep -q "other apps"' "$BIN"
  check "a refused mount keeps the local writes" test -s "$APPS_IN_DRIVE_HOME/shadows/hello-world.shadow"
  check "the refusal has the drive.needs-stop code naming the open app" \
    fails_with "drive.needs-stop name=hello-world task=launch why=apps open=second" "$BIN" mount hello-world
  check "remove waits for the other apps open from the drive" \
    fails_with "drive.needs-stop name=hello-world task=remove why=apps open=second" "$BIN" remove hello-world
  check "stop names the apps open from the drive" fails_with "drive.needs-stop task=stop why=apps open=second" "$BIN" stop
  check "freeing up space waits for the other apps open from the drive" \
    fails_with "drive.needs-stop name=hello-world task=evict why=apps open=second" "$BIN" evict hello-world
  "$BIN" eject second >/dev/null 2>&1
  MNT=$("$BIN" mount hello-world 2>"$WORK/follow.log")
  check "once the other app is closed, the app updated elsewhere mounts with the new content" sees_update "$MNT"
  check "its local writes are dropped then" fails test -e "$MNT/$HERE_FILE"
  check "and no band of the old image stays in its cache" cache_matches_drive
  "$BIN" eject hello-world >/dev/null 2>&1

  write_here prefetched
  update_elsewhere
  "$BIN" prefetch hello-world >/dev/null 2>&1
  check "prefetch after another Mac's update downloads the new image" cache_matches_drive
  MNT=$("$BIN" mount hello-world 2>/dev/null)
  check "prefetch drops the local writes made against the old image" fails test -e "$MNT/$HERE_FILE"
  check "the mount after that prefetch sees the new content" sees_update "$MNT"
  "$BIN" eject hello-world >/dev/null 2>&1
fi
"$BIN" set hello-world cache read >/dev/null

PREVIOUS="$(stored_dir hello-world)/previous"
SUMS="$(stored_dir hello-world)/image.md5"
content_of() {
  local mnt
  mnt=$("$BIN" mount hello-world 2>/dev/null)
  cp "$mnt/$BLOB" "$1"
  "$BIN" eject hello-world >/dev/null 2>&1
}
update_here() {
  local mnt
  head -c 2000000 /dev/urandom >"$WORK/patch"
  mnt=$("$BIN" mount hello-world --writable --discard-shadow)
  dd if="$WORK/patch" of="$mnt/$BLOB" bs=1000000 seek=4 conv=notrunc 2>/dev/null
  "$BIN" eject hello-world >/dev/null 2>&1
}
only_changed_bands_kept() {
  local b n=0 total
  total=$(ls "$(stored_bands)" | wc -l | tr -d ' ')
  for b in $(ls "$PREVIOUS/image/bands"); do
    if [ -f "$(stored_bands)/$b" ] && cmp -s "$PREVIOUS/image/bands/$b" "$(stored_bands)/$b"; then
      echo "band $b is the same in both versions"
      return 1
    fi
    n=$((n + 1))
  done
  echo "$n of $total bands kept"
  test "$n" -gt 0 -a "$n" -lt $((total / 2))
}
same_file() { cmp "$1" "$2"; }
has_previous_field() { test -n "$(field 20)"; }

content_of "$WORK/v0.bin"
v0_sums=$(cat "$SUMS")
update_here
content_of "$WORK/v1.bin"
v1_sums=$(cat "$SUMS")
check "the update changed the app" fails same_file "$WORK/v0.bin" "$WORK/v1.bin"
check "an update session keeps the previous version on the drive" test -s "$PREVIOUS/image.md5"
check "the previous version keeps the fingerprint of the image before the update" test "$(cat "$PREVIOUS/image.md5")" = "$v0_sums"
check "the previous version holds only the blocks the update changed" only_changed_bands_kept
check "the previous version keeps the other files of the image" \
  test -f "$PREVIOUS/image/Info.plist" -a -f "$PREVIOUS/image/token"
check "the copy made for the update session is gone once it ends" \
  sh -c '! ls -d "$0"/previous.* "$1"/staging/hello-world.* 2>/dev/null | grep -q .' "$(stored_dir hello-world)" "$APPS_IN_DRIVE_HOME"
check "porcelain list gives the size of the previous version in the 20th field" eventually has_previous_field
check "status says a previous version is kept and how to go back to it" \
  sh -c '"$0" status hello-world | grep previous | grep -q "rollback hello-world"' "$BIN"

bands_before=$(bands_sum)
"$BIN" mount hello-world --writable --discard-shadow >/dev/null
"$BIN" eject hello-world >/dev/null 2>&1
check "an update session that changes nothing leaves every block as it was" test "$(bands_sum)" = "$bands_before"
check "an update session that changes nothing leaves the fingerprint as it was" test "$(cat "$SUMS")" = "$v1_sums"
check "an update session that changes nothing keeps the version saved before" test "$(cat "$PREVIOUS/image.md5")" = "$v0_sums"
check "an update session that changes nothing is not a new version for this Mac" \
  sh -c '! "$0" status hello-world | grep -q "since this Mac last used it"' "$BIN"

other mount hello-world >/dev/null 2>&1
other eject hello-world >/dev/null 2>&1
MNT=$("$BIN" mount hello-world)
check "rollback refuses while the app is mounted on this Mac" fails "$BIN" rollback hello-world
check "the refusal says to eject it first" sh -c '"$0" rollback hello-world 2>&1 | grep -q "eject"' "$BIN"
"$BIN" eject hello-world >/dev/null 2>&1
foreign_lock "$LOCK" "$(utc_now)"
check "rollback refuses while another Mac writes the app" fails "$BIN" rollback hello-world
check "the refusal names the Mac that writes it" sh -c '"$0" rollback hello-world 2>&1 | grep -q "Faraway Mac"' "$BIN"
rm -f "$LOCK"
check "a refused rollback leaves the image as it was" test "$(cat "$SUMS")" = "$v1_sums"
if [ "$BACKEND" = rclone ]; then
  "$BIN" mount second >/dev/null
  check "rollback waits for the other apps open from the drive" \
    fails_with "drive.needs-stop name=hello-world task=rollback why=apps open=second" "$BIN" rollback hello-world
  "$BIN" eject second >/dev/null 2>&1
fi

write_here rolled
check "rollback goes back to the previous version" "$BIN" rollback hello-world
check "rollback restores the fingerprint of the previous version" test "$(cat "$SUMS")" = "$v0_sums"
check "rollback leaves no write lock on the drive" fails test -e "$LOCK"
check "rollback keeps the version it replaced, to go back to it" test "$(cat "$PREVIOUS/image.md5")" = "$v1_sums"
check "the image matches its checksums after a rollback" "$BIN" verify hello-world
MNT=$("$BIN" mount hello-world 2>/dev/null)
check "rollback restores the exact old content" cmp "$WORK/v0.bin" "$MNT/$BLOB"
check "rollback drops the local writes made against the newer version" fails test -e "$MNT/$HERE_FILE"
if [ "$BACKEND" = rclone ]; then
  check "rollback leaves no block of the newer version in the cache" cache_matches_drive
fi
"$BIN" eject hello-world >/dev/null 2>&1
MNT=$(other mount hello-world 2>"$WORK/follow.log")
check "another Mac follows the rollback" cmp "$WORK/v0.bin" "$MNT/$BLOB"
check "the other Mac says the image changed on the drive" grep -q "changed on the drive" "$WORK/follow.log"
other eject hello-world >/dev/null 2>&1

"$BIN" rollback hello-world >/dev/null 2>&1
check "a second rollback goes back to the version the first one replaced" test "$(cat "$SUMS")" = "$v1_sums"
content_of "$WORK/again.bin"
check "a second rollback restores the newer content" cmp "$WORK/v1.bin" "$WORK/again.bin"

update_here
content_of "$WORK/v2.bin"
check "a second update replaces the saved version with the image before it" test "$(cat "$PREVIOUS/image.md5")" = "$v1_sums"
check "the replaced saved version holds only the blocks the second update changed" only_changed_bands_kept
"$BIN" rollback hello-world >/dev/null 2>&1
content_of "$WORK/back.bin"
check "rollback after the second update restores the content before it" cmp "$WORK/v1.bin" "$WORK/back.bin"
"$BIN" rollback hello-world >/dev/null 2>&1

v2_sums=$(cat "$SUMS")
rm -f "$PREVIOUS/image/bands/$(ls "$PREVIOUS/image/bands" | head -n 1)"
check "rollback refuses a previous version that misses a block" fails "$BIN" rollback hello-world
check "an incomplete previous version has its code" fails_with "rollback.incomplete name=hello-world" "$BIN" rollback hello-world
check "the refusal says the previous version is incomplete" \
  sh -c '"$0" rollback hello-world 2>&1 | grep -q incomplete' "$BIN"
check "a refused incomplete rollback leaves the image as it was" test "$(cat "$SUMS")" = "$v2_sums"
check "a refused incomplete rollback leaves no write lock" fails test -e "$LOCK"
check "the usage names the rollback command" sh -c '"$0" help | grep -qF "rollback <name>"' "$BIN"
update_here
APPS_IN_DRIVE_KEEP_PREVIOUS= "$BIN" rollback hello-world >/dev/null 2>&1
check "after a rollback the version it replaced leaves the drive" fails test -e "$PREVIOUS"
APPS_IN_DRIVE_KEEP_PREVIOUS= update_here
check "once an update checks out, the version before it leaves the drive" fails test -e "$PREVIOUS"
check "after an update that checked out there is nothing to roll back to" \
  fails_with "rollback.none name=hello-world" "$BIN" rollback hello-world

safety_copy_is_small() {
  local said total
  said=$(sed -n 's/^Keeping a copy of the \([0-9]*\) parts .*/\1/p' "$1")
  total=$(ls "$(stored_bands)" | wc -l | tr -d ' ')
  echo "copied ${said:-nothing} of $total bands"
  test -n "$said" && test "$said" -gt 0 -a "$said" -lt $((total / 2))
}
content_of "$WORK/before-keep.bin"
before_keep_sums=$(cat "$SUMS")
MNT=$("$BIN" mount hello-world)
head -c 2000000 /dev/urandom | dd of="$MNT/$BLOB" bs=1000000 seek=6 conv=notrunc 2>/dev/null
"$BIN" eject hello-world >/dev/null
APPS_IN_DRIVE_KEEP_PREVIOUS=1 "$BIN" keep-changes hello-world 2>"$WORK/keep-copy.log" >/dev/null
check "before writing, keep-changes copies only the parts of the image it writes into, not the whole image" \
  safety_copy_is_small "$WORK/keep-copy.log"
check "the version before keep-changes can be kept on the drive" has_previous_field
check "the version kept by keep-changes holds only the parts that changed" only_changed_bands_kept
check "rollback after keep-changes goes back to the image as it was" "$BIN" rollback hello-world
check "rollback after keep-changes restores the fingerprint from before it" test "$(cat "$SUMS")" = "$before_keep_sums"
content_of "$WORK/after-keep-rollback.bin"
check "rollback after keep-changes restores the exact old content" cmp "$WORK/before-keep.bin" "$WORK/after-keep-rollback.bin"
APPS_IN_DRIVE_KEEP_PREVIOUS= "$BIN" rollback hello-world >/dev/null 2>&1

junk_on_drive() { find "$(stored_dir hello-world)" -name '._*' -not -path '*/previous/*' | grep .; }
printf 'xattrs' >"$(stored_bands)/._0"
printf 'xattrs' >"$(stored_dir hello-world)/._image"
check "a ._ file macOS leaves on the drive does not fail the check" "$BIN" verify hello-world
printf '%s  bands/._0\n' "$(printf xattrs | md5 -q)" >>"$SUMS"
LC_ALL=C sort -k2 -o "$SUMS" "$SUMS"
md5 -q "$SUMS" >"$APPS_IN_DRIVE_HOME/state/hello-world.image-version"
check "a fingerprint that still lists a ._ file checks out" "$BIN" verify hello-world
"$BIN" tidy hello-world >"$WORK/tidy.log" 2>&1
check "tidy removes the ._ files macOS left on the drive" fails junk_on_drive
check "tidy takes them out of the fingerprint" fails grep -q '\._' "$SUMS"
check "after tidy the image checks out" "$BIN" verify hello-world
check "after tidy this Mac still takes the image as the one it knows" fails grep -q 'changed on the drive' "$WORK/tidy.log"
"$BIN" verify hello-world >"$WORK/after-tidy.log" 2>&1
check "after tidy nothing is downloaded again" fails grep -q 'changed on the drive' "$WORK/after-tidy.log"

SESSIONS="$APPS_IN_DRIVE_HOME/state/tally.sessions"
session() { sed -n "$1p" "$SESSIONS" | cut -f"$2"; }
last_session() { tail -n 1 "$SESSIONS" | cut -f"$1"; }
session_end() {
  date -u -r $(($(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$(session "$1" 1)" +%s) + $(printf '%.0f' "$(session "$1" 5)"))) +%Y-%m-%dT%H:%M:%SZ
}
session_fields() { sed -n "$1p" "$SESSIONS" | awk -F'\t' '{ print NF }'; }
is_seconds() { printf '%s\n' "$1" | grep -qxE '[0-9]+(\.[0-9]+)?'; }
is_kb() { printf '%s\n' "$1" | grep -qxE '[0-9]+'; }
well_formed() {
  sed -n "$1p" "$SESSIONS"
  printf '%s\n' "$(session "$1" 1)" | grep -qxE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' &&
    test "$(session_fields "$1")" = 6 && is_seconds "$(session "$1" 3)" && is_seconds "$(session "$1" 5)" &&
    is_kb "$(session "$1" 6)"
}
at_least() { awk -v a="$1" -v b="$2" -v d="${3:-0}" 'BEGIN { exit !(a + 0 >= b + d) }'; }
cat >"$WORK/slow-open" <<'OPEN'
#!/bin/sh
if [ "$1" = -W ]; then waits=1; shift; fi
printf '%s\n' "$*" >>"$(dirname "$0")/opens.log"
sleep 1
"$1/Contents/MacOS/hello" &
if [ -n "${waits:-}" ]; then wait; fi
OPEN
chmod +x "$WORK/slow-open"
mkdir -p "$WORK/src5"
make_fake_app "$WORK/src5" >/dev/null 2>&1
printf '#!/bin/sh\necho started >>"%s/launches.log"\nsleep 2\n' "$WORK" >"$WORK/src5/Hello World.app/Contents/MacOS/hello"
codesign --force --deep -s - "$WORK/src5/Hello World.app" >/dev/null 2>&1

"$BIN" pack "$WORK/src5/Hello World.app" --name tally --band-mb 1 >/dev/null 2>&1
check "an app never launched on this Mac has no session history" fails test -e "$SESSIONS"
check "porcelain list gives 25 fields, the last launch and last use empty before any session" \
  test "$("$BIN" list --porcelain | awk -F'\t' '$1 == "tally" { print NF }')|$(field_of tally 18)$(field_of tally 19)$(field_of tally 23)" = "25|"
check "porcelain list gives no pending shrink for an app never opened" test "$(field_of tally 24)" = 0
check "stats says when no session is recorded yet" sh -c '"$0" stats tally 2>&1 | grep -qi "no session"' "$BIN"
APPS_IN_DRIVE_OPEN="$WORK/slow-open" "$BIN" run tally --wait >/dev/null 2>&1
check "a session launched with run --wait leaves one line in the history" test "$(wc -l <"$SESSIONS" | tr -d ' ')" = 1
check "the session line is well formed" well_formed 1
check "the first session on this Mac is recorded as such" test "$(session 1 2)" = first
check "the launch time counts until the app runs" at_least "$(session 1 4)" "$(session 1 3)" 1
check "the launch time stops when the app starts, not when it quits" at_least "$(session 1 5)" "$(session 1 4)" 2
check "run --wait asks macOS to open the app once" test "$(wc -l <"$WORK/opens.log" | tr -d ' ')" = 1
check "run --wait starts the app once" test "$(wc -l <"$WORK/launches.log" | tr -d ' ')" = 1
if [ "$BACKEND" = rclone ]; then
  check "a cold session records what it downloaded" test "$(session 1 6)" -gt 10000
fi
check "porcelain list gives the launch time of the last session" test "$(field_of tally 18)" = "$(session 1 4)"
check "porcelain list gives what the last session downloaded" test "$(field_of tally 19)" = "$(session 1 6)"
check "porcelain list gives when the app was last used: the end of its last session" \
  test "$(field_of tally 23)" = "$(session_end 1)"

"$BIN" mount tally >/dev/null
"$BIN" eject tally >/dev/null 2>&1
check "a mount alone is recorded too" well_formed 2
check "a mount alone has no launch time" test -z "$(session 2 4)"
check "a mount alone is recorded as a normal session" test "$(session 2 2)" = normal
check "a mount alone counts as a use" test "$(field_of tally 23)" = "$(session_end 2)"
check "porcelain list keeps the launch time of the last launched session" test "$(field_of tally 18)" = "$(session 1 4)"
tally_sums=$(cat "$(stored_dir tally)/image.md5")
"$BIN" mount tally --writable --discard-shadow >/dev/null
"$BIN" eject tally >/dev/null 2>&1
check "a writable session is recorded with its kind" test "$(session 3 2)" = writable
check "a writable session line is well formed" well_formed 3
check "an update session that changes nothing leaves no previous version" fails test -e "$(stored_dir tally)/previous"
check "an update session that changes nothing leaves no copy of the image behind" \
  sh -c '! ls -d "$0"/previous* "$1"/staging/tally.* 2>/dev/null | grep -q .' "$(stored_dir tally)" "$APPS_IN_DRIVE_HOME"
check "an update session that changes nothing keeps the fingerprint" test "$(cat "$(stored_dir tally)/image.md5")" = "$tally_sums"
check "the porcelain list shows no previous version after it" test -z "$(field_of tally 20)"

if [ "$BACKEND" = rclone ]; then
  "$BIN" evict tally >/dev/null 2>&1
  "$BIN" set tally cache all >/dev/null
  "$BIN" prefetch tally >/dev/null 2>&1
  check "a full download is recorded as a prefetch" test "$(last_session 2)" = prefetch
  check "a full download does not count as a use" \
    test "$(field_of tally 23)" = "$(session_end $(($(wc -l <"$SESSIONS") - 1)))"
  check "a prefetch line has no mount or launch time" test -z "$(last_session 3)$(last_session 4)"
  check "a prefetch records what it downloaded" test "$(last_session 6)" -gt 10000
  APPS_IN_DRIVE_OPEN=true "$BIN" run tally --wait >/dev/null 2>&1
  check "a warm session records next to nothing downloaded" test "$(last_session 6)" -lt 100
  "$BIN" set tally cache read >/dev/null
else
  "$BIN" prefetch tally >/dev/null 2>&1
  check "a prefetch with nothing to download records nothing" test "$(last_session 2)" != prefetch
fi

check "stats lists every session" test "$("$BIN" stats tally | grep -cE '(first|normal|writable|prefetch)')" = "$(wc -l <"$SESSIONS" | tr -d ' ')"
check "stats lists the newest session first" \
  test "$("$BIN" stats tally | grep -m 1 -oE '(first|normal|writable|prefetch)')" = "$(last_session 2)"
check "stats sums up the sessions" sh -c '"$0" stats tally | grep -i "average launch" | grep -i downloaded' "$BIN"
check "stats shows the start of a session in local time" \
  sh -c '"$0" stats tally | grep -qF "$1"' "$BIN" "$(date -r "$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$(session 1 1)" +%s)" '+%Y-%m-%d %H:%M')"
check "stats --porcelain prints the raw history" test "$("$BIN" stats tally --porcelain)" = "$(cat "$SESSIONS")"
check "the usage names the stats command" sh -c '"$0" help | grep -qF "stats <name>"' "$BIN"

for i in $(seq 1 120); do printf '2000-01-01T00:00:00Z\tnormal\t1.0\t2.0\t60.0\t0\n'; done >>"$SESSIONS"
"$BIN" mount tally >/dev/null
"$BIN" eject tally >/dev/null 2>&1
check "the session history keeps the last 100 sessions" test "$(wc -l <"$SESSIONS" | tr -d ' ')" = 100
check "the newest session stays in a full history" test "$(last_session 1)" != 2000-01-01T00:00:00Z
check "porcelain list reads the launch time from the end of a full history" test "$(field_of tally 18)" = 2.0

: >"$WORK/launches.log"
APPS_IN_DRIVE_OPEN="$WORK/slow-open" "$BIN" run tally --wait >/dev/null 2>&1 &
engine=$!
eventually test -s "$WORK/launches.log"
kill -TERM "$engine"
wait "$engine" 2>/dev/null || true
check "stopping run --wait stops the open it waits on" eventually fails pgrep -f "$WORK/slow-open"
check "the app can be ejected once it quits" eventually "$BIN" eject tally
"$BIN" list >/dev/null 2>&1

RIOT="$WORK/riot/Riot Client.app"
RIOT_LINK="$WORK/apps6/Client Riot.app"
RELAUNCH_APP="$APPS_IN_DRIVE_HOME/mnt/relaunch/Hello World.app"
RELAUNCH_LOG="$WORK/relaunch.log"
mkdir -p "$WORK/src6" "$RIOT/Contents/MacOS" "$WORK/apps6"
make_fake_app "$WORK/src6" >/dev/null 2>&1
cat >"$WORK/shell-host.c" <<'C'
#include <sys/wait.h>
#include <unistd.h>
int main(int argc, char **argv) {
  int status = 0;
  pid_t child = fork();
  if (child == 0) {
    argv[0] = "/bin/sh";
    execv("/bin/sh", argv);
    _exit(127);
  }
  waitpid(child, &status, 0);
  return WEXITSTATUS(status);
}
C
cc -o "$WORK/shell-host" "$WORK/shell-host.c"
cp "$WORK/shell-host" "$WORK/src6/Hello World.app/Contents/MacOS/worker"
codesign --force --deep -s - "$WORK/src6/Hello World.app" >/dev/null 2>&1
cp "$WORK/shell-host" "$RIOT/Contents/MacOS/riot"
ln -s "$RIOT" "$RIOT_LINK"
"$BIN" pack "$WORK/src6/Hello World.app" --name relaunch --band-mb 1 >/dev/null 2>&1
"$BIN" link relaunch "$WORK/apps6/Hello World.app" >/dev/null 2>&1
"$BIN" set relaunch launch "$RIOT_LINK" >/dev/null
cat >"$WORK/riot.sh" <<RIOT
if [ "\$1" != --restarted ]; then
  "$RIOT/Contents/MacOS/riot" "\$0" --restarted </dev/null >/dev/null 2>&1 &
  sleep 1
  exit 0
fi
mounted() { if test -x "$RELAUNCH_APP/Contents/MacOS/worker"; then echo "\$1 mounted"; else echo "\$1 ejected"; fi >>"$RELAUNCH_LOG"; }
sleep 2
mounted start
"$WORK/apps6/Hello World.app/Contents/MacOS/worker" -c 'sleep 8' </dev/null >/dev/null 2>&1 &
"$RELAUNCH_APP/Contents/MacOS/worker" -c 'sleep 1'
mounted end
RIOT
printf '#!/bin/sh\n[ "$1" != -W ] || shift\nexec "$1/Contents/MacOS/riot" "%s"\n' "$WORK/riot.sh" >"$WORK/relaunch-open"
printf '#!/bin/sh\n[ "$1" != -W ] || shift\nexec "$1/Contents/MacOS/riot" -c "sleep 1; :"\n' >"$WORK/brief-open"
chmod +x "$WORK/relaunch-open" "$WORK/brief-open"

relaunch_exit=0
APPS_IN_DRIVE_OPEN="$WORK/relaunch-open" "$BIN" run relaunch --wait >"$WORK/relaunch-run.log" 2>&1 || relaunch_exit=$?
check "run --wait keeps the image while a launcher that relaunched itself runs" grep -qx "start mounted" "$RELAUNCH_LOG"
check "run --wait keeps the image while the relaunched launcher runs the app from the mount" \
  grep -qx "end mounted" "$RELAUNCH_LOG"
check "run --wait lasts while the app runs through its link after the launcher quits" \
  fails pgrep -f "$WORK/apps6/Hello World.app/Contents/MacOS/worker"
check "run --wait ends cleanly once the last of them quits" sh -c 'cat "$1"; test "$0" = 0' "$relaunch_exit" "$WORK/relaunch-run.log"
check "run --wait ejects the image once the last of them quits" test "$(field_of relaunch 7)" = 0
check "run --wait records the launch time of a launcher that relaunches itself" test -n "$(field_of relaunch 18)"

perl -e 'sleep 120' "$RELAUNCH_APP/Contents/Resources/blob.bin" &
stray=$!
APPS_IN_DRIVE_OPEN="$WORK/brief-open" "$BIN" run relaunch --wait >/dev/null 2>&1
check "a process that only names the image in its arguments does not hold run --wait" kill -0 "$stray"
check "run --wait ejects the image while that process still runs" test "$(field_of relaunch 7)" = 0
kill "$stray"
wait "$stray" 2>/dev/null || true

export APPS_IN_DRIVE_LAUNCH_QUIET=8
mkdir -p "$WORK/src7"
make_fake_app "$WORK/src7" >/dev/null 2>&1
cat >"$WORK/src7/Hello World.app/Contents/MacOS/hello" <<APP
#!/bin/sh
blob="\$(dirname "\$0")/../Resources/blob.bin"
head -c 2000000 "\$blob" >/dev/null
touch "$WORK/staged-a"
for i in \$(seq 1 120); do [ -e "$WORK/staged-go" ] && break; sleep 0.5; done
tail -c 3000000 "\$blob" >/dev/null
APP
codesign --force --deep -s - "$WORK/src7/Hello World.app" >/dev/null 2>&1
"$BIN" pack "$WORK/src7/Hello World.app" --name staged --band-mb 1 >/dev/null 2>&1
staged_run() {
  rm -f "$WORK/staged-a" "$WORK/staged-go"
  APPS_IN_DRIVE_OPEN="$WORK/slow-open" "$BIN" run staged --wait >"$WORK/staged.log" 2>&1 &
  staged=$!
}
staged_end() { touch "$WORK/staged-go"; wait "$staged"; }
launch_settled() { local i; for i in $(seq 1 120); do test -e "$APPS_IN_DRIVE_HOME/state/staged.launch-reads" && return 0; sleep 0.5; done; return 1; }
until_cached() { local i; for i in $(seq 1 120); do all_cached "$@" >/dev/null 2>&1 && return 0; sleep 0.5; done; all_cached "$@"; }
launch_list() { cat "$(stored_dir staged)/launch-bands"; }
later_list() { comm -23 <(sort "$(stored_dir staged)/startup-bands") <(launch_list | sort); }
staged_run
eventually test -e "$WORK/staged-a"
staged_end
check "the first launch on this Mac learns no launch list" fails test -e "$(stored_dir staged)/launch-bands"
staged_run
check "a launch that settles is noticed" launch_settled
staged_end
check "a session launched with run --wait learns what the app reads while it launches" test -s "$(stored_dir staged)/launch-bands"
check "the launch list leaves out what the app reads once its launch settled" test -n "$(later_list)"
check "the launch list is part of the startup list" test -z "$(comm -23 <(launch_list | sort) <(sort "$(stored_dir staged)/startup-bands"))"
check "the launch watch leaves nothing behind" \
  sh -c '! ls "$0"/state/staged.watcher* "$0"/state/staged.launch-reads "$0"/state/staged.deferred 2>/dev/null | grep -q .' "$APPS_IN_DRIVE_HOME"
check "status says which startup bands are prefetched before the app opens" \
  sh -c '"$0" status staged | grep -q "before the app opens"' "$BIN"
if [ "$BACKEND" = rclone ]; then
  launch_before=$(launch_list)
  "$BIN" evict staged >/dev/null 2>&1
  export APPS_IN_DRIVE_STEPS=1
  staged_run
  eventually test -e "$WORK/staged-a"
  check "a later launch prefetches only what the app reads while it launches before it opens" \
    grep -qx "Prefetching what the app reads at launch: $(launch_list | wc -l | tr -d ' ') bands, .*" "$WORK/staged.log"
  check "the rest of the startup list downloads once the launch settled, before the app reads it" \
    until_cached staged $(later_list)
  check "run --wait reports the background download until it is done" eventually \
    awk -F'[ =]' '$1 == "@background" && $3 > 0 && $3 == $5 { found = 1 } END { exit !found }' "$WORK/staged.log"
  staged_end
  unset APPS_IN_DRIVE_STEPS
  check "a launch whose reads came from the prefetch keeps the launch list" test "$(launch_list)" = "$launch_before"

  unread=$(comm -23 <(ls "$(stored_dir staged)/image/bands" | sort) <(sort "$(stored_dir staged)/startup-bands") | head -n 1)
  printf '%s\n' "$unread" >>"$(stored_dir staged)/launch-bands"
  export APPS_IN_DRIVE_RECENT_SESSIONS=1
  staged_run
  launch_settled
  staged_end
  unset APPS_IN_DRIVE_RECENT_SESSIONS
  check "the launch list forgets what the app did not read while it launched in its last sessions" \
    fails grep -qx "$unread" "$(stored_dir staged)/launch-bands"
  check "the launch list keeps what the app read while it launched" test -s "$(stored_dir staged)/launch-bands"

  "$BIN" evict staged >/dev/null 2>&1
  limit=$(($(launch_list | wc -l) * 1024 + 512))
  "$BIN" set staged cache-limit "${limit}K" >/dev/null 2>&1
  staged_run
  launch_settled
  check "a launch under a cache limit downloads nothing in the background past the limit" \
    eventually sh -c 'test ! -e "$0" || ! kill -0 "$(cat "$0")" 2>/dev/null' "$APPS_IN_DRIVE_HOME/state/staged.watcher"
  check "a launch under a cache limit still prefetches everything the app reads while it launches" \
    sh -c 'test -z "$(comm -23 <(sort "$1") <(find "$0/cache/vfs" -path "*/staged/image/bands/*" -type f | sed "s#.*/##" | sort))"' \
    "$APPS_IN_DRIVE_HOME" "$(stored_dir staged)/launch-bands"
  check "and the background download stays under the limit" under_limit staged "$limit"
  staged_end
  "$BIN" set staged cache-limit none >/dev/null 2>&1
fi
unset APPS_IN_DRIVE_LAUNCH_QUIET

mv "$APPS_IN_DRIVE_ROOT/hello-world/apps-in-drive.conf" "$APPS_IN_DRIVE_ROOT/hello-world/appdrive.conf"
check "list still finds an app whose settings file has the old name" sh -c '"$0" list | grep -q hello-world' "$BIN"
check "the old settings file of an app is renamed on the drive" \
  sh -c 'test -f "$0/hello-world/apps-in-drive.conf" && ! test -e "$0/hello-world/appdrive.conf"' "$APPS_IN_DRIVE_ROOT"

mkdir -p "$WORK/src3"
make_fake_app "$WORK/src3" >/dev/null 2>&1
APPS_IN_DRIVE_STEPS=1 "$BIN" pack "$WORK/src3/Hello World.app" --name third --band-mb 1 >/dev/null 2>"$WORK/steps.log"
check "pack announces its steps in order" test "$(grep '^@' "$WORK/steps.log" | tr '\n' ' ')" = "@copy @check @upload @verify "
rm "$(stored_dir third)/image.md5"
check "verify refuses an image without a fingerprint" fails "$BIN" verify third
check "an image without a fingerprint has its code and the size a full check downloads" \
  sh -c 'APPS_IN_DRIVE_STEPS=1 "$0" verify third 2>&1 >/dev/null | grep -qE "^@error check.no-checksums name=third bytes=[1-9][0-9]{6,}$"' "$BIN"
check "a deep verify checks the app signature and records a fingerprint" \
  sh -c '"$0" verify third --deep && test -s "$1/image.md5"' "$BIN" "$(stored_dir third)"
check "a deep verify leaves no write lock on the drive" fails test -e "$(stored_dir third)/write.lock"
check "a deep verify leaves the app unmounted" test "$(field_of third 7)" = 0
check "verify passes once the deep verify recorded a fingerprint" "$BIN" verify third
cp "$(stored_dir third)/image/bands/0" "$WORK/third-band-0"
printf x >>"$(stored_dir third)/image/bands/0"
check "verify catches a damaged block" fails "$BIN" verify third
check "a failed check gives its code and how many files differ" fails_with "check.failed name=third bad=1" "$BIN" verify third
failed_check_time() { field_of third 21 | grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'; }
check "porcelain list gives the time of a failed check in the 21st field" failed_check_time
check "porcelain list gives the number of files a failed check found in the 22nd field" test "$(field_of third 22)" = 1
check "status says the last check failed" sh -c '"$0" status third | grep -q "last check failed"' "$BIN"
cp "$WORK/third-band-0" "$(stored_dir third)/image/bands/0"
check "verify passes once the block is put back" "$BIN" verify third
check "a passing check clears the failed one" test -z "$(field_of third 21)"
printf x >>"$(stored_dir third)/image/bands/0"
"$BIN" verify third >/dev/null 2>&1 || true
check "pack --replace puts a new image in place of a damaged one" \
  "$BIN" pack "$WORK/src3/Hello World.app" --name third --band-mb 1 --replace
check "the image put in place of a damaged one passes its check" "$BIN" verify third
check "pack --replace leaves no failed check behind" test -z "$(field_of third 21)"
check "checking an upload that is not on the drive has its code" \
  fails_with "move.not-listed-yet name=ghost" env APPS_IN_DRIVE_LIST_WAIT=2 "$BIN" pack --name ghost --check-upload
check "checking an upload that is on the drive checks its image" "$BIN" pack --name third --check-upload

mkdir -p "$WORK/src4" "$WORK/no-apps"
make_fake_app "$WORK/src4" >/dev/null 2>&1
SELF_MODIFIED="$WORK/src4/Hello World.app"
printf 'patched by the game itself' >>"$SELF_MODIFIED/Contents/Resources/lib/v1/data"
check "the self-modified test app has an invalid signature" fails codesign --verify --deep --strict "$SELF_MODIFIED"
"$BIN" pack "$SELF_MODIFIED" --name fourth --band-mb 1 >/dev/null 2>&1
rm "$(stored_dir fourth)/image.md5"
export APPS_IN_DRIVE_APP_FOLDERS="$WORK/no-apps"
check "a deep verify of an app with an invalid signature fails without an installed copy" fails "$BIN" verify fourth --deep
check "a deep verify without an installed copy has its code" \
  fails_with "check.no-installed-copy name=fourth signature=invalid" "$BIN" verify fourth --deep
check "the failure points to the file-by-file check" \
  sh -c '"$0" verify fourth --deep 2>&1 | grep -qF -- "--against"' "$BIN"
check "a deep verify falls back to comparing files with the installed copy" \
  sh -c '"$0" verify fourth --deep --against "$1" >/dev/null 2>&1 && test -s "$2/image.md5"' "$BIN" "$SELF_MODIFIED" "$(stored_dir fourth)"
check "verify passes once the file-by-file check recorded a fingerprint" "$BIN" verify fourth
rm "$(stored_dir fourth)/image.md5"
check "a deep verify finds the installed copy in the app folders" \
  sh -c 'APPS_IN_DRIVE_APP_FOLDERS="$1" "$0" verify fourth --deep >/dev/null 2>&1' "$BIN" "$WORK/src4"
rm "$(stored_dir fourth)/image.md5"
VARIANT="$WORK/variant/Hello World.app"
variant() { rm -rf "$WORK/variant"; mkdir -p "$WORK/variant"; ditto "$SELF_MODIFIED" "$VARIANT"; }
differs() { "$BIN" verify fourth --deep --against "$VARIANT" >/dev/null 2>&1 && return 1; ! test -e "$(stored_dir fourth)/image.md5"; }
variant
mkdir "$VARIANT/Contents/Resources/empty folder"
check "a deep verify with spaces and an empty folder in the copy reports the folder as a difference" differs
variant
printf 'changed since' >>"$VARIANT/Contents/Resources/blob.bin"
check "the file-by-file check catches a file whose content differs" differs
check "a copy that differs has its code, how many lines and how many files differ" \
  fails_with "check.copy-differs name=fourth diff=2 files=1" "$BIN" verify fourth --deep --against "$VARIANT"
variant
rm "$VARIANT/Contents/Resources/lib/v1/data"
check "the file-by-file check catches a file missing from the installed copy" differs
variant
ln -sfn elsewhere "$VARIANT/Contents/Resources/lib/current"
check "the file-by-file check catches a link that points elsewhere" differs
variant
chmod 600 "$VARIANT/Contents/MacOS/hello"
check "the file-by-file check catches a lost executable bit" differs
variant
chmod 000 "$VARIANT/Contents/Resources/blob.bin"
check "the file-by-file check fails when a file cannot be read" differs
check "an unreadable copy has its code" \
  fails_with "check.copy-unreadable name=fourth" "$BIN" verify fourth --deep --against "$VARIANT"
chmod 644 "$VARIANT/Contents/Resources/blob.bin"
check "an unreadable file is reported as such" \
  sh -c 'chmod 000 "$1/Contents/Resources/blob.bin"; "$0" verify fourth --deep --against "$1" 2>&1 | grep -q "could not be read"; r=$?; chmod 644 "$1/Contents/Resources/blob.bin"; exit $r' "$BIN" "$VARIANT"
check "the file-by-file check leaves the app unmounted" test "$(field_of fourth 7)" = 0
check "the file-by-file check refuses a copy that is not an app" \
  fails_with "check.not-an-app" "$BIN" verify fourth --deep --against "$WORK/src4"
check "a chosen copy that is gone has its code" \
  fails_with "check.copy-missing name=fourth" "$BIN" verify fourth --deep --against "$WORK/gone/Hello World.app"
unset APPS_IN_DRIVE_APP_FOLDERS

if [ "$BACKEND" = rclone ]; then
  "$BIN" stop >/dev/null
  NOMOUNT="$WORK/nomount"
  mkdir -p "$NOMOUNT"
  cat >"$NOMOUNT/rclone" <<EOF
#!/bin/bash
if [ "\$1" = serve ]; then
  while [ \$# -gt 0 ]; do [ "\$1" != --log-file ] || log=\$2; shift; done
  echo "2026/12/06 10:00:00 ERROR : dial tcp: lookup bucket.example: no such host" >>"\$log"
  exit 1
fi
exec "$(command -v rclone)" "\$@"
EOF
  chmod +x "$NOMOUNT/rclone"
  check "a drive that does not mount has its code" fails_with "drive.unreachable" env PATH="$NOMOUNT:$PATH" "$BIN" list
  check "a drive that does not mount shows the error rclone logged" \
    sh -c 'PATH="$0:$PATH" "$1" list 2>&1 | grep -q "no such host"' "$NOMOUNT" "$BIN"
  check "an engine call that mounts the drive does not keep its output pipe open" \
    perl -e 'alarm 60; exec @ARGV' sh -c '"$0" list 2>&1 | cat >/dev/null' "$BIN"
fi

if [ "$BACKEND" = folder ]; then
  USER_HOME="$WORK/user"
  OLD_HOME="$USER_HOME/Library/Application Support/AppDrive"
  NEW_HOME="$USER_HOME/Library/Application Support/apps-in-drive"
  OLD_CLOUD="$USER_HOME/Library/Mobile Documents/com~apple~CloudDocs/AppDrive"
  NEW_CLOUD="$USER_HOME/Library/Mobile Documents/com~apple~CloudDocs/apps-in-drive"
  mkdir -p "$OLD_HOME/state" "$OLD_HOME/mnt/legacy" "$OLD_CLOUD/legacy/image/bands" "$WORK/apps"
  printf 'provider=icloud\n' >"$OLD_HOME/drive.conf"
  printf 'app=Legacy.app\n' >"$OLD_CLOUD/legacy/appdrive.conf"
  ln -s "$OLD_HOME/mnt/legacy/Legacy.app" "$WORK/apps/Legacy.app"
  printf '%s\n' "$WORK/apps/Legacy.app" >"$OLD_HOME/state/legacy.link"
  as_user() { env -u APPS_IN_DRIVE_HOME -u APPS_IN_DRIVE_ROOT -u APPS_IN_DRIVE_REMOTE HOME="$USER_HOME" "$BIN" "$@"; }

  hdiutil create -quiet -size 1m -fs APFS -volname legacy "$WORK/legacy.dmg"
  hdiutil attach -quiet -nobrowse -mountpoint "$OLD_HOME/mnt/legacy" "$WORK/legacy.dmg"
  lists_legacy() { as_user list 2>/dev/null | grep -q '^legacy '; }
  check "commands still work while an image is mounted from the old folder" lists_legacy
  check "the old folders stay in place while an image is mounted from them" test -d "$OLD_HOME/mnt/legacy"
  check "porcelain drive says files of the older version still wait to move" \
    test "$(as_user drive --porcelain | cut -f7)" = legacy
  check "migrate refuses with its code while an image is mounted from the old folder" \
    fails_with legacy.migrate-blocked as_user migrate
  hdiutil detach -quiet "$OLD_HOME/mnt/legacy"

  check "list finds an app packed by the old version" lists_legacy
  check "the old local folder moves to the new name" sh -c '! test -e "$0" && test -f "$1/drive.conf"' "$OLD_HOME" "$NEW_HOME"
  check "the old iCloud folder moves to the new name" sh -c '! test -e "$0" && test -d "$1/legacy"' "$OLD_CLOUD" "$NEW_CLOUD"
  check "the app settings file in iCloud gets the new name" test -f "$NEW_CLOUD/legacy/apps-in-drive.conf"
  check "links to the old mount point follow the move" test "$(readlink "$WORK/apps/Legacy.app")" = "$NEW_HOME/mnt/legacy/Legacy.app"
  check "migrate can run again once everything moved" as_user migrate
  check "porcelain drive says nothing waits to move once the old folder moved" \
    test -z "$(as_user drive --porcelain | cut -f7)"
fi

if [ "$BACKEND" = rclone ]; then
  "$BIN" list >/dev/null 2>&1
  mkdir -p "$WORK/remote/taken"
  printf 'app=Other.app\n' >"$WORK/remote/taken/apps-in-drive.conf"
  check "pack refuses a name the remote already holds, even before the mounted listing shows it" \
    fails "$BIN" pack "$SRC" --name taken --band-mb 1
  check "a refused pack leaves nothing in the local staging area" test -z "$(ls -A "$APPS_IN_DRIVE_HOME/staging" 2>/dev/null)"
  check "list --porcelain goes on past an app folder that holds no image" \
    sh -c '"$0" list --porcelain | cut -f1 | grep -qx third' "$BIN"
fi
if [ "$BACKEND" = rclone ]; then
  SPARE="$APPS_IN_DRIVE_HOME/drives/spare"
  mounted_at() { mount | grep -qF " on $1 ("; }
  drives_has() { "$BIN" drives --porcelain | cut -f1-3 | grep -qxF "$1"; }
  lists_on() { "$BIN" "$@" list --porcelain | cut -f1 | grep -qx spare; }
  mkdir -p "$WORK/remote-b" "$WORK/remote-c"
  rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.drive"
  "$BIN" list --porcelain >/dev/null
  check "list records the drive of the apps it finds" test "$(cat "$APPS_IN_DRIVE_HOME/state/hello-world.drive")" = main
  check "use with --drive adds a second drive" "$BIN" --drive spare use "$WORK/remote-b"
  check "the second drive keeps its settings in its own folder" grep -qx "remote=$WORK/remote-b" "$SPARE/drive.conf"
  check "adding a drive leaves the main drive as it was" grep -qx "remote=$WORK/remote" "$APPS_IN_DRIVE_HOME/drive.conf"
  check "drives lists the main drive" drives_has "main	rclone	$WORK/remote"
  check "drives lists the second drive" drives_has "spare	rclone	$WORK/remote-b"
  printf 'name=Spare drive\n' >>"$SPARE/drive.conf"
  check "drives gives the name of a drive" sh -c '"$0" drives --porcelain | grep "^spare	" | cut -f6 | grep -qx "Spare drive"' "$BIN"
  mkdir -p "$APPS_IN_DRIVE_HOME/drives/b2"
  printf 'provider=s3\nendpoint=https://s3.eu-central-003.backblazeb2.com\nbucket=apps\n' >"$APPS_IN_DRIVE_HOME/drives/b2/drive.conf"
  check "drives gives the storage service of a drive" \
    sh -c '"$0" drives --porcelain | grep "^b2	" | cut -f7 | grep -qx backblaze' "$BIN"
  check "drives gives no storage service for a local folder" \
    sh -c 'test -z "$("$0" drives --porcelain | grep "^spare	" | cut -f7)"' "$BIN"
  rm -rf "$APPS_IN_DRIVE_HOME/drives/b2"
  ditto "$SRC" "$WORK/src3/Spare.app"
  check "pack with --drive stores the app on that drive" "$BIN" --drive spare pack "$WORK/src3/Spare.app" --band-mb 1
  check "the app is in the second drive's remote" test -f "$WORK/remote-b/spare/apps-in-drive.conf"
  check "the app is not in the main drive's remote" fails test -e "$WORK/remote/spare"
  check "list shows the main drive's apps only" fails lists_on
  check "list with --drive shows that drive's apps" lists_on --drive spare
  MNT_B=$("$BIN" mount spare)
  check "an app opens from its own drive without --drive" \
    cmp -s "$SRC/Contents/Resources/blob.bin" "$MNT_B/Spare.app/Contents/Resources/blob.bin"
  check "the second drive has its own mount" mounted_at "$SPARE/drive"
  check "the second drive has its own cache" test -d "$SPARE/cache/vfs"
  "$BIN" mount hello-world >/dev/null
  check "both drives are mounted at once" sh -c 'mount | grep -qF " on $0 (" && mount | grep -qF " on $1 ("' \
    "$APPS_IN_DRIVE_ROOT" "$SPARE/drive"
  "$BIN" eject hello-world >/dev/null
  check "status finds the app on its drive" "$BIN" status spare
  "$BIN" eject spare >/dev/null
  check "pack refuses a name used on another drive" fails "$BIN" pack "$WORK/src3/Spare.app" --band-mb 1
  check "an unknown drive is refused" fails "$BIN" --drive nope list
  check "a drive name is lowercase letters, digits and dashes" fails "$BIN" --drive ../x use "$WORK/remote-c"
  check "iCloud Drive can only be the main drive" fails_with "drives.icloud-not-main id=cloud" "$BIN" --drive cloud use icloud
  check "a drive is not added on storage that does not answer" \
    fails_with "drives.unreachable id=nowhere" "$BIN" --drive nowhere use "$WORK/missing-remote"
  check "the main drive cannot be removed" fails_with "drives.main" "$BIN" drives remove main
  check "a drive that holds apps cannot be removed" fails_with "drives.has-apps id=spare apps=spare" "$BIN" drives remove spare
  check "an unknown drive cannot be removed" fails_with "drives.unknown id=nope" "$BIN" drives remove nope
  "$BIN" mount spare >/dev/null
  check "move refuses an app that is open" fails "$BIN" move spare --to main
  "$BIN" eject spare >/dev/null
  check "move refuses an unknown drive" fails_with "move.no-drive name=spare to=nope" "$BIN" move spare --to nope
  check "move refuses the drive the app is already on" fails_with "move.already-there name=spare to=spare" "$BIN" move spare --to spare
  chmod a-w "$WORK/remote-b/spare/image/bands"
  check "a move whose old copy cannot be removed reports it" \
    fails_with "move.old-copy-left name=spare from=spare to=main" "$BIN" move spare --to main
  chmod -R u+w "$WORK/remote-b/spare"
  check "the app is on the new drive once the copy is checked" test -f "$WORK/remote/spare/apps-in-drive.conf"
  check "the app opens from its new drive" lists_on
  check "the old drive no longer lists the app" fails lists_on --drive spare
  check "running the move again removes the old copy" "$BIN" move spare --to main
  check "the old copy left the old drive" fails test -e "$WORK/remote-b/spare"
  MNT_B=$("$BIN" mount spare)
  check "a moved app reads correctly" cmp -s "$SRC/Contents/Resources/blob.bin" "$MNT_B/Spare.app/Contents/Resources/blob.bin"
  "$BIN" eject spare >/dev/null
  check "the main drive's app list still holds its other apps" sh -c '"$0" list --porcelain | cut -f1 | grep -qx hello-world' "$BIN"
  moves_in_steps() {
    APPS_IN_DRIVE_STEPS=1 "$BIN" move spare --to spare 2>&1 >/dev/null | grep -x '@[a-z]*' | tr '\n' ' ' |
      grep -qx '@copy @check @switch @remove '
  }
  check "move announces its steps" moves_in_steps
  check "an app moved back is on its first drive again" \
    sh -c 'test -f "$0/spare/apps-in-drive.conf" && ! test -e "$1/spare"' "$WORK/remote-b" "$WORK/remote"
  check "the app moved back opens from its first drive" lists_on --drive spare
  check "cancel refuses an app with no move under way" fails_with "move.not-under-way name=spare" "$BIN" move spare --cancel
  chmod 555 "$WORK/remote"
  check "a move whose copy cannot be written stops" fails_with "move.copy-stopped name=spare to=main" "$BIN" move spare --to main
  chmod 755 "$WORK/remote"
  check "the stopped move is kept to resume or cancel" test -f "$APPS_IN_DRIVE_HOME/state/spare.move"
  mkdir -p "$WORK/remote/spare/image"
  echo partial >"$WORK/remote/spare/image/partial"
  chmod 555 "$WORK/remote"
  check "a cancel whose copy cannot be removed says so" \
    fails_with "move.copy-not-removed name=spare to=main" "$BIN" move spare --cancel
  chmod 755 "$WORK/remote"
  check "a cancel that could not remove the copy keeps the move to try again" test -f "$APPS_IN_DRIVE_HOME/state/spare.move"
  check "cancel drops a move that did not finish" "$BIN" move spare --cancel
  check "cancel forgets the move" fails test -e "$APPS_IN_DRIVE_HOME/state/spare.move"
  check "cancel releases the write lock of the app" fails test -e "$WORK/remote-b/spare/write.lock"
  check "cancel leaves no copy on the other drive" fails test -e "$WORK/remote/spare"
  check "after a cancel the app stays on its drive" lists_on --drive spare
  check "use refuses a drive on storage another drive already uses" \
    fails_with "drives.storage-taken id=twin by=spare" "$BIN" --drive twin use "$WORK/remote-b/"
  mkdir -p "$APPS_IN_DRIVE_HOME/drives/twin" "$APPS_IN_DRIVE_HOME/drives/odd"
  printf 'provider=rclone\nremote=%s\n' "$WORK/remote-b" >"$APPS_IN_DRIVE_HOME/drives/twin/drive.conf"
  check "move refuses a drive on the same storage as the app's drive" \
    fails_with "move.same-storage name=spare to=twin" "$BIN" move spare --to twin
  check "a move refused for the same storage leaves the app in place" test -f "$WORK/remote-b/spare/apps-in-drive.conf"
  rm -rf "$APPS_IN_DRIVE_HOME/drives/twin"
  printf 'provider=icloud\n' >"$APPS_IN_DRIVE_HOME/drives/odd/drive.conf"
  check "a drive other than the main one cannot fall back to iCloud Drive" fails "$BIN" --drive odd list
  rm -rf "$APPS_IN_DRIVE_HOME/drives/odd"
  sleep 300 &
  mover=$!
  printf 'from=spare\nto=main\nstep=copy\npid=%s\n' "$mover" >"$APPS_IN_DRIVE_HOME/state/spare.move"
  check "an app cannot open while a move copies it" fails_with "move.under-way name=spare to=main" "$BIN" mount spare
  kill "$mover"
  wait "$mover" 2>/dev/null || true
  check "an app opens again once the move that copied it stopped" "$BIN" mount spare
  "$BIN" eject spare >/dev/null
  "$BIN" move spare --cancel >/dev/null 2>&1
  rm -f "$APPS_IN_DRIVE_HOME/state/hello-world.drive"
  chmod 555 "$WORK/remote-b"
  "$BIN" move hello-world --to spare >/dev/null 2>&1 || true
  chmod 755 "$WORK/remote-b"
  mkdir -p "$WORK/remote-b/hello-world"
  printf 'app=Hello World.app\n' >"$WORK/remote-b/hello-world/apps-in-drive.conf"
  "$BIN" --drive spare list >/dev/null 2>&1
  check "a drive with an unfinished copy does not claim the app" test "$(cat "$APPS_IN_DRIVE_HOME/state/hello-world.drive")" = main
  check "the unfinished move of an app with no record can be cancelled" "$BIN" move hello-world --cancel
  check "cancel removes the unfinished copy" fails test -e "$WORK/remote-b/hello-world"
  ditto "$WORK/remote-b/spare" "$WORK/remote/spare"
  printf 'from=spare\nto=main\nstep=remove\n' >"$APPS_IN_DRIVE_HOME/state/spare.move"
  check "cancel refuses a move that already switched the app" \
    fails_with "move.already-switched name=spare to=main" "$BIN" move spare --cancel
  check "a move stopped between the journal and the record finishes" "$BIN" move spare --to main
  check "the finished move left the app on the new drive only" \
    sh -c 'test -f "$0/spare/apps-in-drive.conf" && ! test -e "$1/spare"' "$WORK/remote" "$WORK/remote-b"
  check "the finished move recorded the new drive" test "$(cat "$APPS_IN_DRIVE_HOME/state/spare.drive")" = main
  printf 'from=spare\nto=main\nstep=remove\n' >"$APPS_IN_DRIVE_HOME/state/spare.move"
  check "a move whose old copy is already gone finishes" "$BIN" move spare --to main
  check "the finished move is forgotten" fails test -e "$APPS_IN_DRIVE_HOME/state/spare.move"
  printf 'spare\n' >"$APPS_IN_DRIVE_HOME/state/spare.drive"
  "$BIN" list --porcelain >/dev/null
  check "list corrects a record left by a move made on another Mac" test "$(cat "$APPS_IN_DRIVE_HOME/state/spare.drive")" = main
  "$BIN" move spare --to spare >/dev/null 2>&1
  check "stop stops every drive" "$BIN" stop
  check "no drive stays mounted after stop" fails sh -c 'mount | grep -qF " on $0 (" || mount | grep -qF " on $1 ("' \
    "$APPS_IN_DRIVE_ROOT" "$SPARE/drive"
  "$BIN" --drive empty use "$WORK/remote-c" >/dev/null 2>&1
  check "a drive without apps can be removed" "$BIN" drives remove empty
  check "removing a drive deletes its settings and cache on this Mac" fails test -e "$APPS_IN_DRIVE_HOME/drives/empty"
  check "removing a drive leaves what is stored on it" test -d "$WORK/remote-c"
  check "the refusal for a drive that holds apps gives the choices" \
    sh -c '"$0" drives remove spare 2>&1 | grep -q -- "--keep-apps"' "$BIN"
  check "drives remove refuses an unknown option" fails "$BIN" drives remove spare --keep
  "$BIN" mount spare >/dev/null
  check "a drive cannot be removed while one of its apps is open" fails "$BIN" drives remove spare --keep-apps
  check "the refusal names the open app" sh -c '"$0" drives remove spare --delete-apps 2>&1 | grep -q "\"spare\" is open"' "$BIN"
  "$BIN" eject spare >/dev/null
  check "a refused removal keeps the drive" test -f "$SPARE/drive.conf"
  printf 'changed' >"$APPS_IN_DRIVE_HOME/shadows/spare.shadow"
  check "keeping the apps refuses changes made on this Mac" fails "$BIN" drives remove spare --keep-apps
  rm -f "$APPS_IN_DRIVE_HOME/shadows/spare.shadow"
  check "a drive can be removed keeping its apps in the bucket" "$BIN" drives remove spare --keep-apps
  check "the kept apps stay in the bucket" test -f "$WORK/remote-b/spare/apps-in-drive.conf"
  check "this Mac forgets the kept apps" fails test -e "$APPS_IN_DRIVE_HOME/state/spare.drive"
  check "the forgotten drive is gone from this Mac" fails test -e "$SPARE"
  check "the list no longer shows the kept apps" sh -c '! "$0" list --porcelain | cut -f1 | grep -qx spare' "$BIN"
  "$BIN" --drive spare use "$WORK/remote-b" >/dev/null 2>&1
  check "adding the bucket again finds the kept apps" lists_on --drive spare
  check "a drive can be removed deleting its apps from the bucket" "$BIN" drives remove spare --delete-apps
  check "the deleted apps are gone from the bucket" fails test -e "$WORK/remote-b/spare"
  check "the drive whose apps were deleted is gone from this Mac" fails test -e "$SPARE"
fi
if [ "$BACKEND" = rclone ]; then
  FLAKY="$WORK/flaky-bin" DOWN="$WORK/drive-down"
  mkdir -p "$FLAKY" "$WORK/remote-d"
  cat >"$FLAKY/rclone" <<EOF
#!/bin/sh
if [ -n "\${BROKEN_UPLOAD:-}" ] && [ -f "\$BROKEN_UPLOAD" ] && [ "\$1" = move ]; then exit 1; fi
if [ -f "$DOWN" ]; then
  case \$1 in
    move | copy) exit 1 ;;
    lsf)
      case " \$* " in
        *" --dirs-only "*)
          left=\$(cat "$DOWN")
          case \$left in forever) ;; 1) rm -f "$DOWN" ;; *) echo \$((left - 1)) >"$DOWN" ;; esac
          exit 1
          ;;
      esac
      ;;
  esac
fi
exec "$(command -v rclone)" "\$@"
EOF
  printf '#!/bin/sh\ncase "$*" in */image/bands/*) test -f "%s" && exit 1 ;; esac\nexec /bin/cat "$@"\n' "$DOWN" >"$FLAKY/cat"
  chmod +x "$FLAKY/rclone" "$FLAKY/cat"
  flaky() { PATH="$FLAKY:$PATH" APPS_IN_DRIVE_STEPS=1 APPS_IN_DRIVE_RETRY_EVERY=1 APPS_IN_DRIVE_OFFLINE_WAIT="${LOST_AFTER:-30}" "$BIN" "$@"; }
  pauses_then_resumes() {
    local out rc=0
    echo 2 >"$DOWN"
    out=$(flaky "$@" 2>&1 >/dev/null) || rc=$?
    rm -f "$DOWN"
    printf '%s\n' "$out"
    test "$rc" = 0 &&
      test "$(printf '%s\n' "$out" | grep -E '^@(paused reason=(offline|unreachable)|resumed)$' | cut -d' ' -f1 | tr '\n' ' ')" = \
        "@paused @resumed "
  }
  check "an upload pauses while the drive does not answer and resumes once it does" \
    pauses_then_resumes pack "$SRC" --name flaky --band-mb 1
  check "the resumed upload puts the app on the drive" test -f "$WORK/remote/flaky/apps-in-drive.conf"
  check "the resumed upload leaves nothing in the local staging area" fails test -e "$APPS_IN_DRIVE_HOME/staging/flaky"
  "$BIN" evict flaky >/dev/null 2>&1
  rm -f "$APPS_IN_DRIVE_HOME/state/flaky.verified"
  check "a first launch pauses while the drive does not answer and resumes once it does" pauses_then_resumes mount flaky
  check "the resumed first launch reads the app" \
    cmp -s "$SRC/Contents/Resources/blob.bin" "$APPS_IN_DRIVE_HOME/mnt/flaky/Hello World.app/Contents/Resources/blob.bin"
  "$BIN" eject flaky >/dev/null
  "$BIN" --drive aside use "$WORK/remote-d" >/dev/null 2>&1
  check "a move pauses while the drive does not answer and resumes once it does" pauses_then_resumes move flaky --to aside
  check "the resumed move puts the app on the other drive" test -f "$WORK/remote-d/flaky/apps-in-drive.conf"
  "$BIN" remove flaky >/dev/null 2>&1
  "$BIN" drives remove aside >/dev/null 2>&1
  echo forever >"$DOWN"
  LOST_AFTER=2 flaky pack "$SRC" --name lost --band-mb 1 >/dev/null 2>"$WORK/lost.log" || true
  rm -f "$DOWN"
  check "an upload the drive never lets resume stops with network-lost" \
    sh -c 'cat "$0"; test "$(grep "^@error " "$0" | grep -v "^@error engine.unexpected" | tail -n 1)" = "@error transfer.network-lost"' \
    "$WORK/lost.log"
  check "the stopped upload does not ask to run rclone by hand" fails grep -q 'rclone move' "$WORK/lost.log"
  check "the stopped upload keeps the write lock of the app" test -f "$WORK/remote/lost/write.lock"
  check "pack run again after network-lost picks up the waiting image" "$BIN" pack "$SRC" --name lost --band-mb 1
  check "the picked-up upload puts the app on the drive" test -f "$WORK/remote/lost/apps-in-drive.conf"
  check "the picked-up upload leaves nothing in the local staging area" fails test -e "$APPS_IN_DRIVE_HOME/staging/lost"
  check "the picked-up upload releases the write lock" fails test -e "$WORK/remote/lost/write.lock"
  check "the picked-up upload can be read" "$BIN" verify lost
  "$BIN" remove lost >/dev/null 2>&1
  echo forever >"$DOWN"
  LOST_AFTER=2 flaky pack "$SRC" --name dropped --band-mb 1 >/dev/null 2>&1 || true
  rm -f "$DOWN"
  check "clean removes what a stopped upload put on the drive" \
    sh -c '"$0" clean dropped >/dev/null && test ! -e "$1"' "$BIN" "$WORK/remote/dropped"
  check "clean removes the image a stopped upload left on this Mac" fails test -e "$APPS_IN_DRIVE_HOME/staging/dropped"
  check "after clean the name is free to move again" "$BIN" pack "$SRC" --name dropped --band-mb 1
  "$BIN" remove dropped >/dev/null 2>&1
  BROKEN="$WORK/upload-broken"
  touch "$BROKEN"
  BROKEN_UPLOAD="$BROKEN" flaky pack "$SRC" --name broken --band-mb 1 >/dev/null 2>"$WORK/broken.log" || true
  rm -f "$BROKEN"
  check "an interrupted upload says how much of the image is on the drive" \
    sh -c 'cat "$0"; grep -qE "^@error move.upload-interrupted name=broken uploaded=0 total=[1-9][0-9]*$" "$0"' "$WORK/broken.log"
  check "clean removes what an interrupted upload left, here and on the drive" \
    sh -c '"$0" clean broken >/dev/null && test ! -e "$1" && test ! -e "$2"' "$BIN" "$APPS_IN_DRIVE_HOME/staging/broken" "$WORK/remote/broken"

  export APPS_IN_DRIVE_LAUNCH_QUIET=8
  EVENTUALLY_TRIES=120
  background_run() {
    "$BIN" evict staged >/dev/null 2>&1
    rm -f "$WORK/staged-a" "$WORK/staged-go"
    APPS_IN_DRIVE_OPEN="$WORK/slow-open" flaky run staged --wait >"$WORK/staged.log" 2>&1 &
    staged=$!
    eventually test -e "$WORK/staged-a"
    echo "$1" >"$DOWN"
  }
  background_events() { grep -E '^@(paused|resumed|background-error)' "$WORK/staged.log" | cut -d' ' -f1 | tr '\n' ' '; }
  paused_then_resumed() { test "$(background_events)" = "@paused @resumed "; }
  background_run 2
  check "the background download pauses while the drive does not answer and resumes once it does" \
    eventually_or_show "$WORK/staged.log" paused_then_resumed
  check "the pause says why" grep -qE '^@paused reason=(offline|unreachable)$' "$WORK/staged.log"
  check "the resumed background download gets the rest of the startup list" until_cached staged $(later_list)
  check "run --wait reports the resumed background download until it is done" eventually \
    awk -F'[ =]' '$1 == "@background" && $3 > 0 && $3 == $5 { found = 1 } END { exit !found }' "$WORK/staged.log"
  check "a session whose background download paused ends normally" staged_end
  LOST_AFTER=2 background_run forever
  check "a background download the drive never lets resume stops with network-lost" \
    eventually_or_show "$WORK/staged.log" grep -qx '@background-error transfer.network-lost' "$WORK/staged.log"
  check "the stopped background download paused first" test "$(background_events)" = "@paused @background-error "
  check "the stopped background download does not end the session" kill -0 "$staged"
  rm -f "$DOWN"
  check "a session whose background download stopped still ends normally" staged_end
  check "that session ejects the image" test "$(field_of staged 7)" = 0
  check "that launch watch leaves nothing behind" \
    sh -c '! ls "$0"/state/staged.watcher* "$0"/state/staged.deferred 2>/dev/null | grep -q .' "$APPS_IN_DRIVE_HOME"
  unset APPS_IN_DRIVE_LAUNCH_QUIET EVENTUALLY_TRIES
fi
"$BIN" pack "$SRC" --name doomed --band-mb 1 >/dev/null
"$BIN" link doomed "$WORK/Doomed.app" >/dev/null
"$BIN" mount doomed >/dev/null
check "remove refuses while the app is mounted on this Mac" fails "$BIN" remove doomed
check "the refusal says to quit it first" sh -c '"$0" remove doomed 2>&1 | grep -q "quit it"' "$BIN"
"$BIN" eject doomed >/dev/null
foreign_lock "$(stored_dir doomed)/write.lock" "$(utc_now)"
check "remove refuses while another Mac writes the app" fails "$BIN" remove doomed
check "a refused remove leaves the app on the drive" test -f "$(stored_dir doomed)/apps-in-drive.conf"
rm -f "$(stored_dir doomed)/write.lock"
check "remove deletes the app from the drive" "$BIN" remove doomed
check "nothing of the removed app is left on the drive" fails test -e "$(stored_dir doomed)"
check "the removed app leaves the list" fails sh -c '"$0" list --porcelain | cut -f1 | grep -qx doomed' "$BIN"
check "remove deletes the app's state on this Mac" \
  fails sh -c 'ls "$0"/state | grep -q "^doomed\."' "$APPS_IN_DRIVE_HOME"
check "remove deletes the link to the app" fails test -L "$WORK/Doomed.app"
check "the other apps stay on the drive" test -f "$(stored_dir hello-world)/apps-in-drive.conf"
check "remove refuses an app that is not on the drive" fails "$BIN" remove doomed
check "unknown app is reported" fails "$BIN" mount nope
echo "$pass checks passed"
