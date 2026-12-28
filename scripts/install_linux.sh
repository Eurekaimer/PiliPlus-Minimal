#!/usr/bin/env bash
# Atomic user-level installer for PiliPlus Minimal on Linux.
set -Eeuo pipefail

APP_ID="icu.eurekaimer.PiliPlusMinimal"
APP_NAME="PiliPlus Minimal"
APP_SLUG="piliplus-minimal"
APP_EXE=$APP_SLUG

usage() {
  cat <<'EOF'
Usage: scripts/install_linux.sh

Install the Linux release bundle for the current user:
  ~/.local/opt/piliplus-minimal
  ~/.local/bin/piliplus-minimal
  ${XDG_DATA_HOME:-~/.local/share}/applications/icu.eurekaimer.PiliPlusMinimal.desktop
  ${XDG_DATA_HOME:-~/.local/share}/icons/hicolor/256x256/apps/icu.eurekaimer.PiliPlusMinimal.png

Run "./scripts/build_linux.sh" before installing.
EOF
}

die() { printf 'install_linux.sh: error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'install_linux.sh: warning: %s\n' "$*" >&2; }
info() { printf 'install_linux.sh: %s\n' "$*"; }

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

desktop_quote_arg() {
  local value=$1
  local bs='\' dq='"' bt='`' dl='$'
  value=${value//%/%%}
  case "$value" in
    *[!A-Za-z0-9_./:@+,=-]*)
      value=${value//"$bs"/"$bs$bs"}
      value=${value//"$dq"/"$bs$dq"}
      value=${value//"$bt"/"$bs$bt"}
      value=${value//"$dl"/"$bs$dl"}
      printf '"%s"' "$value"
      ;;
    *)
      printf '%s' "$value"
      ;;
  esac
}

while (($#)); do
  case "$1" in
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
APP_BINARY="$APP_DIR/$APP_EXE"

SCRIPT_DIR=$(dirname "$(realpath "${BASH_SOURCE[0]}")")
REPO_ROOT=$(realpath "$SCRIPT_DIR/..")
BUNDLE_SOURCE="$REPO_ROOT/build/linux/x64/release/bundle"
ICON_SOURCE="$REPO_ROOT/assets/images/logo/desktop/logo_large.png"

[[ -x "$BUNDLE_SOURCE/$APP_EXE" && -f "$BUNDLE_SOURCE/lib/libapp.so" && -d "$BUNDLE_SOURCE/data/flutter_assets" ]] || die "incomplete bundle; run ./scripts/build_linux.sh"
[[ ( ! -e "$APP_DIR" && ! -L "$APP_DIR" ) || -f "$APP_DIR/.minimal-install" ]] || die "unmanaged directory: $APP_DIR"
[[ ( ! -e "$BIN_LINK" && ! -L "$BIN_LINK" ) || ( -L "$BIN_LINK" && $(readlink "$BIN_LINK") == "$APP_BINARY" ) ]] || die "unmanaged launcher: $BIN_LINK"
if [[ ! -f "$ICON_SOURCE" ]]; then
  bundle_icon="$BUNDLE_SOURCE/data/flutter_assets/assets/images/logo/desktop/logo_large.png"
  [[ -f "$bundle_icon" ]] || die "application icon not found: $ICON_SOURCE"
  ICON_SOURCE=$bundle_icon
fi

for tool in cp mv mkdir mktemp ln chmod rm dirname readlink magick; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

DESKTOP_VALIDATOR=""
if command -v desktop-file-validate >/dev/null 2>&1; then
  DESKTOP_VALIDATOR=$(command -v desktop-file-validate)
else
  warn "desktop-file-validate not found; skipping desktop entry validation"
fi

COMMITTED=0
REPLACED_TARGETS=()
REPLACED_BACKUPS=()
REPLACED_DIRS=()
BACKUP_DIRS=()
CLEANUP_PATHS=()

rollback_transaction() {
  local i target backup backup_dir
  for ((i = ${#REPLACED_TARGETS[@]} - 1; i >= 0; i--)); do
    target=${REPLACED_TARGETS[$i]}
    backup=${REPLACED_BACKUPS[$i]}
    backup_dir=${REPLACED_DIRS[$i]}
    if [[ -n "$backup" && ( -e "$backup" || -L "$backup" ) ]]; then
      if [[ -e "$target" || -L "$target" ]]; then
        mv -T -- "$target" "$backup_dir/failed" || warn "failed to move new file aside: $target"
      fi
      mv -T -- "$backup" "$target" || warn "failed to restore previous version from $backup to $target"
    elif [[ -e "$target" || -L "$target" ]] && [[ -d "$backup_dir" ]]; then
      mv -T -- "$target" "$backup_dir/failed" || warn "failed to remove new file during rollback: $target"
    fi
  done
}

cleanup_on_exit() {
  local status=$?
  local path backup_dir
  trap - EXIT
  set +e
  set +u
  if ((COMMITTED == 0)); then
    rollback_transaction
  fi
  for path in "${CLEANUP_PATHS[@]}"; do
    if is_safe_abs_path "$path" && [[ "${path##*/}" == .piliplus-minimal.* || "${path##*/}" == ".${APP_ID}."* ]]; then
      if [[ -e "$path" || -L "$path" ]]; then
        rm -rf --one-file-system -- "$path" 2>/dev/null
      fi
    fi
  done
  for backup_dir in "${BACKUP_DIRS[@]}"; do
    if ((COMMITTED == 1)); then
      if is_safe_abs_path "$backup_dir"; then
        rm -rf --one-file-system -- "$backup_dir" 2>/dev/null
      fi
    elif [[ -e "$backup_dir/old" || -L "$backup_dir/old" ]]; then
      warn "previous version preserved at $backup_dir/old after rollback failure"
    elif is_safe_abs_path "$backup_dir"; then
      rm -rf --one-file-system -- "$backup_dir" 2>/dev/null
    fi
  done
  exit "$status"
}
trap cleanup_on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

mkdir -p -- "$OPT_PARENT" "$BIN_PARENT" "$APPLICATIONS_DIR" "$ICON_DIR" || die "failed to create installation directories"

STAGE_APP=$(mktemp -d -- "$OPT_PARENT/.${APP_SLUG}.new.XXXXXX") || die "failed to create staging directory"
CLEANUP_PATHS+=("$STAGE_APP")

info "Copying release bundle to staging area..."
cp -a -- "$BUNDLE_SOURCE/." "$STAGE_APP/" || die "failed to copy release bundle"
chmod 0755 -- "$STAGE_APP"
touch "$STAGE_APP/.minimal-install"
chmod 0755 -- "$STAGE_APP/$APP_EXE"
[[ -f "$STAGE_APP/$APP_EXE" ]] || die "staged application binary is missing"

DESKTOP_TMP=$(mktemp -- "$APPLICATIONS_DIR/.${APP_ID}.XXXXXX.desktop") || die "failed to create temporary desktop entry"
CLEANUP_PATHS+=("$DESKTOP_TMP")
QUOTED_BINARY=$(desktop_quote_arg "$APP_BINARY")
while IFS= read -r line || [[ -n "$line" ]]; do
  if [[ $line == Exec=* ]]; then line="Exec=$QUOTED_BINARY"; fi
  printf '%s\n' "$line"
done < "$REPO_ROOT/assets/linux/$APP_ID.desktop" > "$DESKTOP_TMP"
chmod 0644 -- "$DESKTOP_TMP"

[[ "$APP_BINARY" == /* ]] || die "Exec path is not absolute: $APP_BINARY"
if [[ -n "$DESKTOP_VALIDATOR" ]]; then
  "$DESKTOP_VALIDATOR" "$DESKTOP_TMP" || die "desktop entry validation failed"
fi

ICON_TMP=$(mktemp -- "$ICON_DIR/.${APP_ID}.png.XXXXXX") || die "failed to create temporary icon file"
CLEANUP_PATHS+=("$ICON_TMP")
magick -limit thread 1 "$ICON_SOURCE" -resize 256x256 "png:$ICON_TMP" || die "failed to resize application icon"
chmod 0644 -- "$ICON_TMP"

LINK_TMP_DIR=$(mktemp -d -- "$BIN_PARENT/.${APP_SLUG}.link.XXXXXX") || die "failed to create temporary launcher directory"
CLEANUP_PATHS+=("$LINK_TMP_DIR")
LINK_TMP="$LINK_TMP_DIR/$APP_SLUG"
ln -s -- "$APP_BINARY" "$LINK_TMP" || die "failed to create temporary launcher symlink"

commit_artifact() {
  local target=$1 staged=$2 label=$3
  local parent backup_dir backup=""
  parent=$(dirname -- "$target") || return 1
  backup_dir=$(mktemp -d -- "$parent/.${APP_SLUG}.backup.XXXXXX") || {
    warn "failed to create backup directory for $label: $target"
    return 1
  }
  BACKUP_DIRS+=("$backup_dir")
  if [[ -e "$target" || -L "$target" ]]; then
    mv -T -- "$target" "$backup_dir/old" || {
      warn "failed to back up existing $label: $target"
      return 1
    }
    backup="$backup_dir/old"
  fi
  if ! mv -T -- "$staged" "$target"; then
    warn "failed to install $label: $target"
    if [[ -n "$backup" ]]; then
      mv -T -- "$backup" "$target" || warn "failed to restore previous $label: $target (backup at $backup)"
    fi
    return 1
  fi
  REPLACED_TARGETS+=("$target")
  REPLACED_BACKUPS+=("$backup")
  REPLACED_DIRS+=("$backup_dir")
}

commit_artifact "$APP_DIR" "$STAGE_APP" "application directory" || die "installation failed; previous version restored"
commit_artifact "$BIN_LINK" "$LINK_TMP" "launcher" || die "installation failed; previous version restored"
commit_artifact "$DESKTOP_FILE" "$DESKTOP_TMP" "desktop entry" || die "installation failed; previous version restored"
commit_artifact "$ICON_FILE" "$ICON_TMP" "application icon" || die "installation failed; previous version restored"

[[ -d "$APP_DIR" && -x "$APP_DIR/$APP_EXE" ]] || die "installed application directory is invalid"
[[ -L "$BIN_LINK" && "$(readlink -- "$BIN_LINK")" == "$APP_BINARY" ]] || die "installed launcher is invalid"
[[ -f "$DESKTOP_FILE" ]] || die "installed desktop entry is invalid"
[[ -f "$ICON_FILE" ]] || die "installed icon is invalid"

COMMITTED=1

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$APPLICATIONS_DIR" >/dev/null 2>&1 || warn "update-desktop-database failed (non-fatal)"
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -f -t "$ICON_THEME_DIR" >/dev/null 2>&1 || true
fi

case ":${PATH:-}:" in
  *":$BIN_PARENT:"*) ;;
  *) warn "$BIN_PARENT is not in PATH; add it to run '$APP_SLUG' directly" ;;
esac

info "Installed $APP_NAME"
info "  Application: $APP_DIR"
info "  Launcher:    $BIN_LINK -> $APP_BINARY"
info "  Desktop:     $DESKTOP_FILE"
info "  Icon:        $ICON_FILE"
