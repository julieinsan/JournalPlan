# JournalPlan

A personal planner and journal for Mac, iPad and Android, synced through Google Drive.
`PRODUCT-SPEC.md` says what it is; `BUILD-PLAN.md` says how and in what order it gets built.

## Run

```bash
./scripts/run-mac.sh       # this Mac
./scripts/run-ipad.sh      # iPad on USB or the same Wi-Fi
./scripts/run-android.sh   # phone on USB or Wireless debugging
```

The scripts pass the OAuth client IDs from the git-ignored `config/google_oauth.json`
(`./scripts/check-oauth-config.sh` checks it). Extra arguments go to `flutter run`,
e.g. `./scripts/run-mac.sh --release`.

## Test

```bash
./scripts/test.sh                   # codegen + analyze + all tests; must pass before a commit
./scripts/test.sh --update-goldens  # after a deliberate UI change, then review the PNGs
./scripts/test.sh --drive           # also run the Drive contract against real Drive (JournalPlan-test/)
```

`--drive` uses the Mac app's saved sign-in, so sign in once in the Mac app first.

## Sign-in and Drive

The app asks only for `drive.file`: it sees files it created, in a `JournalPlan/` folder in
My Drive. Mac signs in through the browser (tokens in the login keychain); iPad and Android
use Google's sign-in sheet. Settings → **Run Drive check** writes `devices/<device>.json` and
lists every device that has checked in. Spike findings are in `docs/decisions/`.

## Layout

- `app/` the Flutter project (`lib/app` theme/router/providers, `lib/core` dates/ids,
  `lib/data/db` Drift schema, `lib/features/*` screens, `lib/widgets` shared UI)
- `config/` OAuth client IDs (real file git-ignored)
- `docs/` setup notes and `decisions/` (one file per spike)
- `scripts/` run, test and install scripts
- `site/` homepage and privacy policy for the OAuth consent screen

After changing anything in `lib/data/db/`, regenerate code with
`cd app && dart run build_runner build` (`test.sh` does this too).
