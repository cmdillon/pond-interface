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
  qs -c pond-hypr ipc call capture setRecording "$active" "$path" >/dev/null 2>&1 || true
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

start_recording() {
  local target_mode="$1"
  local target=""

  case "$target_mode" in
    region)
      target="$(slurp -f '%wx%h+%x+%y' -b "$POND_SLURP_BG" -c "$POND_SLURP_REC_BORDER" -s "$POND_SLURP_REC_SEL" -w 2)" || exit 0
      [ -n "$target" ] || exit 0
      ;;
    screen)
      target="$(active_monitor)"
      [ -n "$target" ] || target="screen"
      ;;
    *)
      echo "Unknown target mode: $target_mode" >&2
      exit 1
      ;;
  esac

  mkdir -p "$out_dir"
  local file="$out_dir/Recording_$(date +%Y-%m-%d_%H-%M-%S).mp4"

  # Start hardware-accelerated capture in its own session so stopping never depends on caller lifecycle.
  setsid gpu-screen-recorder \
    -w "$target" \
    -f 60 \
    -c mp4 \
    -ac aac \
    -a default_output \
    -o "$file" \
    >"$log_file" 2>&1 < /dev/null &
  local pid=$!

  echo "$pid" > "$pid_file"
  echo "$file" > "$out_track"
  set_shell_recording true "$file"

  sleep 0.35
  if ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$pid_file" "$out_track"
    set_shell_recording false ""
    local err
    err="$(tail -n 2 "$log_file" 2>/dev/null || echo 'gpu-screen-recorder exited unexpectedly')"
    notify -u critical "Screen recording failed" "$err"
    exit 1
  fi
}

case "$mode" in
  stop)
    stop_recording
    ;;
  toggle-region)
    if is_recording; then
      stop_recording
    else
      start_recording region
    fi
    ;;
  toggle-screen)
    if is_recording; then
      stop_recording
    else
      start_recording screen
    fi
    ;;
  region)
    if is_recording; then
      stop_recording
    else
      start_recording region
    fi
    ;;
  screen)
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
