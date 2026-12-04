#!/bin/zsh
# Runs JournalPlan on this Mac. Extra args go to `flutter run`.
source "${0:A:h}/_common.sh"
run_on macos "$@"
