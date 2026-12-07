#!/usr/bin/env bash
# Quick lock/screen-off menu via wofi.

choice=$(printf "Lock\nScreen Off" \
  | wofi --dmenu --prompt "Lock" --width 280 --height 160)

case "$choice" in
  Lock)         loginctl lock-session ;;
  "Screen Off") loginctl lock-session && sleep 0.5 && hyprctl dispatch 'hl.dsp.dpms({ action = "off" })' ;;
esac
