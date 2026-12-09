# JournalPlan build plan

Dec 3, 2026 · drafted by Claude from `PRODUCT-SPEC.md` (Dec 2 snapshot)
If this plan and the spec disagree on *what* to build, the spec wins. This file decides *how* and *in what order*.

---

## 0. How to read this plan

- The work follows the spec's five phases. Each phase is split into **milestones** (M1.1, M1.2 …).
- A milestone is one reviewable chunk: Claude writes it with tests, Julie reviews the diff, runs it on her devices, and it gets committed. Most milestones are one or two working sessions.
- Each milestone lists **Build** (what gets written), **Tests**, **Julie does** (physical or review steps), and **Done when** (the check that closes it).
- Items marked **SPIKE** are short experiments that de-risk a decision before real code depends on it. A spike ends in a one-paragraph finding in `docs/decisions/`, not in production code.
- Phase gates come from the spec and are measured in real daily use. The next phase starts only when the gate is met. Small fixes can land during a gate period; new features can't.

### Where things stand (Dec 3, 2026)

| Done | Item |
| --- | --- |
| ✅ | Product spec finished and reviewed |
| ✅ | Mac toolchain: Flutter 3.50.1, Xcode 27.2, CocoaPods, Android SDK; `flutter doctor` clean |
| ✅ | All three devices detected (Mac, iPad 10th gen on iPadOS 26.5, Galaxy S25 on Android 17) |
| ✅ | Google Cloud project, Drive API, `drive.file` only, OAuth app **In production**, 4 clients (Android debug, iOS, Desktop, Web) in git-ignored `config/google_oauth.json` |
| ✅ | Homepage and privacy policy pages in `site/` for the OAuth Branding page |
| ✅ | M1.0 skeleton app: runs on Mac, iPad and phone (Dec 3) |
| ✅ | M1.1 sign-in and Drive gateway; spikes S1 and S2 answered, see `docs/decisions/` (Dec 3) |
| ✅ | M1.2 to-dos and the daily page; runs on Mac, iPad and phone (Dec 4). Overnight carry-over covered by tests, not yet seen on a device |
| ✅ | M1.3 habits: library, one-tap checks, weekly grid, chime; runs on Mac, iPad and phone (Dec 4). A full real week (Monday rollover, chime) is being checked during M1.4 |
| ✅ | M1.4 journal and mood: guiding question, autosaving journal, mood 1–5, gratitude line; survives kill-and-reopen on Mac, iPad and phone (Dec 5) |
| ✅ | M1.5 weekly setup: look back, choose habits (soft limit 5), top 3 with a free-text goal, creative themes preview; resumable draft; the week's habits and top 3 show on Today. Seen working on the Mac (Dec 9); iPad and phone not yet checked |
| ✅ | M1.6 sync engine: per-item merge, journal conflict copies and merge view, status line with details, Android background job, `docs/SYNC-FORMAT.md`. 375 tests incl. 1,000 randomized fault-injected runs; real-Drive run passes. Two-device exercise (airplane mode, to-dos, mood/gratitude, journal conflict) passed on Mac and phone (Dec 9); iPad not yet checked |
| ⏭ | **Next: M1.7 voice capture, basic (runs S3, S4)** |

### Rough timeline (estimate, not a commitment)

| Phase | Build time | Gate period | Earliest start of next phase |
| --- | --- | --- | --- |
| 1 · MVP | ~4 weeks | 2 weeks | early Feb 2027 |
| 2 · Habit loop | ~2 weeks | 2 weeks | early Mar 2027 |
| 3 · Creative layer | ~2–3 weeks | 2 weeks | mid Apr 2027 |
| 4 · Voice quality | ~3 weeks | until WER < 5% | mid May 2027 |
| 5 · Long view | ~2–3 weeks | 8-week metrics | summer 2027 |

Build time assumes a few sessions a week. Phase 1 is the longest because sync, sign-in and three platform builds all land there.

