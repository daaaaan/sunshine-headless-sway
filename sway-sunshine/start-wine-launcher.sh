#!/bin/bash
# Example launcher for a Windows game launcher (Ubisoft Connect, GOG
# Galaxy, etc.) running under Wine in the headless Sway session. Copy this
# and adjust WINE_PREFIX / the executable path for your own launcher --
# this is a template, not a drop-in script.
#
# Usage: start-wine-launcher.sh
set -uo pipefail
export SWAYSOCK="/run/user/$(id -u)/sway-sunshine.sock"

WINE_PREFIX="/path/to/your/wineprefix"
LAUNCHER_EXE="C:/path/to/YourLauncher.exe"

# Read the actual current headless output size rather than trusting
# SUNSHINE_CLIENT_WIDTH/HEIGHT to be forwarded into this script's own
# environment -- set-resolution.sh's prep-cmd already set HEADLESS-1's mode
# to match what Moonlight negotiated, moments before this script runs, so
# querying sway directly is the one source of truth that's guaranteed
# correct regardless of what Sunshine does or doesn't forward.
RES="$(swaymsg -t get_outputs | python3 -c '
import json, sys
data = json.load(sys.stdin)
for o in data:
    if o.get("name") == "HEADLESS-1":
        m = o.get("current_mode") or {}
        print(str(m.get("width")) + "x" + str(m.get("height")))
        break
')"

# `wine explorer /desktop=Default,WxH` runs the launcher (and anything it
# spawns, e.g. a game) inside Wine's own explicit virtual desktop, capped
# to the given size. This is necessary, not cosmetic: the headless Sway
# output is fully virtual with no real monitor limiting it, so a game can
# freely switch to a resolution far larger than what Moonlight negotiated
# just by asking for it in its own in-game display settings -- confirmed
# directly (a 4K-capable game switched itself to 4K from its own settings
# menu despite the client having negotiated 1080p). The virtual desktop
# makes Wine's own emulated monitor report only this one size, so the game
# genuinely cannot see or request anything larger -- not just get denied
# after asking.
swaymsg exec "env 'WINEPREFIX=${WINE_PREFIX}' wine explorer '/desktop=Default,${RES}' '${LAUNCHER_EXE}'"

# Block until the launcher (and anything it launched) actually closes, so
# Sunshine (running this as `cmd`, not `detached`) ends the Moonlight
# session automatically. See "Ending sessions cleanly" in the README --
# wait-for-exit.sh also applies a redraw nudge on every window-set change,
# which is what fixes the black-screen issue described below.
"$(dirname "$0")/wait-for-exit.sh"
