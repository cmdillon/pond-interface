#!/usr/bin/env bash
set -euo pipefail

mode="${1:-region}"
out_dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
mkdir -p "$out_dir"
file="$out_dir/Screenshot_$(date +%Y-%m-%d_%H-%M-%S).png"

case "$mode" in
  region)
    geom="$(slurp -b '#00000066' -c '#cba6f7dd' -s '#cba6f722' -w 2)" || exit 0
    [ -n "$geom" ] || exit 0
    grim -g "$geom" "$file"
    ;;
  screen)
    mon="$(hyprctl -j monitors 2>/dev/null | python3 -c 'import sys,json; ms=json.load(sys.stdin); f=[m["name"] for m in ms if m.get("focused")]; print(f[0] if f else "")' 2>/dev/null || true)"
    if [ -n "$mon" ]; then
      grim -o "$mon" "$file"
    else
      grim "$file"
    fi
    ;;
  full)
    grim "$file"
    ;;
  *)
    echo "Usage: $0 [region|screen|full]" >&2
    exit 1
    ;;
esac

wl-copy --type image/png < "$file"
qs -c pond-hypr ipc call screenshot receive "$file" >/dev/null 2>&1 || true
