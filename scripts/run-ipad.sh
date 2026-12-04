#!/bin/zsh
# Runs JournalPlan on the iPad (USB or same Wi-Fi). First time: trust the
# developer certificate on the iPad under Settings → General → VPN & Device Management.
source "${0:A:h}/_common.sh"
id=$(device_id ios)
[[ -n $id ]] || { echo "✗ No iPad found. Unlock it and make sure it's on the same Wi-Fi (or plug it in)."; exit 1; }
run_on "$id" "$@"
