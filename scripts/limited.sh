#!/usr/bin/env bash
set -euo pipefail
export SDKBASE="${XDG_CACHE_HOME:-$HOME/.cache}/piliplus-minimal-sdk/3.50.4"
mkdir -p "$SDKBASE/bin"
exec 9>"$SDKBASE/task.lock"
flock -w 3 9 || { echo 'Another PiliPlus task is running' >&2; exit 1; }
export PUB_CACHE="$SDKBASE/pub" FLUTTER_SUPPRESS_ANALYTICS=true CI=true
export CMAKE_BUILD_PARALLEL_LEVEL=1 CARGO_BUILD_JOBS=1 MAKEFLAGS=-j1
export PATH="$SDKBASE/bin:$SDKBASE/flutter/bin:$PATH"
export UNIT="piliminimal-build-$$"
exec systemd-run --user --scope --expand-environment=no --unit="$UNIT" -p MemoryAccounting=yes -p MemoryHigh=3G -p MemoryMax=4G -p MemorySwapMax=256M -p CPUQuota=150% nice -n 10 bash -euc '
  cg=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)
  cd0=$PWD
  cd "$cg"
  echo "limits (high/max/swap/cpu): $(cat memory.high memory.max memory.swap.max cpu.max | xargs)"
  [[ $(<memory.high) == 3221225472 && $(<memory.max) == 4294967296 && $(<memory.swap.max) == 268435456 && $(<cpu.max) == "150000 100000" ]] || exit 2
  monitor() {
    stop_timer() { kill "$tick" 2>/dev/null || :; exit; }
    trap stop_timer TERM
    while :; do
      sleep 10 & tick=$!
      wait "$tick"
      echo "memory=$(<memory.current) swap=$(<memory.swap.current) $(grep MemAvailable /proc/meminfo)"
      procs=$(paste -sd, cgroup.procs 2>/dev/null || :)
      [[ -n "$procs" ]] && ps -o pid,ppid,comm,rss,pcpu --sort=-rss -p "$procs" 2>/dev/null | head -12 || :
      if grep -Eq "^oom(_kill)? [1-9]" memory.events || (( $(<memory.swap.current) > 201326592 || $(<memory.current) > 4194304000 )) || (( $(grep MemAvailable /proc/meminfo | tr -dc 0-9) < 1572864 )); then
        echo "Resource guard stopped $UNIT" >&2
        systemctl --user stop "$UNIT.scope"
        return
      fi
    done
  }
  monitor 9>&- & watcher=$!
  finish() {
    kill "$watcher" 2>/dev/null || :
    wait "$watcher" 2>/dev/null || :
    echo "elapsed=${SECONDS}s peak=$(<memory.peak) bytes"
    flock -u 9
  }
  trap finish EXIT
  (cd "$cd0"; exec "$@")
' limited "$@"
