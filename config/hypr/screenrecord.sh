#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=pond-theme.sh
source "$script_dir/pond-theme.sh"
pond_load_palette

mode="${1:-toggle-region}"
runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
pid_file="$runtime_dir/pond-screenrecord.pid"
out_track="$runtime_dir/pond-screenrecord.file"
log_file="$runtime_dir/pond-screenrecord.log"
out_dir="${XDG_VIDEOS_DIR:-$HOME/Videos}/Recordings"

notify() {
  notify-send -a "Pond Capture" "$@" >/dev/null 2>&1 || true
}

set_shell_recording() {
  local active="$1"
  local path="${2:-}"
  local auto_hide="${3:-true}"
  qs -c pond-hypr ipc call capture setRecording "$active" "$path" "$auto_hide" >/dev/null 2>&1 || true
}

is_recording() {
  if [ -f "$pid_file" ]; then
    local pid
    pid="$(cat "$pid_file" 2>/dev/null || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
    rm -f "$pid_file" "$out_track"
  fi
  return 1
}

stop_recording() {
  if ! [ -f "$pid_file" ]; then
    set_shell_recording false ""
    return 0
  fi

  local pid out
  pid="$(cat "$pid_file" 2>/dev/null || true)"
  out="$(cat "$out_track" 2>/dev/null || true)"

  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
    kill -INT "$pid" 2>/dev/null || true
    for _ in $(seq 1 60); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
  fi

  rm -f "$pid_file" "$out_track"
  set_shell_recording false ""

  if [ -n "$out" ] && [ -s "$out" ]; then
    notify -t 3500 "Recording saved" "$(basename "$out")"
  else
    notify -t 3000 "Recording stopped" "No video frames were captured"
  fi
}

active_monitor() {
  hyprctl -j monitors 2>/dev/null \
    | python3 -c 'import sys,json; ms=json.load(sys.stdin); f=[m["name"] for m in ms if m.get("focused")]; print(f[0] if f else "")' \
      2>/dev/null || true
}

vaapi_render_node() {
  local r name drv
  for r in /dev/dri/renderD*; do
    [ -e "$r" ] || continue
    name="$(basename "$r")"
    drv="$(grep -m1 '^DRIVER=' "/sys/class/drm/$name/device/uevent" 2>/dev/null | cut -d= -f2 || true)"
    case "$drv" in
      i915|xe|amdgpu)
        echo "$r"
        return 0
        ;;
    esac
  done
  return 1
}

desktop_audio_source() {
  local sink
  sink="$(pactl get-default-sink 2>/dev/null || true)"
  if [ -n "$sink" ]; then
    echo "${sink}.monitor"
  fi
}

start_recording() {
  local target_mode="$1"
  local -a target_args=()
  local auto_hide="true"

  case "$target_mode" in
    region)
      local geom
      geom="$(slurp -b "$POND_SLURP_BG" -c "$POND_SLURP_REC_BORDER" -s "$POND_SLURP_REC_SEL" -w 2)" || exit 0
      [ -n "$geom" ] || exit 0
      target_args=(-g "$geom")
      # Keep pill visible if the selected region does not overlap the top-right corner.
      auto_hide="$(hyprctl -j monitors 2>/dev/null | python3 -c '
import sys, json, re
geom = sys.argv[1]
m = re.match(r"^\s*(-?\d+),(-?\d+)\s+(\d+)x(\d+)\s*$", geom)
if not m:
    print("true"); sys.exit(0)
rx, ry, rw, rh = map(int, m.groups())
try:
    ms = json.load(sys.stdin)
except Exception:
    print("true"); sys.exit(0)
for mon in ms:
    mx = int(mon.get("x", 0))
    my = int(mon.get("y", 0))
    scale = float(mon.get("scale", 1.0) or 1.0)
    mw = int(round(float(mon.get("width", 0)) / scale))
    # Pill sits in top-right ~240x70 logical px of each monitor
    px1, py1, px2, py2 = mx + mw - 240, my, mx + mw, my + 70
    if rx < px2 and (rx + rw) > px1 and ry < py2 and (ry + rh) > py1:
        print("true"); sys.exit(0)
print("false")
' "$geom" 2>/dev/null || echo "true")"
      ;;
    screen)
      local mon
      mon="$(active_monitor)"
      if [ -n "$mon" ]; then
        target_args=(-o "$mon")
      fi
      auto_hide="true"
      ;;
    *)
      echo "Unknown target mode: $target_mode" >&2
      exit 1
      ;;
  esac

  local -a codec_args=()
  local render_dev=""
  if render_dev="$(vaapi_render_node 2>/dev/null || true)" && [ -n "$render_dev" ]; then
    codec_args=(-c h264_vaapi -d "$render_dev")
  else
    codec_args=(-c libx264 -p preset=veryfast -x yuv420p)
  fi

  local -a audio_args=()
  local audio_src=""
  audio_src="$(desktop_audio_source || true)"
  if [ -n "$audio_src" ]; then
    audio_args=(--audio="$audio_src")
  fi

  mkdir -p "$out_dir"
  local file="$out_dir/Recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"

  # Run via Wayland compositor capture so Hyprland no_screen_share hides Pond's recording pill.
  setsid wf-recorder \
    "${target_args[@]}" \
    "${codec_args[@]}" \
    "${audio_args[@]}" \
    -f "$file" \
    >"$log_file" 2>&1 < /dev/null &
  local pid=$!

  echo "$pid" > "$pid_file"
  echo "$file" > "$out_track"
  set_shell_recording true "$file" "$auto_hide"

  sleep 0.35
  if ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$pid_file" "$out_track"
    set_shell_recording false ""
    local err
    err="$(tail -n 2 "$log_file" 2>/dev/null || echo 'wf-recorder exited unexpectedly')"
    notify -u critical "Screen recording failed" "$err"
    exit 1
  fi
}

case "$mode" in
  stop)
    stop_recording
    ;;
  toggle-region|region)
    if is_recording; then
      stop_recording
    else
      start_recording region
    fi
    ;;
  toggle-screen|screen)
    if is_recording; then
      stop_recording
    else
      start_recording screen
    fi
    ;;
  status)
    if is_recording; then
      echo "recording $(cat "$out_track" 2>/dev/null || true)"
    else
      echo "idle"
    fi
    ;;
  *)
    echo "Usage: $0 [toggle-region|toggle-screen|region|screen|stop|status]" >&2
    exit 1
    ;;
esac