---

## 1. Architecture and repository layout

### 1.1 Repository

```
JournalPlan/
  PRODUCT-SPEC.md, BUILD-PLAN.md, SETUP-CHECKLIST.md
  config/
    google_oauth.json            git-ignored; read at build time
    google_oauth.example.json
  docs/
    GOOGLE-CLOUD-SETUP.md
    decisions/                   one short file per spike / decision (ADR style)
    SYNC-FORMAT.md               the Drive file formats, versioned
  scripts/
    check-oauth-config.sh
    run-mac.sh  run-android.sh  run-ipad.sh
    install-ipad.sh              build + install over Wi-Fi (used by the launchd job)
    ipad-reinstall.launchd.plist
    test.sh                      analyze + all tests
  site/                          GitHub Pages: homepage + privacy policy
  app/                           the Flutter project (journalplan)
    lib/
      main.dart
      app/                       router, theme, top-level providers
      core/                      ids, clock (HLC), dates/ISO weeks, result types, logging
      data/
        db/                      Drift database, tables, DAOs, migrations
        repositories/            one per entity; the only layer the UI talks to
      sync/
        drive/                   DriveGateway interface + googleapis implementation + fake
        codec/                   entity ⇄ JSON/Markdown file codecs
        merge/                   per-item merge rules (pure functions)
        engine/                  outbox, pull, push, scheduler
      auth/                      Google sign-in per platform, token storage
      voice/                     recorder, recognizers, whisper runner, transcript model
      notifications/
      features/
        today/  todos/  habits/  journal/  week_setup/  week_review/
        month/  goals/  calendar/  creative/  gallery/  search/  settings/
      widgets/                   shared UI: ink checkbox, cards, week strip
    test/  integration_test/
    macos/  ios/  android/
    native/                      platform-channel code for voice (Kotlin, Swift)
```

`flutter create --org com.juliesantos --project-name journalplan --platforms=macos,ios,android app`, then restrict iOS to iPad (`TARGETED_DEVICE_FAMILY = 2`).

### 1.2 Layers

```
UI (features/*)  ──watch──▶  Riverpod providers  ──▶  Repositories  ──▶  Drift (SQLite)
                                                           │
                                                           └─ every write also appends to the Outbox table
Sync engine  ◀── Outbox ── push ──▶ DriveGateway ──▶ Drive API v3 (JournalPlan/ folder)
             ◀── pull (changes.list) ── merge ──▶ Drift
```

Rules that keep this sane:

1. **The UI never touches Drive.** It reads and writes Drift only, through repositories. That makes every screen instant and offline.
2. **Repositories are the only writers.** Each write stamps `id` (UUID v7), `updatedAt` (hybrid logical clock), `deviceId`, and enqueues the affected *file* (e.g. `days/2026-12-03.json`) in the outbox.
3. **Merge logic is pure Dart** with no I/O, so it can be tested exhaustively.
4. **DriveGateway is an interface** with a real implementation and an in-memory fake. All sync tests run against the fake; a small, separately-run suite hits real Drive.

### 1.3 Key packages (exact versions pinned in M1.0)

| Need | Package |
| --- | --- |
| State | `flutter_riverpod`, `riverpod_annotation` + `riverpod_generator` |
| Database | `drift`, `drift_flutter` (bundled SQLite with FTS5), `drift_dev` |
| Navigation | `go_router` |
| Drive | `googleapis` (drive/v3), `googleapis_auth` |
| Sign-in | `google_sign_in` (Android, iPad), `googleapis_auth` loopback flow (macOS) |
| Secrets on device | `flutter_secure_storage` (Keychain / Android Keystore) |
| Background | `workmanager` (Android periodic sync) |
| Notifications | `flutter_local_notifications` |
| Audio | `record` (16 kHz mono AAC → .m4a), `just_audio` for playback |
| Speech (phone/iPad) | own platform channel (see SPIKE S3); `speech_to_text` as fallback |
| Mac extras | `tray_manager` (menu bar), `hotkey_manager` (global hotkey) |
| Widgets | `home_widget` (Android + iPadOS widgets) |
| Misc | `uuid`, `intl`, `path_provider`, `connectivity_plus`, `package_info_plus` |
| Tests | `flutter_test`, `mocktail`, `integration_test`, golden tests |

