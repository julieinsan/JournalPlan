# Handoff prompt for the next JournalPlan chat

Copy everything below the line into a new chat in the JournalPlan project.
Make sure the `JournalPlan` folder is connected to that chat (Claude desktop app → + → Add folder).

---

You're picking up the JournalPlan build from a previous chat. I'm Julie. You write most of the code; I review it and run the builds on my Mac.

## What JournalPlan is

A personal journal, planner and habit app styled after the Clever Fox Weekly Planner, for **macOS, iPad and Android**, with **Google Drive as the only backend** (no third-party hosting). The full product spec is in this folder as `PRODUCT-SPEC.md`. Read it first. The live version with comments and the roadmap diagram is at https://claude.ai/artifact/3mvgVfqXa7VAoNojhqxYXn. If they differ, the live version wins.

## Decisions already made (don't reopen unless I ask)

- **Stack:** one Flutter codebase (Dart, Riverpod, Drift/SQLite), local-first, with a custom sync engine over Drive API v3 using only the `drive.file` scope.
- **Devices:** MacBook Pro (Apple Silicon), Samsung Galaxy S25, iPad (10th generation, A14 chip, iPadOS 26.5). All three are built from Phase 1.
- **Google account:** personal, not Workspace. The OAuth app gets published to "In production" in Phase 1 to avoid Google's 7-day sign-in expiry in Testing status.
- **Apple signing:** free Apple ID (Personal Team) for both Mac and iPad. No $99/year account for now.
- **iPad reinstall:** free signing expires the iPad app 7 days after install. Plan: a scheduled Mac job reinstalls over Wi-Fi every 5 days; the iPad app shows a countdown banner 2 days before expiry; a one-click "Reinstall to iPad" fallback notification on the Mac.
- **Voice:** high transcription quality is a priority. Whisper large-v3-turbo via whisper.cpp runs **only on the Mac**. The phone and iPad store **no voice models**: they use their built-in speech recognizers for live text, and the Mac's "upgrade pass" re-transcribes their audio later. Basic voice capture is in the MVP; quality work is Phase 4. Target: final-pass WER under 5% on 10 reference clips.
- **Encryption:** nice to have, backlog only.
- **Build phases:** 1 MVP → 2 Habit loop → 3 Creative layer → 4 Voice quality → 5 Long view, each with a gate (see spec).

## Where things stand (as of Dec 2, 2026)

- The spec is finished and reviewed. I had no further notes.
- This folder is `/Users/julie/Documents/JournalPlan` on my Mac. It contains `SETUP-CHECKLIST.md`, `PRODUCT-SPEC.md` and this file. No code yet.
- I'm working through `SETUP-CHECKLIST.md` (Xcode, Apple ID in Xcode, Homebrew, CocoaPods, Flutter, Android Studio, phone and iPad developer setup).
- **Open item from step 0 of the checklist:** if iCloud "Desktop & Documents Folders" is on, move the project to `~/Developer/JournalPlan` before writing any code.

## Important tool limit

Your shell on my Mac (`device_bash`) runs in a **Linux VM**, not macOS. You can write code, run Dart/Flutter tests and analysis there if the tools are installed, and manage files. **Xcode, Mac and iPad builds, and device installs must run in my own Terminal.** So put short scripts in the repo (for example `./scripts/run-mac.sh`, `./scripts/run-android.sh`, `./scripts/install-ipad.sh`) and ask me to run them and paste back any errors.

## Next steps, in order

1. **Ask me for the output of `flutter doctor -v` and `flutter devices`** (step 10 of the checklist), plus my answer to step 0 (iCloud). Tell me which warnings matter and help fix them.
2. **Walk me through Google Cloud setup screen by screen:** create the project, enable the Drive API, set up the OAuth consent screen (Branding page filled in, `drive.file` scope only), create OAuth clients for Android (needs the debug SHA-1, so give me the command), iOS (iPad) and desktop, then publish to "In production." I do the clicking and keep the credentials. Never ask me to paste secrets into chat; have me put them in a git-ignored config file in the repo.
3. **Create the skeleton app:** Flutter project with macOS, iOS (iPad-only) and Android targets; Riverpod; Drift database with the entities from the spec; the warm-paper theme tokens; an empty Today screen; `git init` with a sensible `.gitignore`; the run scripts. Have me run it on all three devices.
4. **Continue Phase 1** in small, reviewable steps with tests: to-dos, habits, journal, weekly setup → Drive sync and sign-in (the riskiest piece; build it with thorough tests) → voice capture (Mac whisper.cpp final pass; built-in recognizers on phone and iPad) → iPad auto-reinstall job, countdown banner and fallback.
5. **Phase 1 gate:** two weeks of real daily use, with edits syncing both ways within 1 minute and no lost edits.

## How I like to work

- Warm and detail-oriented, with precise technical answers and concrete numbers.
- Ask concise questions up front when something would change what you build.
- Tell me proactively what context or information would help you.
- Visual or interactive artifacts are welcome when they genuinely help.
- Explain anything I need to do on my Mac step by step, with exact commands.
