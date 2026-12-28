#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."
[[ -f linux/CMakeLists.txt && -f pubspec.yaml && -f lib/main.dart ]] || exit 2
exec scripts/limited.sh bash -euc '
  scripts/prepare_linux.sh
  available=$(grep MemAvailable /proc/meminfo | tr -dc 0-9)
  (( available >= 6*1024*1024 )) || { echo "Release deferred: less than 6 GiB available" >&2; exit 75; }
  if pgrep -u "$UID" -f "[f]lutter_tools.snapshot build " >/dev/null; then
    echo "Another Flutter build is active" >&2; exit 75
  fi
  flutter build linux --release --no-pub
  bundle="$PWD/build/linux/x64/release/bundle"
  test -x "$bundle/piliplus-minimal"
  du -sh "$bundle"
  echo "$bundle/piliplus-minimal"
'
