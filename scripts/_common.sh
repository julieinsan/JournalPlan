# Shared helpers for the run scripts. Source, don't execute.
export PATH="$HOME/Developer/flutter/bin:$PATH"
ROOT="${0:A:h}/.."
APP="$ROOT/app"
OAUTH="$ROOT/config/google_oauth.json"

# Prints the id of the first connected device whose targetPlatform starts
# with $1 (android, ios, darwin).
device_id() {
  flutter devices --machine 2>/dev/null | /usr/bin/python3 -c '
import json, sys
p = sys.argv[1]
for d in json.load(sys.stdin):
    if d.get("targetPlatform", "").startswith(p):
        print(d["id"]); break' "$1"
}

# flutter run with the OAuth client IDs passed as --dart-define values.
run_on() {
  local id=$1; shift
  [[ -f $OAUTH ]] || { echo "✗ $OAUTH missing (see config/google_oauth.example.json)"; exit 1; }
  "$ROOT/scripts/gen-ios-config.sh" || exit 1
  cd "$APP" || exit 1
  exec flutter run -d "$id" --dart-define-from-file="$OAUTH" "$@"
}
