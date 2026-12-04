# S2 · macOS loopback sign-in from the sandboxed app

Dec 3, 2026 · M1.1 · **Result: works. Keep the App Sandbox on.**

**Question.** Does `googleapis_auth`'s loopback OAuth flow work from a sandboxed Flutter Mac app, and can the refresh token be kept so later launches sign in silently?

**Finding.** Yes, with two entitlements and one storage choice:

- `com.apple.security.network.client` (calls to Google) and `com.apple.security.network.server` (the one-off `127.0.0.1` listener the browser redirects to) in both `DebugProfile.entitlements` and `Release.entitlements`. The sandbox stays on.
- The refresh token goes in the **legacy login keychain** (`MacOsOptions(usesDataProtectionKeychain: false)`). The data-protection keychain needs `keychain-access-groups`, which with a free Apple account pulls in a provisioning profile tied to this one Mac. Not worth it for a personal app.
- The Mac app is now signed with the Personal Team's Apple Development certificate (`macos/Runner/Configs/AppInfo.xcconfig`) instead of ad hoc. An ad-hoc signature changes every build, so the keychain would ask for permission after every rebuild. With a stable team signature it doesn't.
- Only the `drive.file` scope is requested. The account email shown in the app comes from Drive's `about.get`, which needs no extra scope.

**Checked by hand.** Signed in through the browser (the "unverified app" screen appears once), the app showed the account, then after quitting and reopening it went straight to Today, signed in, with no browser and no keychain prompt. The Drive contract suite (8 tests) passed against real Drive using the saved sign-in (`./scripts/test.sh --drive`, 35 s).

**Noted along the way.**
- Drive's change log trails a write by a few seconds; the contract test retries for up to 10 s. The sync engine (M1.6) should expect this and not treat "not in changes yet" as an error.
- A launched Mac app can open on another desktop Space; it is running, just not on the current Space.

**Fallbacks not needed:** a non-sandboxed helper or turning the sandbox off.
