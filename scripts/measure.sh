#!/bin/bash
# What the running UltiNotch costs, helpers included. Start the app, put it in the state you want
# to know about, leave the Mac alone, and run:  scripts/measure.sh "idle" [seconds]
# Moves nothing and clicks nothing. Figures come from macOS's own accounting (proc_pid_rusage).
set -euo pipefail
name="${1:-idle}"; seconds="${2:-60}"
pid=$(pgrep -xn UltiNotch) || { echo "UltiNotch isn't running."; exit 1; }
tool="$(mktemp -d)/usage"
clang -fobjc-arc -framework AppKit -o "$tool" "$(dirname "$0")/ci/ScreenHelper.m"
echo "Measuring “$name” for $seconds seconds…"
read -r cpu wakeups memory idle count < <("$tool" usage "$pid" "$seconds")
echo "$name: $cpu% of one core, $wakeups wakeups a second ($idle of them out of real sleep), $memory MB, $count processes"
