#!/bin/zsh
# Analyze + all tests. Must pass before every commit.
#   ./scripts/test.sh                  analyze and run tests
#   ./scripts/test.sh --update-goldens regenerate golden images after a deliberate UI change
#   ./scripts/test.sh --drive          also run the Drive contract against real Google Drive
#                                      (JournalPlan-test/ folder; sign in once in the Mac app first)
source "${0:A:h}/_common.sh"
cd "$APP" || exit 1
set -e
drive=0
args=()
for a in "$@"; do
  if [[ $a == --drive ]]; then drive=1; else args+=("$a"); fi
done
dart run build_runner build --delete-conflicting-outputs >/dev/null
flutter analyze
flutter test "${args[@]}"
if (( drive )); then
  flutter test integration_test/drive_contract_test.dart -d macos \
    --dart-define-from-file="$OAUTH"
fi
