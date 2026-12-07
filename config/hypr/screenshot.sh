#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=pond-theme.sh
source "$script_dir/pond-theme.sh"
pond_load_palette

mode="${1:-annotate-region}"
out_dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"

active_monitor() {
  hyprctl -j monitors 2>/dev/null \
    | python3 -c 'import sys,json; ms=json.load(sys.stdin); f=[m["name"] for m in ms if m.get("focused")]; print(f[0] if f else "")' \
      2>/dev/null || true
}

select_region() {
  slurp -b "$POND_SLURP_BG" -c "$POND_SLURP_BORDER" -s "$POND_SLURP_SEL" -w 2
}

capture_monitor() {
  local target="$1"
  local mon
  mon="$(active_monitor)"
  if [ -n "$mon" ]; then
    grim -o "$mon" "$target"
  else
    grim "$target"
  fi
}

annotate_and_finish() {
  local src="$1"
  local dest="$2"
  pond_sync_satty_css
  satty \
    --filename "$src" \
    --output-filename "$dest" \
    --copy-command "wl-copy --type image/png" \
    --actions-on-enter save-to-clipboard,save-to-file,exit \
    --actions-on-escape exit \
    --early-exit all \
    --save-after-copy \
    --font-family "Onest" \
    --corner-radius 12 \
    --resize smart \
    --disable-notifications \
    --title "Screenshot" \
    >/dev/null 2>&1 || true

  if [ -s "$dest" ]; then
    wl-copy --type image/png < "$dest"
    qs -c pond-hypr ipc call screenshot receive "$dest" >/dev/null 2>&1 || true
  fi
}

if [ "$mode" = "color" ]; then
  color="$(hyprpicker -a 2>/dev/null || true)"
  if [ -n "$color" ]; then
    notify-send -a "Pond Capture" -t 2500 "Color copied" "$color" >/dev/null 2>&1 || true
  fi
  exit 0
fi

mkdir -p "$out_dir"
file="$out_dir/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"

case "$mode" in
  annotate-region)
    geom="$(select_region)" || exit 0
    [ -n "$geom" ] || exit 0
    tmp="$(mktemp /tmp/pond-shot-XXXXXX.png)"
    trap 'rm -f "$tmp"' EXIT
    grim -g "$geom" "$tmp"
    annotate_and_finish "$tmp" "$file"
    exit 0
    ;;
  annotate-screen)
    tmp="$(mktemp /tmp/pond-shot-XXXXXX.png)"
    trap 'rm -f "$tmp"' EXIT
    capture_monitor "$tmp"
    annotate_and_finish "$tmp" "$file"
    exit 0
    ;;
  region)
    geom="$(select_region)" || exit 0
    [ -n "$geom" ] || exit 0
    grim -g "$geom" "$file"
    ;;
  screen)
    capture_monitor "$file"
    ;;
  full)
    grim "$file"
    ;;
  *)
    echo "Usage: $0 [annotate-region|annotate-screen|region|screen|full|color]" >&2
    exit 1
    ;;
esac

wl-copy --type image/png < "$file"
qs -c pond-hypr ipc call screenshot receive "$file" >/dev/null 2>&1 || true