### 1.4 Config and secrets

- Client IDs reach the app with `flutter run --dart-define-from-file=../config/google_oauth.json`; the run scripts do this, so nobody types IDs.
- The iOS reversed-client-ID URL scheme goes into `Info.plist` from an `xcconfig` that a script generates from the same JSON (git-ignored).
- Tokens are stored in Keychain / Android Keystore via `flutter_secure_storage`, never in SQLite or Drive.

---

## 2. Data model and sync format

### 2.1 Local tables (Drift)

| Table | Columns (beyond `id`, `updatedAt` HLC, `deviceId`, `deletedAt`) |
| --- | --- |
| `goals` | title, why, year, status, sortOrder |
| `goal_milestones` | goalId, quarter (1–4), text, done |
| `habits` | name, daysOfWeek (bitmask), targetCount, goalId?, archived |
| `weeks` | isoWeek (`2026-W49`), top3 (JSON: text + goalId), reviewAnswers (JSON) |
| `week_habits` | isoWeek, habitId, sortOrder |
| `days` | date, mood (1–5)?, gratitude?, promptId?, promptStatus, rerollUsed |
| `todos` | date, text, done, dueDate?, carriedFrom?, sortOrder |
| `habit_checks` | date, habitId, count |
| `journal_entries` | date, bodyMarkdown, conflictOf? |
| `audio_clips` | date, path, durationMs, transcript, transcriptSource (`live`/`device`/`whisper`), editedByUser, driveFileId? |
| `months` | yearMonth, focus (3), reflection (5 answers) |
| `prompts` | theme, text, type, retired, lastUsedOn? |
| `creative_pieces` | date, promptId, text?, mediaPath?, code? |
| `settings` | key, value (JSON) |
| `outbox` | filePath, enqueuedAt, attempts, lastError |
| `sync_state` | key, value (changes page token, folder IDs, last sync time) |
| `drive_files` | path, driveFileId, headRevisionId, md5, lastSyncedAt |
| `journal_fts` | FTS5 virtual table over journal + creative text |

`deletedAt` makes deletes tombstones, so a delete on one device beats an older edit on another instead of the item resurrecting. Tombstones older than 90 days are purged.

### 2.2 Drive files

Exactly the spec's layout. Every JSON file carries a header:

```json
{ "format": "journalplan.day", "version": 1, "date": "2026-12-03",
  "items": { "todos": [ { "id": "…", "text": "…", "done": false, "updatedAt": "…", "deviceId": "mac-1a2b" } ],
             "habitChecks": [ … ], "mood": { "value": 4, "updatedAt": "…", "deviceId": "…" } } }
```

- Every mergeable item carries its own `updatedAt` and `deviceId`; single fields like `mood` are wrapped the same way. That is what makes "newer edit wins per item" possible.
- Journal entries are plain Markdown with a small YAML front matter (`id`, `updatedAt`, `deviceId`, `audio: [...]`). The body stays readable in any editor.
- `docs/SYNC-FORMAT.md` documents every file type; `version` lets later phases add fields without breaking older builds (unknown fields are preserved on rewrite).

### 2.3 Sync engine

**Clock.** A hybrid logical clock (wall time + counter + deviceId) instead of raw wall time, so a phone whose clock is 40 s fast can't silently win every conflict.

**Push.** For each file in the outbox: download the current Drive version (if `headRevisionId` changed since last sync), merge local items into it, upload, record the new `headRevisionId`. Drive v3 has no conditional write, so after upload the engine re-reads the revision; if another device slipped in between, it re-merges and uploads again (bounded retries). Because each day is its own file, this race is rare.

