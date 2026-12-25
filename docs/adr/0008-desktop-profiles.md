# Native desktop profiles

For Codex, Add account starts the bundled app-server in a fresh CODEX_HOME. Contextcrew opens only the provider login URL in the default browser. The app-server owns the callback. Require the matching successful login ID and a readable email from a fresh process before saving the profile. Confirm that cancelling or timing out never creates a card and that the previous window stays open. Run `.build/DesktopTests --login-smoke` to validate URL generation with a disposable signed-out profile without opening the browser.

For Claude, browser callbacks can reach an older running instance. Add account closes recognized Claude processes and waits for exit before launching the new profile. Unrecognized windows block sign-in. Require the pending instance to be the only running Claude process and verify its data folder, account and organization. On cancellation, timeout or duplicate identity, close the pending instance and reopen the previous account if no other instance is running. Verify the email and workspace in the destination before starting work.

Profiles live in `~/Library/Application Support/Contextcrew/Profiles`. Versions before 0.1.3 used another folder. [Storage.swift](../../Storage.swift) moves it in one step at launch, unless a program has files open there or the new folder already exists, and corrects the full paths in each `config.toml`. If the move fails, the app keeps using the earlier folder.

Claude uses a separate configuration directory and DesktopData directory for each additional account. Contextcrew matches the running app to its data folder. Browser callbacks and Keychain entries may still be shared.

## Claude Code workspace continuity

Each Claude sign-in retains its own DesktopData and configuration. After verifying the account and organization, close managed Claude instances, link only the additional profile’s projects directory to the normal Claude Code projects directory, and start the target in the foreground. Reject conflicting project directories. Never move login data, scheduled tasks or account permissions. Claude Chat and cloud Projects are account-bound.

Before launch, add missing local session references under the target account and organization. Use an allowlist of session IDs, local paths, timestamps, display fields and model. Require a matching local transcript. Existing records stay untouched, so titles, archived state and removals can diverge. The sidebar format is undocumented. Check the same local conversation in both accounts after Desktop updates. A signed-in test must verify that the transcript resumes and a follow-up is visible on the return switch.

Run `.build/DesktopTests --claude-preview` for a disposable index built from local session metadata. Live mode uses temporary projects and signed-out profiles.

## Codex workspace continuity

Following the [switcher study](../codex-account-switcher-study.md), use a single native Desktop workspace. Never override CODEX_HOME or the Electron data path on normal Codex launches. Saved profile homes are for sign-in, verification and usage. Keep legacy session links and private files untouched. Do not reconcile sidebar databases.

The first card represents the standard login. Suppress duplicate saved logins by email and workspace ID. Wait for usage reads before switching. Check the target before quitting, recheck the outgoing account after exit, then save its file and register its profile before changing the active login. Check the installed identity through a fresh Codex app-server process. On failure restore the previous file only if no intervening change is observed. A successful account change survives launch failure. CLI clients using the same login follow the change.

Use `.build/DesktopTests --verify-accounts` to check identities with token refresh disabled. The test compares login files before and after without printing their contents.

Recheck the installed build after updates. With two signed-in accounts, compare actual sidebar project names and open a known local conversation after A → B → A. A successful project/list response alone does not establish sidebar visibility.

## Regression checks

Run sh build-macos.sh, then

    swiftc -D TESTING -module-cache-path .build/modules Contextcrew.swift Storage.swift Desktop.swift Usage.swift ClaudeSync.swift ClaudeCodeUsage.swift Accounts.swift Sessions.swift SessionsView.swift SessionActivity.swift CompressedSessions.swift Tasks.swift DesktopTests.swift StorageTests.swift ActivityTests.swift TaskTests.swift CompressedTests.swift -o .build/DesktopTests
    .build/DesktopTests
    .build/DesktopTests --live

Live mode restarts one disposable Codex home using test account markers (A → B → B → A) and switches disposable Claude profiles sharing one local projects folder (A → B → A). Leave them signed out. For Codex it checks that the previous profile exits on a switch and that selecting the same profile reuses its process. It requests clean exit only for test instances and checks that preexisting processes survive. On failure inspect the printed directory and close any remaining test windows. Signed-in acceptance remains manual. Verify two different accounts per provider after switching back and again after restarting.

The gear opens settings inside the popover. Codex reads account and rate-limit data using the app server bundled with ChatGPT Desktop. Claude reads each profile’s latest local usage sample for its active organization, and runs Claude Code’s `/usage` for the account it is signed in to. Click Refresh while another application is in front and verify that Contextcrew leaves the foreground app and window alone. Check differing readings across profiles and the timestamp on each result. Verify that Open and sync, which requires Accessibility, reads Usage and returns to the previous Claude view. A new login may open the account menu for identity only. Compare both usage windows and local reset times with Claude. Confirm email wrapping with masking off, then check masking in the dashboard and Settings.

Check both Claude Chat and Code. The profile popup is next to the downloads link in Chat and next to the usage popup in Code. Chromium also exposes [popup attributes on macOS](https://github.com/chromium/chromium/blob/main/ui/accessibility/platform/ax_platform_node_cocoa.mm). Confirm the account menu contains an email and Settings before navigating. If the popup cannot be found, the native Settings fallback requires an email previously saved for the same account and organization. A fallback result verifies usage only.

Pressing Refresh on the Claude tab reads local snapshots for all accounts, and a new reading from Claude Code, without interacting with Claude windows. Scheduled checks can also read details already visible in a matching Claude instance. Open and sync verifies the process folder, account and organization before saving a result. Newer local history can update percentages. A session that starts with the first message has no scheduled reset yet. Usage snapshots can lag behind provider updates. The dashed track indicates missing data.
