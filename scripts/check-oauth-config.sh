#!/bin/zsh
# Checks config/google_oauth.json is filled in and well-formed.
# Prints only OK / problems, never the values themselves.
cd "${0:A:h}/.." || exit 1
f=config/google_oauth.json
if [[ ! -f $f ]]; then
  echo "✗ $f not found. Run: cp config/google_oauth.example.json $f"; exit 1
fi
if ! plutil -convert xml1 -o /dev/null "$f" 2>/dev/null; then
  echo "✗ $f isn't valid JSON (a missing quote or comma, or curly “smart” quotes?)"; exit 1
fi
if git check-ignore -q "$f" 2>/dev/null || grep -qx "$f" .gitignore; then
  echo "✓ $f is git-ignored"
else
  echo "✗ $f is NOT git-ignored"; fail=1
fi
get() { plutil -extract "$1" raw -o - "$f" 2>/dev/null }
check() { # key, regex, description
  local v; v=$(get "$1")
  if [[ -z $v ]]; then echo "✗ $1 is empty"; fail=1
  elif [[ $v =~ $2 ]]; then echo "✓ $1 looks right"
  else echo "✗ $1 doesn't look like $3"; fail=1; fi
}
cid='^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$'
check android_client_id     "$cid" "a client ID (…apps.googleusercontent.com)"
check ios_client_id         "$cid" "a client ID (…apps.googleusercontent.com)"
check ios_url_scheme        '^com\.googleusercontent\.apps\.[0-9]+-[a-z0-9]+$' "an iOS URL scheme (com.googleusercontent.apps.…)"
check web_client_id         "$cid" "a client ID (…apps.googleusercontent.com)"
check desktop_client_id     "$cid" "a client ID (…apps.googleusercontent.com)"
check desktop_client_secret '^GOCSPX-[A-Za-z0-9_-]+$' "a client secret (GOCSPX-…)"
# All five IDs should belong to the same Cloud project (same number prefix).
nums=$(for k in android_client_id ios_client_id web_client_id desktop_client_id; do get $k | cut -d- -f1; done | sort -u | grep -c .)
[[ $nums -gt 1 ]] && { echo "✗ client IDs come from different Google Cloud projects"; fail=1; }
[[ -z $fail ]] && echo "All good." || exit 1
