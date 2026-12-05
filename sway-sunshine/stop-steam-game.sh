#!/bin/bash
# Shuts down Steam in the headless session and restarts it on the main desktop
#
# Runs as Sunshine's undo-cmd, which fires right after start-steam-game.sh's
# wait-for-exit.sh already confirmed Steam's process is gone -- so in the
# normal quit-from-inside-Steam path, Steam is ALWAYS already dead by the
# time this script runs. `steam -shutdown` against an already-dead instance
# doesn't message anything -- it launches a whole new Steam client just to
# send that signal, which boots its own UI (window, GPU query, a Proton
# prefix touch) before exiting again. Confirmed directly: this added a
# ~12s tail after every quit, visibly flashed a Steam window, and once even
# crashed a Wine helper process mid-boot. Only run the shutdown/wait/kill
# dance if Steam is actually still running (e.g. the session was torn down
# some other way than an in-Steam quit).
if pgrep -x steam > /dev/null 2>&1; then
    steam -shutdown 2>/dev/null

    for i in $(seq 1 15); do
        pgrep -x steam > /dev/null 2>&1 || break
        sleep 1
    done

    if pgrep -x steam > /dev/null 2>&1; then
        pkill -x steam 2>/dev/null
        sleep 2
    fi
fi

# Clean up IPC
rm -f ~/.steam/steam.pid 2>/dev/null
rm -f /tmp/steam_singleton_* 2>/dev/null
