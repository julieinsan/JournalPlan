#!/bin/zsh
# Analyze + all tests. Must pass before every commit.
#   ./scripts/test.sh                  analyze and run tests
#   ./scripts/test.sh --update-goldens regenerate golden images after a deliberate UI change
source "${0:A:h}/_common.sh"
cd "$APP" || exit 1
set -e
dart run build_runner build --delete-conflicting-outputs >/dev/null
flutter analyze
flutter test "$@"
