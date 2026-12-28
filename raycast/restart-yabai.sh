#!/bin/bash

# @raycast.schemaVersion 1
# @raycast.title Restart yabai
# @raycast.mode compact
# @raycast.packageName Window Management
# @raycast.icon 🪟
# @raycast.description Force-restart the yabai launchd agent, even if it is hung.

# Installed by nix/modules/home/raycast.nix. In compact mode Raycast shows the
# last line of output, and treats a non-zero exit as a failure.

set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin

uid=$(id -u)
# nix-darwin's label, so `yabai --restart-service` does not find it.
service="gui/$uid/org.nixos.yabai"

if ! launchctl print "$service" >/dev/null 2>&1; then
  echo "yabai agent is not loaded"
  exit 1
fi

old_pids=$(pgrep -U "$uid" -x yabai)

# Force-quit yabai itself first. The agent runs it under script(1), so
# `launchctl kickstart -k` alone only signals the wrapper: a hung yabai stalls
# that for many seconds, and can keep the lock file that a new instance needs.
if [ -n "$old_pids" ]; then
  # shellcheck disable=SC2086 # one argument per pid
  kill -KILL $old_pids 2>/dev/null
  sleep 0.5
fi

# KeepAlive has usually respawned the agent by now. Without -k this leaves a
# running agent alone, and starts one that is stopped or waiting to respawn.
if ! launchctl kickstart "$service" >/dev/null 2>&1; then
  echo "launchctl could not restart yabai"
  exit 1
fi

# launchd can wait 10s before it respawns a job that exits early.
for _ in {1..24}; do
  sleep 0.5
  pid=$(pgrep -U "$uid" -n -x yabai)
  if [ -n "$pid" ] && [[ " ${old_pids//$'\n'/ } " != *" $pid "* ]]; then
    # Make sure it stays up; a bad start exits almost immediately.
    sleep 1
    if kill -0 "$pid" 2>/dev/null; then
      echo "yabai restarted"
      exit 0
    fi
  fi
done

echo "yabai did not come back; see /tmp/yabai-verbose-*.log"
exit 1
