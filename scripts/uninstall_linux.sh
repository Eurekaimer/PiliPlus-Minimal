#!/usr/bin/env bash
# Safe user-level uninstaller for PiliPlus Minimal on Linux.
set -Eeuo pipefail

APP_ID="icu.eurekaimer.PiliPlusMinimal"
APP_SLUG="piliplus-minimal"
PURGE=0

usage() {
  cat <<'EOF'
Usage: scripts/uninstall_linux.sh [--purge]

Remove the user-level PiliPlus Minimal installation:
  ~/.local/opt/piliplus-minimal
  ~/.local/bin/piliplus-minimal
  ${XDG_DATA_HOME:-~/.local/share}/applications/icu.eurekaimer.PiliPlusMinimal.desktop
  ${XDG_DATA_HOME:-~/.local/share}/icons/hicolor/256x256/apps/icu.eurekaimer.PiliPlusMinimal.png

User data is kept by default. With --purge, only these project-specific
application data directories are also removed:
  ${XDG_CACHE_HOME:-~/.cache}/icu.eurekaimer.PiliPlusMinimal
  ${XDG_DATA_HOME:-~/.local/share}/icu.eurekaimer.PiliPlusMinimal
EOF
}

die() { printf 'uninstall_linux.sh: error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'uninstall_linux.sh: warning: %s\n' "$*" >&2; }
info() { printf 'uninstall_linux.sh: %s\n' "$*"; }

while (($#)); do
  case "$1" in
    --purge)
      PURGE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    *)
      die "unknown argument: $1 (try --help)"
      ;;
  esac
done
if (($#)); then
  die "unexpected argument(s): $*"
fi

normalize_dir() {
  local p=$1
  while [[ "$p" == */ && "$p" != "/" ]]; do
    p=${p%/}
  done
  printf '%s\n' "$p"
}

is_safe_abs_path() {
  local p=$1
  [[ -n "$p" && "$p" == /* && "$p" != "/" ]] || return 1
  [[ "$p" != *[[:cntrl:]]* ]] || return 1
  case "$p/" in
    *"/../"*|*"/./"*|*"//"*) return 1 ;;
  esac
  return 0
}

resolve_xdg_dir() {
  local name=$1 raw=$2 default_value=$3 normalized
  if [[ -z "$raw" ]]; then
    normalized=$default_value
  elif [[ "$raw" != /* ]]; then
    warn "$name is not absolute; ignoring it and using $default_value"
    normalized=$default_value
  else
    normalized=$(normalize_dir "$raw")
  fi
  if ! is_safe_abs_path "$normalized"; then
    die "refusing unsafe $name path: $raw"
  fi
  printf '%s\n' "$normalized"
}

assert_safe_child() {
  local path=$1 base=$2 label=$3 rel
  [[ -n "$path" && -n "$base" ]] || die "refusing unsafe $label path"
  is_safe_abs_path "$base" || die "refusing unsafe $label base path: $base"
  is_safe_abs_path "$path" || die "refusing unsafe $label path: $path"
  [[ "$path" == "$base/"* ]] || die "refusing to remove $label outside $base: $path"
  rel=${path#"$base"/}
  [[ -n "$rel" ]] || die "refusing to remove base directory: $base"
  return 0
}

remove_path_safely() {
  local path=$1 base=$2 label=$3
  assert_safe_child "$path" "$base" "$label"
  if [[ -e "$path" || -L "$path" ]]; then
    rm -rf --one-file-system -- "$path" || die "failed to remove $label: $path"
    info "Removed $label: $path"
  else
    info "$label not present: $path"
  fi
}

[[ -n "${HOME:-}" ]] || die "HOME is not set"
HOME_DIR=$(normalize_dir "$HOME")
is_safe_abs_path "$HOME_DIR" || die "refusing unsafe HOME path: $HOME"

LOCAL_ROOT="$HOME_DIR/.local"
OPT_PARENT="$LOCAL_ROOT/opt"
APP_DIR="$OPT_PARENT/$APP_SLUG"
BIN_PARENT="$LOCAL_ROOT/bin"
BIN_LINK="$BIN_PARENT/$APP_SLUG"
DATA_HOME=$(resolve_xdg_dir "XDG_DATA_HOME" "${XDG_DATA_HOME:-}" "$LOCAL_ROOT/share")
APPLICATIONS_DIR="$DATA_HOME/applications"
DESKTOP_FILE="$APPLICATIONS_DIR/$APP_ID.desktop"
ICON_THEME_DIR="$DATA_HOME/icons/hicolor"
ICON_DIR="$ICON_THEME_DIR/256x256/apps"
ICON_FILE="$ICON_DIR/$APP_ID.png"

PURGE_CACHE_DIR=""
PURGE_DATA_DIR=""
if ((PURGE)); then
  CACHE_HOME=$(resolve_xdg_dir "XDG_CACHE_HOME" "${XDG_CACHE_HOME:-}" "$HOME_DIR/.cache")
  PURGE_CACHE_DIR="$CACHE_HOME/$APP_ID"
  PURGE_DATA_DIR="$DATA_HOME/$APP_ID"
  assert_safe_child "$PURGE_CACHE_DIR" "$CACHE_HOME" "cache data directory"
  assert_safe_child "$PURGE_DATA_DIR" "$DATA_HOME" "application data directory"
fi

assert_safe_child "$APP_DIR" "$OPT_PARENT" "application directory"
assert_safe_child "$BIN_LINK" "$BIN_PARENT" "launcher"
assert_safe_child "$DESKTOP_FILE" "$APPLICATIONS_DIR" "desktop entry"
assert_safe_child "$ICON_FILE" "$ICON_DIR" "application icon"

[[ ( ! -e "$APP_DIR" && ! -L "$APP_DIR" ) || -f "$APP_DIR/.minimal-install" ]] || die "unmanaged directory: $APP_DIR"
[[ ! -e "$BIN_LINK" && ! -L "$BIN_LINK" || ( -L "$BIN_LINK" && $(readlink "$BIN_LINK") == "$APP_DIR/$APP_SLUG" ) ]] || die "unmanaged launcher: $BIN_LINK"
[[ ! -d "$DESKTOP_FILE" && ! -d "$ICON_FILE" ]] || die "refusing to remove directories as files"
remove_path_safely "$BIN_LINK" "$BIN_PARENT" "launcher"
remove_path_safely "$DESKTOP_FILE" "$APPLICATIONS_DIR" "desktop entry"
remove_path_safely "$ICON_FILE" "$ICON_DIR" "application icon"
remove_path_safely "$APP_DIR" "$OPT_PARENT" "application directory"

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPLICATIONS_DIR" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -f -t "$ICON_THEME_DIR" >/dev/null 2>&1 || true
fi

if ((PURGE)); then
  remove_path_safely "$PURGE_CACHE_DIR" "$CACHE_HOME" "cache data directory"
  remove_path_safely "$PURGE_DATA_DIR" "$DATA_HOME" "application data directory"
else
  info "User data preserved (use --purge to remove ${XDG_CACHE_HOME:-$HOME_DIR/.cache}/$APP_ID and $DATA_HOME/$APP_ID)"
fi

info "Uninstalled PiliPlus Minimal"
