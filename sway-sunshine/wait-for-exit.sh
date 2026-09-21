#!/bin/bash
# Blocks until the headless Sway session's launched app has truly exited --
# not merely until no window is currently visible. Lets Sunshine app entries
# run as `cmd` (tracked) instead of `detached` (fire-and-forget), so
# Sunshine ends the Moonlight session automatically when this script
# returns, instead of leaving the stream connected and showing an empty
# desktop until the client manually disconnects.
#
# Tracks the FULL SET of processes that own windows (read directly from
# swaymsg's own tree -- no per-app process name needed), and only declares
# the app gone once there is BOTH no window present AND none of the
# processes that ever owned one during this run are still alive. Set-based,
# not single-pid, because a single "most recent" pid is an arbitrary pick
# from tree-traversal order and can't reliably represent "did the window
# set change" if windows ever briefly coexist.
#
# This design was arrived at after three earlier approaches each broke in a
# confirmed, reproducible way:
#
#   1. Pattern-matching (`pgrep -f "<app>.exe"`): `pgrep -f` matches a
#      process's FULL command line, which always includes this very
#      script's own invocation (the pattern is passed as a literal
#      argument, so it's always present in its own argv). A launcher
#      wrapper using this pattern got stuck polling forever, matching only
#      itself, with zero actual app processes running.
#
#   2. Plain window-count ("0 windows = app is gone"): breaks for any
#      launcher that hands off to a child, e.g. a game launcher starting a
#      game. Confirmed directly: a launcher's own process can stay alive
#      the whole time a game runs, it just drops its own window first -- so
#      a bare window-count check declares the session over mid-handoff,
#      triggering the undo hook (which may kill windows) right as the game
#      was still starting. A fixed debounce timer papers over this but
#      either cuts a slow-loading game short or makes every real quit wait
#      needlessly long.
#
#   3. Single "last-seen pid, only nudge after a confirmed empty gap": the
#      actual gap between one window closing and its replacement mapping
#      can be shorter than one poll interval, so the tree is never actually
#      observed empty even though a real handoff happened. Comparing the
#      whole window-pid SET between polls catches the change itself, not a
#      timing window around it.
#
# It also applies a "redraw nudge" (see nudge_redraw below) whenever the
# window set changes, which fixes a separate, confirmed Sunshine capture
# issue -- see the Wine/launcher-apps section of the README for details.
#
# Usage: wait-for-exit.sh [poll-seconds] [startup-timeout-seconds]
#   poll-seconds             how often to recheck (default 2)
#   startup-timeout-seconds  give up waiting for the app's first window to
#                            appear after this long, in case it fails to
#                            launch at all (default 30)

set -uo pipefail
export SWAYSOCK="${SWAYSOCK:-/run/user/$(id -u)/sway-sunshine.sock}"

POLL="${1:-2}"
STARTUP_TIMEOUT="${2:-30}"

# Prints the set of pids owning real windows right now, one per line,
# numerically sorted so the set can be compared as a plain string.
window_pids() {
  swaymsg -t get_tree 2>/dev/null | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
pids = []
def walk(n):
    if isinstance(n, dict):
        wp = n.get("window_properties") or {}
        # Exclude Wine explorer.exe: its fallback systray window, which the
        # sample config scratchpad-hides (no real host tray to dock into).
        # Toggling fullscreen on a scratchpad window is untested and risks
        # pulling it back into view -- and it is not a window whose redraw
        # state matters anyway.
        if n.get("pid") is not None and (n.get("app_id") or wp) and wp.get("class") != "explorer.exe":
            pids.append(n["pid"])
        for c in n.get("nodes", []) + n.get("floating_nodes", []):
            walk(c)
walk(data)
for p in sorted(pids):
    print(p)
'
}

pid_alive() {
  [ -n "$1" ] && kill -0 "$1" 2>/dev/null
}

# Toggling fullscreen off/on forces Sway to recompute a window's geometry
# from scratch, which forces both a clean borderless layout and a full
# redraw/damage signal. Confirmed directly, twice: (1) after a game exits
# and a launcher regains its own window, Sunshine's damage-tracked capture
# can get stuck showing a stale black frame even though the window is
# completely healthy from Sway's own perspective; (2) on a plain first
# launch, a Wine app's window can map with a stray client-side titlebar
# visible despite Sway reporting fullscreen_mode 1 -- this same toggle also
# cleanly strips it. Applied once per fresh window-set change, not as a
# standing policy -- an always-on fullscreen-forcing loop fights apps that
# manage their own window state and was reverted during testing for
# exactly that reason.
nudge_redraw() {
  swaymsg "[pid=$1] fullscreen disable" >/dev/null 2>&1
  sleep 1
  swaymsg "[pid=$1] fullscreen enable" >/dev/null 2>&1
}

# Wait for the app's first window to actually appear, rather than assuming a
# fixed grace period was long enough.
elapsed=0
while [ -z "$(window_pids)" ]; do
  if [ "$elapsed" -ge "$STARTUP_TIMEOUT" ]; then
    break
  fi
  sleep "$POLL"
  elapsed=$((elapsed + POLL))
done

# Give whatever just appeared a moment to get past any splash/intro screen
# before the first nudge. We don't know whether a given app's splash and
# its real main window share one pid (a content change we can't detect
# here) or are genuinely separate windows -- either way, nudging
# immediately risks landing on the splash and never touching the window
# that actually matters. This is a timing heuristic, not a precise
# splash-vs-main detection, since there's no generic way to tell them apart.
sleep 3

last_pids=""
while true; do
  pids="$(window_pids | tr '\n' ' ')"
  pids="${pids% }"
  if [ -n "$pids" ]; then
    if [ "$pids" != "$last_pids" ]; then
      for p in $pids; do
        nudge_redraw "$p"
      done
    fi
    last_pids="$pids"
  else
    # No window right now -- only truly done once every process that ever
    # owned one during this run is confirmed dead too.
    still_alive=0
    for p in $last_pids; do
      if pid_alive "$p"; then
        still_alive=1
        break
      fi
    done
    [ "$still_alive" -eq 0 ] && break
  fi
  sleep "$POLL"
done

# Belt-and-suspenders: kill anything left behind (e.g. a window that closed
# its content but didn't tear down cleanly) before handing back to Sunshine.
swaymsg '[title=".*"] kill' >/dev/null 2>&1 || true

# Without this, the script's exit code is whatever the loop's last (failed,
# by definition -- that's what ended the loop) check returned. A tracked
# `cmd` process exiting non-zero reads to Sunshine as an abnormal
# termination rather than a clean app-quit, which is why the client would
# otherwise show an error-style "Connection Terminated" popup instead of a
# graceful transition back to the app grid.
exit 0
