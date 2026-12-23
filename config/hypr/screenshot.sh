#!/usr/bin/env bash
set -euo pipefail

mode="${1:-region}"
if [ "$mode" = copy ]; then
  wl-copy --type image/png < "${2:?Missing screenshot path}"
  exit 0
fi

script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=pond-theme.sh
source "$script_dir/pond-theme.sh"
pond_load_palette

out_dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
config="${XDG_CONFIG_HOME:-$HOME/.config}/pond-interface/capture.json"

auto_copy_enabled() {
  python3 - "$config" <<'PY'
import json, sys
try:
    with open(sys.argv[1]) as f:
        settings = json.load(f)
except (OSError, ValueError):
    settings = {}
if isinstance(settings, dict) and settings.get("autoCopy") is False:
    sys.exit(1)
PY
}

active_monitor() {
  hyprctl -j monitors 2>/dev/null \
    | python3 -c 'import sys,json; ms=json.load(sys.stdin); f=[m["name"] for m in ms if m.get("focused")]; print(f[0] if f else "")' \
      2>/dev/null || true
}

select_region() {
  slurp -b "$POND_SLURP_BG" -c "$POND_SLURP_BORDER" -s "$POND_SLURP_SEL" -w 2
}

annotate() {
  pond_sync_satty_css
  # Enter saves only. The common finish step handles auto-copy, while
  # Satty's explicit Copy button still works with auto-copy disabled.
  satty \
    --filename "$1" \
    --output-filename "$2" \
    --copy-command "wl-copy --type image/png" \
    --actions-on-enter save-to-file,exit \
    --actions-on-escape exit \
    --early-exit all \
    --save-after-copy \
    --font-family "Onest" \
    --corner-radius 12 \
    --resize smart \
    --disable-notifications \
    --title "Screenshot"
}

original=""
capture_args=()
case "$mode" in
  color)
    color="$(hyprpicker -a 2>/dev/null || true)"
    if [ -n "$color" ]; then
      notify-send -a "Pond Capture" -t 2500 "Color copied" "$color" >/dev/null 2>&1 || true
    fi
    exit 0
    ;;
  region|annotate-region)
    geom="$(select_region)" || exit 0
    [ -n "$geom" ] || exit 0
    capture_args=(-g "$geom")
    ;;
  screen|annotate-screen)
    mon="$(active_monitor)"
    if [ -n "$mon" ]; then capture_args=(-o "$mon"); fi
    ;;
  full) ;;
  edit)
    original="${2:?Missing screenshot path}"
    [ -r "$original" ] || exit 1
    ;;
  *)
    echo "Usage: $0 [annotate-region|annotate-screen|region|screen|full|color|edit PATH|copy PATH]" >&2
    exit 1
    ;;
esac

mkdir -p "$out_dir"
# Rapid captures and edits must never overwrite a previous shot.
file="$out_dir/Screenshot_$(date +%Y-%m-%d_%H-%M-%S_%N)${original:+_edited}.png"
case "$mode" in
  edit) annotate "$original" "$file" ;;
  annotate-*)
    tmp="$(mktemp /tmp/pond-shot-XXXXXX.png)"
    trap 'rm -f "$tmp"' EXIT
    grim "${capture_args[@]}" "$tmp"
    annotate "$tmp" "$file"
    ;;
  *) grim "${capture_args[@]}" "$file" ;;
esac

# Escape in Satty leaves no file and must leave the clipboard and stack alone.
[ -s "$file" ] || exit 0
copied=false
if auto_copy_enabled; then
  if wl-copy --type image/png < "$file"; then
    copied=true
  else
    notify-send -a "Pond Capture" "Screenshot saved" "Could not copy to the clipboard" || true
  fi
fi
qs -c pond-hypr ipc call screenshot completed "$file" "$original" "$copied" >/dev/null || true
