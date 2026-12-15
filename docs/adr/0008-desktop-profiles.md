# Native desktop profiles

Click Switchin’ in the menu bar, choose Codex or Claude, and use Add account to open an isolated Desktop instance. Wait for folder verification. Use the provider's own login. Check the email and workspace inside the destination. Repeat with a second profile. Click Open on an account card to switch.

Each UUID below ~/Library/Application Support/Switchin/Profiles keeps its original configuration root (CODEX_HOME or CLAUDE_CONFIG_DIR). Its DesktopData child is passed as --user-data-dir and CODEX_ELECTRON_USER_DATA_PATH or CLAUDE_USER_DATA_DIR. These desktop variables depend on the installed builds. Recheck on upgrades. NSWorkspace launches a separate instance. To reuse a process Switchin’ matches the bundle and an open path under the exact physical directory using lsof. No token import, third-party switcher, global profile replacement or task forwarding is involved.

A folder match cannot prove account identity. Browser callbacks, Keychain entries and provider workspace selection may be shared or routed differently. Confirm Chat and Code separately. No automatic handoff. If a folder cannot be verified, do not enter credentials there. Removing a label leaves data and windows intact. Sign out from both interfaces before removal if needed. Parallel instances consume extra memory.

## Regression checks

Run sh build-macos.sh, then

    swiftc -D TESTING -module-cache-path .build/modules Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift DesktopTests.swift -o .build/DesktopTests
    .build/DesktopTests
    .build/DesktopTests --live

Live mode opens disposable A → B → A profiles in both apps. Leave them signed out. It requests clean exit only for matched test instances and checks that preexisting processes survive. On failure inspect the printed directory and close any remaining test windows. On 2026-12-15 this passed on arm64 with ChatGPT 26.1209.41427 and Claude 19.9903.1. Signed-in acceptance remains manual. Verify two different accounts per provider after switching back and again after restarting.

The gear opens settings inside the popover. Codex reads account and rate-limit data using the app server bundled with ChatGPT Desktop. Claude reads the last local usage sample for its active organization. For a signed-in Claude profile, select Sync and allow macOS Accessibility access for Switchin’ if prompted. Start sync again after granting access. Open the account menu, pause for two seconds, then open Settings → Usage and leave it visible for a few seconds. Switchin’ checks the foreground Claude instance for up to 90 seconds. It reads English labels and saves the observed email, usage, sample time and available reset times in local preferences keyed by profile, account and organization. A different account or organization needs a fresh sync. Newer local history can update percentages. Open Sync again to collect a new reset time after a window expires. A session that starts with the first message has no scheduled reset yet. Usage snapshots can lag behind provider updates. The dashed track indicates missing data.
