#!/bin/zsh
# Runs JournalPlan on the connected Android phone (USB or wireless debugging).
source "${0:A:h}/_common.sh"
id=$(device_id android)
[[ -n $id ]] || { echo "✗ No Android device found. Plug in the phone or turn on Wireless debugging."; exit 1; }
run_on "$id" "$@"
