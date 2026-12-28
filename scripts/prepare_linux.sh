#!/usr/bin/env bash
# Run inside limited.sh. Never patch the user's shared Flutter or pub cache.
set -euo pipefail
: "${SDKBASE:?Run through scripts/limited.sh}"
[[ $PUB_CACHE == "$SDKBASE/pub" && $PWD != / && -f pubspec.lock ]]
for tool in clang++ cmake ninja pkg-config git curl xz; do command -v "$tool" >/dev/null; done
pkg-config --print-errors --exists gtk+-3.0 webkit2gtk-4.1 alsa mpv
sdk=$SDKBASE/flutter
if [[ ! -x $sdk/bin/flutter ]]; then
  url=${FLUTTER_STORAGE_BASE_URL:-https://storage.googleapis.com}/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.4-stable.tar.xz
  archive=$SDKBASE/stable.tar.xz
  curl -fL --retry 2 -C - -o "$archive" "$url"
  echo "42e2c5ae1fb14b1653570b17d5f7b30d11cc3fb412d03e695ef8150bb8abf468  $archive" | sha256sum -c
  stage=$(mktemp -d "$SDKBASE/unpack.XXXXXX")
  tar -xf "$archive" -C "$stage"
  mv -T "$stage/flutter" "$sdk"
  rmdir "$stage"
fi
[[ $(command -v flutter) == "$sdk/bin/flutter" ]]
flutter --version | grep -E '^Flutter 3\.50\.4 '
dart --version 2>&1 | grep -E 'version: 3\.14\.'
# Flutter invokes Ninja directly, bypassing CMAKE_BUILD_PARALLEL_LEVEL.
cat > "$SDKBASE/bin/ninja" <<'EOF'
#!/bin/sh
# -t consumes all following arguments as tool options (CMake uses -t restat).
exec /usr/bin/ninja -j1 "$@"
EOF
chmod +x "$SDKBASE/bin/ninja"
flutter pub get --offline --enforce-lockfile || flutter pub get --enforce-lockfile
patch_group() {
  local target=$1 prefix=$2 patch
  shift 2
  for patch in "$@"; do
    local file="$PWD/lib/scripts/$prefix$patch.patch"
    if ! git -C "$target" apply --reverse --check "$file" 2>/dev/null; then
      git -C "$target" apply "$file"
    fi
  done
}
# Keep ordering aligned with lib/scripts/patch.ps1 (Linux).
patch_group "$sdk" '' modal_barrier text_selection mouse_cursor image_anim layout_builder navigation_drawer popup_menu fab null_safety_for_selectable_region selectable_region editable_text text_field scroll_position scrollable scrollable_gesture draggable_scrollable_sheet scaffold text text_painter sliver double_tap_gesture media_query hero sliver_list sliver_persistent_header
patch_group "$PUB_CACHE/hosted/pub.dev/material_ui-1.14.0" material/ modal_barrier_material navigation_drawer popup_menu fab text_field scaffold tabs hero_controller app_bar flexible_space_bar
patch_group "$PUB_CACHE/hosted/pub.dev/cupertino_ui-1.1.8" cupertino/ nav_bar