**Pull.** `changes.list` with a stored page token returns only files that changed. Each changed file is downloaded, decoded and merged into Drift; the UI updates through its watchers.

**Merge rules (pure functions, the heart of the test suite).**

| Case | Rule |
| --- | --- |
| Item exists on one side only | Keep it (unless the other side has a newer tombstone) |
| Item on both sides | Higher HLC wins, whole item |
| Delete vs edit | Higher HLC wins; a tombstone is just an item with `deletedAt` |
| Journal body edited on two devices since last sync | Keep both: the loser is saved as `journal/2026-12-03.conflict-<device>.md` and the entry shows a "merge needed" banner |
| Unknown fields from a newer format | Preserved untouched |

**Triggers.** On launch, on resume, 5 s after the last edit settles, every 15 min while open, and on Android a `workmanager` periodic job (~every 1–2 h, at the OS's discretion).

**Media.** Audio, sketches and photos upload as separate files after the JSON that references them; a missing media file shows a "still syncing" placeholder rather than an error. Android keeps the last 30 days of audio locally; Drive keeps everything.

---

## 3. Phase 1 · MVP

**Scope (spec):** daily page, to-dos, habits, journal, weekly setup; Drive sync and sign-in; voice capture; Mac, iPad and Android builds; iPad auto-reinstall.
**Gate:** edits sync both ways within 1 minute; no lost edits over 2 weeks of daily use.

### Spikes to run first (in M1.0–M1.1, before code depends on them)

| Spike | Question | Fallback if the answer is "no" |
| --- | --- | --- |
| **S1** Drive scope across clients | Can a file created via the Android client be read via the macOS desktop client? (`drive.file` access should be per Cloud project, not per client.) | Store a folder ID in `appProperties` and have each device open it once through the Drive picker |
| **S2** macOS loopback sign-in | Does `googleapis_auth`'s loopback flow work from a sandboxed Flutter Mac app (needs the `network.server` entitlement)? | Run the flow from a tiny non-sandboxed helper, or turn off the App Sandbox (fine for a personal app) |
| **S3** Record + recognize at once | Can the phone and iPad save the .m4a *and* run the built-in recognizer on the same mic stream? Android 13+ can feed audio to `SpeechRecognizer`; iPadOS can tap one `AVAudioEngine` for both. | Phase 1 saves audio only and shows "transcribing on Mac"; the Mac pass provides the text |
| **S4** whisper.cpp in the Mac app | Bundle the `whisper-cli` binary in the app and run it as a subprocess, or link via FFI? Measure large-v3-turbo speed on a 1-min clip with Metal. | Run whisper from a launchd helper outside the sandbox |
| **S5** Free-signing expiry | Can the iPad app read its own expiry from `embedded.mobileprovision`, and does `xcrun devicectl device install app` work over Wi-Fi unattended? | Countdown from install date stored at first launch (+7 days) |

Each spike: ~1–2 hours, result written to `docs/decisions/S<n>-<topic>.md`.

### M1.0 Skeleton app

- **Build:** Flutter project in `app/` (macOS, iPad-only iOS, Android); Riverpod + go_router; theme tokens from the spec (Paper/Card/Ink/Teal/Coral, light + dark; Source Serif + Inter bundled as assets; 12 px corners, hairline borders, no shadows); empty Today screen with the week strip; Drift database with all Phase 1 tables and migration v1; `git init`, extended `.gitignore` (build dirs, `.dart_tool`, generated xcconfig); `scripts/run-*.sh` and `scripts/test.sh`; README with run commands.
- **Tests:** theme golden tests (light/dark); a DB smoke test that opens, writes and reads every table; contrast check that every text token pair is ≥ 4.5:1.
- **Julie does:** runs `./scripts/run-mac.sh`, `run-android.sh`, `run-ipad.sh`; trusts the developer certificate on the iPad (Settings → General → VPN & Device Management) the first time.
- **Done when:** the app opens to the empty Today screen on all three devices, in both light and dark mode.

### M1.1 Sign-in and Drive gateway (runs S1, S2)

- **Build:** `auth/` with a common `AuthService` interface; `google_sign_in` on Android and iPad, loopback OAuth on macOS, `drive.file` scope only; refresh tokens in secure storage; signed-out screen. `DriveGateway` interface (ensure folder, list, download, upload, changes) with the googleapis implementation and an in-memory fake. Creates `JournalPlan/` and its year/subfolders on first run.
- **Tests:** fake gateway contract tests (the same test suite runs against the fake and, optionally with a flag, real Drive in a `JournalPlan-test/` folder); token refresh and sign-out paths.
- **Julie does:** signs in on each device and clicks through the "unverified app" warning once each; confirms in drive.google.com that one `JournalPlan/` folder exists, not three.
- **Done when:** all three devices sign in, survive an app restart without re-prompting, and write/read a test file the others can see.

### M1.2 To-dos and the daily page

- **Build:** Today screen layout per the spec (Mac and iPad landscape: two columns; iPad portrait and Android: one column with habits/prompt first). To-dos: add, check off (ink-fill animation, respects reduce-motion), reorder by drag, due date, delete with undo. Carry-over: on the first open of a new day, unfinished to-dos from earlier days move to today with a "carried" flag (never silently dropped). Week strip navigates to other days.
- **Tests:** repository tests (CRUD, ordering, carry-over across a skipped day, across month and year boundaries, and ISO week 53); widget tests for add/check/reorder; keyboard navigation test on Mac.
- **Done when:** a week of to-dos can be planned offline on one device and the carry-over works after leaving the app closed overnight.

### M1.3 Habits

- **Build:** habit library in settings (name, days of week, target count); Today shows one-tap checks for today's scheduled habits; the weekly habit grid fills as checks happen; soft chime when a week's grid completes (setting to mute).
- **Tests:** scheduled-day logic, multi-count habits, grid completion %, week boundaries.
- **Done when:** habits for a full week can be checked and the grid is correct on Mac, iPad and phone (local only; sync comes in M1.6).

### M1.4 Journal and mood

- **Build:** journal editor with serif body text, a rotating guiding question (fixed list for now), autosave; mood 1–5 and one gratitude line on the daily page. Markdown stored as-is.
- **Tests:** autosave debounce, codec round-trip (Markdown + front matter ⇄ DB), empty-day handling.
- **Done when:** a journal entry typed on any device survives kill-and-reopen.

### M1.5 Weekly setup (guided, ~5 min)

- **Build:** 4-step flow from the spec: review last week's grid and carried to-dos → choose habits (soft limit 5, warning not block) → top 3 priorities (goal link is a free-text placeholder until Phase 5 goals exist) → preview the week's creative themes (static list until Phase 3). Entry point on the Today screen on Sundays and from the menu any day.
- **Tests:** flow state machine (back/forward, resume halfway), first-ever week with no history.
- **Done when:** Julie completes a real weekly setup and the Today screen reflects it.

### M1.6 Sync engine (the riskiest piece)

- **Build:** HLC; outbox; codecs for every Phase 1 file type; merge functions; push and pull loops; scheduler with all triggers; Android `workmanager` job; sync status indicator (synced / syncing / offline / error with a "details" sheet); conflict banner and side-by-side merge view for journal conflicts; `docs/SYNC-FORMAT.md` v1.
- **Tests (this is where most test effort goes):**
  - Merge unit tests for every row of the rules table, plus property-based tests: random edit sequences on two or three simulated devices, synced in random order, must converge to the same state and lose no item that isn't tombstoned.
  - Engine tests against the fake gateway with injected faults: upload fails halfway, network drops mid-pull, app killed between upload and DB commit, a device offline for 3 days, clocks 2 minutes apart.
  - Codec round-trip and "unknown field preserved" tests.
  - An opt-in real-Drive test run (`./scripts/test.sh --drive`) against `JournalPlan-test/`.
- **Julie does:** the two-device exercise: airplane mode on the phone, edit the same day on phone and Mac, reconnect, check the result; repeat with a journal entry to see the conflict banner.
- **Done when:** edits on any device appear on the others within 1 minute while all are open; the fault-injection suite passes 1,000 randomized runs.
- **As built (Dec 9):**
  - While the app is open it syncs every 30 s instead of every 15 min: the 1-minute gate needs it, and an idle poll is one small `changes.list` call. It also syncs when the app goes to the background.
  - Mood and gratitude merge as separate items (per-field stamps, schema v3), so both survive when set on different devices. To-dos stay whole-item, as planned.
  - Purging tombstones older than 90 days (§2.1) is not built yet; it moves to M1.9.
  - `./scripts/test.sh --sync-runs=1000` runs the randomized suite at the full 1,000 (default 100, about 5 s).

### M1.7 Voice capture, basic (runs S3, S4)

- **Build:**
  - Hold-to-talk button ("Talk it out" in the journal header; also on to-do add). 16 kHz mono .m4a with the system noise suppression on and a level meter.
  - **Mac:** after recording, whisper.cpp large-v3-turbo produces the transcript. First-run model download (~1.6 GB) with progress, stored in `~/Library/Application Support/JournalPlan/models/`, never in Drive.
  - **Phone and iPad:** the built-in recognizer's final text becomes the transcript, marked "draft transcript" (or audio only, if S3 says so).
  - Result lands as a journal line or a to-do (Julie picks before or after recording). Audio uploads to `media/audio/`.
- **Tests:** transcript model and the "edited by user" flag; whisper runner with a short fixture clip on Mac (tagged, runs locally only); recorder state machine.
- **Julie does:** grants microphone and speech permissions on each device; records a few real notes.
- **Done when:** a voice note on each device lands as text in the right place and its audio is in Drive.

### M1.8 iPad auto-reinstall (runs S5)

- **Build:** `scripts/install-ipad.sh` (build release-signed for the iPad, install with `devicectl` over Wi-Fi, log to `~/Library/Logs/JournalPlan/`); a launchd agent that runs daily at 19:30 and installs only when 5 or more days have passed since the last successful install (so a missed evening is retried the next day), with `scripts/` commands to install and remove the agent; failure path posts a Mac notification with a "Reinstall to iPad" action that reruns the script. In the iPad app: a quiet banner 2 days before expiry.
- **Tests:** expiry-date parsing (unit), script dry-run mode.
- **Julie does:** sets a daily scheduled wake for 19:25 (one `sudo pmset repeat wakeorpoweron MTWRFSU 19:25:00` command, which Claude will give step by step); keeps the Mac plugged in and the iPad on home Wi-Fi in the evening; confirms one automatic reinstall happens.
- **Done when:** one unattended reinstall succeeds and a forced failure shows the fallback notification.

### M1.9 Phase 1 hardening and gate start

- Crash-free check on all three devices, sync log export ("Send debug log" writes a file Julie can attach), a nightly-style backup: the app never deletes Drive files, it only tombstones, and Drive's revision history is the safety net.
- **Decided:** the Phase 1 gate runs on **debug builds** on the phone, using the existing Android debug OAuth client. A release APK (release keystore + second Android OAuth client with its SHA-1) is deferred to Phase 2 or later.
- **Gate (2 weeks):** daily use on all three devices. A small "sync audit" screen counts items per day on each device so mismatches are visible. Any lost edit stops the gate, gets a regression test, and restarts the 2 weeks.

---

## 4. Phase 2 · Habit loop

**Gate:** showed up 5 of 7 days for 2 straight weeks.

| Milestone | Build | Key tests |
| --- | --- | --- |
| **M2.1 Showed-up and streaks** | "Showed up" = one journal line, one habit check or one voice clip. Never-miss-twice streak: one miss shown but not breaking; two in a row breaks; 2 free skip days per month, applied **automatically**: when a second missed day in a row would break the streak, a skip day covers it if any are left that month, and the day shows a small "skip" mark. No "skip today" button needed. | Streak calculator table tests over month boundaries, auto-applied skips (none left, two months in a row, a skip landing on the 1st), time zones/travel |
| **M2.2 Reminders** | Morning plan and evening reflection at Julie's times; each suppressed if already done that day; Sunday reminder deep-links to weekly setup. Local notifications on all three. | Scheduling and suppression logic; deep-link routing |
| **M2.3 Weekly review** | Auto stats (habit %, to-dos done, prompts done, journal days) + the four questions; saved to `weeks/`. | Stats against fixture weeks |
| **M2.4 Mood polish** | Mood colour on the week strip; mood history list (year-in-pixels waits for Phase 5). | — |
| **M2.5 Gentle re-entry** | After 3+ days away, a "welcome back" screen with no backlog. | Trigger logic |
| **M2.6 Quick capture** | Mac menu bar item + global hotkey (voice note or to-do, without opening the main window); Android home-screen widget (today's habits, tap to check) and quick-settings tile to start recording. iPad widget if cheap, else Phase 5. | Widget data provider; hotkey conflicts |

---

## 5. Phase 3 · Creative layer

**Gate:** 4 prompts done a week for 2 straight weeks.

| Milestone | Build | Key tests |
| --- | --- | --- |
| **M3.1 Prompt deck** | `prompts.json` seeded with ~30 prompts × 7 themes (**decided:** Claude drafts all ~210, Julie edits; the draft can be written early, during the Phase 2 gate, so review isn't rushed); weekday themes; 90-day no-repeat; one re-roll a day; add/edit/retire in settings. | Selection algorithm: no repeats in 90 days, deck exhaustion, re-roll limit |
| **M3.2 Coral prompt card + writing tools** | Card on Today; writing tool with optional timer; six-word and no-letter-E validators as gentle hints. | Validators |
| **M3.3 Sketch canvas** | Pen/eraser/colours, undo, Apple Pencil pressure on iPad, export PNG to `media/sketches/`. | Stroke serialization round-trip |
| **M3.4 Photo prompts** | Camera or picker, downscale to ~2048 px, `media/photos/`. | — |
| **M3.5 Code pad** | Small, safe drawing language (e.g. `line`, `circle`, `repeat`, variables) interpreted in Dart, live preview; no arbitrary code execution. | Interpreter tests incl. infinite-loop guard |
| **M3.6 Gallery** | Grid of finished pieces, filter by theme and month, "this time last year". Prompt completion can count as a weekly habit. | Filtering, lazy thumbnail loading |

---

## 6. Phase 4 · Voice quality

**Gate:** final-pass WER under 5% on 10 reference clips.

| Milestone | Build |
| --- | --- |
| **M4.1 Test bench first** | Record 10 reference clips, type the true text, compute WER per engine/model. Built first so every later change is measured. |
| **M4.2 VAD + readable output** | Silero VAD trims silence before Whisper; paragraphs at long pauses; filler removal with a "keep fillers" setting. |
| **M4.3 Personal vocabulary** | Vocabulary list → Whisper initial prompt; when Julie corrects a word, offer to add it. |
| **M4.4 Live preview** | Mac: Apple SpeechAnalyzer (macOS 26+), fallback small Whisper model; phone/iPad: built-in recognizers streaming partial text. |
| **M4.5 Upgrade pass** | Mac watches for phone/iPad clips with `transcriptSource != whisper`, re-transcribes, replaces the draft unless `editedByUser`. |
| **M4.6 Brain-dump and evening reflection** | Brain-dump: sentences → suggested to-dos to confirm/discard. Evening reflection: 2–3 spoken questions → the day's journal entry with audio linked. |

Tests: WER calculator unit tests; upgrade pass never touches edited transcripts; sentence splitter fixtures.

---

## 7. Phase 5 · Long view

**Gate:** the spec's 8-week success metrics, then plan what's next.

| Milestone | Build |
| --- | --- |
| **M5.1 Yearly goals** | Up to 5 goals with "why" and quarterly milestones in `goals.json`; replaces the M1.5 free-text links with real goal links (migration). |
| **M5.2 Goal progress** | Goal page shows linked habits' completion and priorities done. |
| **M5.3 Monthly page** | Calendar grid with to-do counts and mood colour, 3 focus areas, 5-question reflection. |
| **M5.4 Calendar of to-dos** | Month and week views; drag a to-do to another day. |
| **M5.5 Year-in-pixels** | Mood map for the year. |
| **M5.6 Search and On this day** | FTS5 search across journal and creative pieces; "a month ago / a year ago" card. |
| **M5.7 Metrics screen** | The four success metrics computed from the data, so the gate is measured, not guessed. |

---

## 8. Cross-cutting practices

**Testing.** `./scripts/test.sh` runs `flutter analyze` + unit + widget tests; it must pass before every commit. Sync and merge code aims for near-full branch coverage; UI code gets widget tests for each interaction listed in the spec. Device-only behaviour (microphone, notifications, widgets) gets a short manual checklist per milestone in the PR description.

**Reviews.** One milestone = one branch and one set of commits Julie can read in order. Claude includes a short "what to try on each device" list with every milestone.

**Accessibility.** 44 px tap targets, 4.5:1 contrast (tested), full keyboard navigation on Mac, Dynamic Type / font scaling, reduce-motion respected by every animation.

**Privacy.** Only Google APIs and the one-time model download leave the device. No analytics, no crash reporting service; logs stay local unless Julie exports them.

**Backups.** The app never hard-deletes in Drive. Drive keeps revisions for 30 days; an optional "export everything as a zip" lands in Phase 2 settings.

---

## 9. Risks and mitigations (build-level)

| Risk | Where it bites | Mitigation in this plan |
| --- | --- | --- |
| Sync loses an edit | M1.6 | HLC, per-item merge, tombstones, property-based convergence tests, fault injection, sync audit screen during the gate |
| `drive.file` files not visible across clients | M1.1 | SPIKE S1 before any sync code |
| Mac sandbox blocks loopback sign-in or whisper | M1.1, M1.7 | SPIKES S2, S4; disabling the sandbox is acceptable for a personal app |
| Phone/iPad can't record and recognize simultaneously | M1.7 | SPIKE S3; audio-only + Mac transcript fallback |
| iPad reinstall fails silently | M1.8, ongoing | Countdown banner + fallback notification + log file |
| Android kills background sync | M1.6 | Sync on open/resume is the primary path; WorkManager is a bonus |
| Model download is large (~1.6 GB) | M1.7 | One-time, Mac only, resumable, with progress |
| Format changes break older installs | Phases 2–5 | `version` field, unknown fields preserved, migrations tested |

---

## 10. Decisions on the open questions (Dec 3, 2026)

1. **Skip days:** applied automatically when a second missed day in a row would break the streak (M2.1).
2. **Phone builds:** stay on debug builds through the Phase 1 gate; release APK later (M1.9).
3. **Mac wake:** OK to schedule a daily 19:25 wake for the iPad reinstall job (M1.8).
4. **Prompt deck:** Claude drafts all ~210 prompts; Julie edits (M3.1).

---

## 11. Immediately next

1. Claude: **M1.0 skeleton app**, then M1.1 with spikes S1 and S2.
