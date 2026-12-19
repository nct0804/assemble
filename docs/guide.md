# Assemble user and developer guide

## Add and switch accounts

1. Click the **Assemble icon** in the menu bar and select **Codex** or **Claude**. Click anywhere on an account card to open it. **Active** marks the most recently focused running instance for each provider, or its only running instance, when its data folder uniquely matches a listed account.
2. **Add Codex account** opens the default browser. Choose the intended ChatGPT account. Assemble waits up to five minutes for the matching callback, verifies the saved email with a new app-server process and adds the card. Selecting another Codex account requests a clean quit and waits for Codex to exit before launching the destination. Finish active work first.

   Codex opens its normal local workspace on every switch. Assemble saves the outgoing file-based ChatGPT login in a private profile and atomically replaces `~/.codex/auth.json`. This also changes the default CLI login. Avoid running two account switchers at once. Assemble checks the new account and restores the previous login if verification fails and the file has not changed elsewhere. A failed relaunch leaves the verified account selected.

   All accounts use the same local projects and chats, including edits and deletions. Cloud-only content remains subject to account access. Older private profile files are left in place and are not imported.
3. **Add Claude account** asks before quitting Claude. Finish active work, then choose **Continue in Claude**. Assemble waits for the current process to exit and opens one sign-in window. Sign in there and complete the browser prompt. Avoid reopening Claude from the Dock during sign-in. Assemble checks the new account and organization before saving the card. Cancelling or timing out closes the verified sign-in window and attempts to reopen the previous account.

   **Claude Code** shares the local `~/.claude/projects` directory, including transcripts and project memory. Only add accounts you trust with this data. Changes and deletions there affect all linked accounts. Assemble adds missing local session entries before launch. This depends on Claude Desktop’s file format. Existing entries and private project directories are never overwritten. Claude Chat, cloud Projects, account permissions and the standalone CLI login remain separate. Removing a card leaves the local link in place.

**Codex** checks email and workspace ID against the local login. **Claude** uses separate Desktop folders. Browser callbacks and Keychain entries may be shared. Check Chat and Code separately, especially after client updates.

## Continuing local sessions

Open **Sessions** to see local Codex and Claude Code conversations from the default, configured and saved profile stores. Assemble scans when the tab opens and refreshes it while visible. Shared stores appear once. The list excludes Codex Guardian reviews and subagent runs, plus Claude Code subprocess sessions. Sessions with the same workspace path appear under the same project, and each conversation keeps its own session ID.

Codex compresses conversations it has not used for a while. Assemble asks the Codex server bundled with Codex Desktop to read them on this Mac, so they stay in the list and can be continued like any other session. Without Codex Desktop, those older sessions are not listed.

Assemble works with local sessions only. ChatGPT and Claude Chat conversations are stored by each service under the signed-in account, so they do not appear in **Sessions**.

**Continue** opens the exact conversation in Codex Desktop for sessions in the shared Codex store when Desktop is installed. For Claude Code, Assemble focuses a window already displaying the conversation or opens a matching session from the Claude Desktop account’s local history. Sessions without a verified Desktop match open in Terminal in the recorded workspace with the CLI’s sign-in. Terminal also handles other Codex stores. Cloud-only sessions and Claude Chat conversations are outside local discovery.

Sessions started without choosing a folder are listed together under **No project**.

Expand a project in **Sessions**, then click **Open in Codex** or **Open in Claude** beside a conversation. Assemble reads the local transcript, preloads recent conversation text in the original workspace, and keeps the source app running. Send the prepared prompt in the destination app. Claude Desktop also asks you to confirm the workspace. Finish or stop any other session still editing the same workspace before sending. A deleted workspace is marked unavailable in Sessions.

If the agent is in the middle of a turn, **Continue** and **Open in Codex / Claude** wait for that turn to end and then open automatically. The row shows where the session will open, and **Cancel** stops waiting. Quitting Assemble also cancels the wait. If Assemble can no longer confirm that the turn ended, it opens nothing and tells you. When activity can’t be determined at the start, it continues right away.

Sessions connected by a handoff belong to the same task and show a link icon with the other agent. The prepared prompt ends with a reference line that lets Assemble recognize the new session, so keep that line when you edit the prompt.

An account switch that needs to restart Codex or Claude asks first. Cancel if you need to finish or stop active work in that app.

Under **Settings → Memory and privacy**, turn off local discovery or hide conversation titles and previews. Assemble keeps the index in memory while Sessions is open. Links between sessions of one task are saved in `~/Library/Application Support/Switchin/tasks.json` as IDs, dates and the project path, without titles or messages. It leaves transcripts and provider-managed memory at their existing locations.

## Reading usage

- **Codex** queries the app server bundled with the desktop client for account and rate-limit data.
- **Claude** uses local usage history and cached readings. Startup, scheduled checks, account switches and **Refresh** can read visible information but never open menus or Settings. After a new sign-in, Assemble may briefly open the account menu to read the email. Only **Open and sync** can navigate to Claude’s Usage settings. While Assemble runs, a separate monitor checks each profile’s local file metadata about every 30 seconds, even with the popover closed and reminders off. It reads changes without Accessibility, network requests or launching Claude. Data only updates when Claude writes new samples.
- **Reset times** use verified readings when available. “Est.” marks a projection from a zero-to-positive transition in closely spaced samples or a weekly drop after a verified reset. Estimates never trigger reminders or clear usage. If evidence is insufficient, the reset time stays unavailable.
- **Claude Free** shows the last observed chat input status or a recognized English message-limit notice, with the time checked. An enabled input does not guarantee that Claude will accept the next message. The Free card is excluded from percentage averages. Assemble reads the email from the account menu and uses the sidebar display name if it is unavailable.
- Refresh targets the active Claude account, then the selected account, then the first listed account. Other cards use local snapshots. To retry a specific account, choose **Settings → Claude accounts → your email → Open and sync**. Email and usage are saved separately on this Mac for each profile, account and organization. If the account button is unavailable, Assemble can try Claude’s own Settings menu and will indicate when it reused a saved email.
- A dashed bar means the reading is missing or expired. Refreshing can still return a cached sample. In **Settings**, switch between used and remaining percentages, hide local reset times, mask emails or change the refresh interval.
- The Codex and Claude tabs show average remaining percentages for the five-hour and weekly windows. Each account with a current reading counts equally in that window. A dash means no current reading is available.
- Turn on **Settings → Remind me when usage is low** and allow macOS notifications. While Assemble runs, it checks both providers every five minutes, including when the popover is closed. Each provider and window alerts once at 20% remaining or below and re-arms when the average rises above 20%. Background checks use Claude’s local readings.

## Local data

Cancel stops waiting and does not add a card. Pending or cancelled sign-in folders can remain on disk. Additional profiles live under `~/Library/Application Support/Switchin/Profiles/`. Masking only changes the display.

**Remove from Assemble** drops the profile from the list and clears its cached Claude readings. It leaves windows, files and sign-ins intact. Sign out in the client first if needed.

## Update and uninstall

### Update a source installation

1. Finish active work and quit Assemble from **Settings**. If your running build is named Switchin’, quit it there first.
2. In your existing checkout, run the commands below. If Git reports local changes or a branch conflict, preserve your work and resolve it before rebuilding.
3. If prompted after rebuilding, approve the new build under **System Settings → Privacy & Security → Accessibility** for Claude sync.

```sh
git pull --ff-only
sh build-macos.sh
open .build/Assemble.app
```

If you are updating from Switchin’, open `.build/Assemble.app` after rebuilding. Assemble uses the existing profiles, task links and preferences. For a first installation, follow [Install on macOS](../README.md#install-on-macos).

### Remove the app and keep your profiles

1. In Assemble, choose **Settings → Quit Assemble**. If it is unresponsive, quit it from Activity Monitor.
2. In Finder, move `.build/Assemble.app` inside your checkout to Trash. If you kept an older `.build/Switchin.app` or copied either build to Applications, remove those bundles too. If you no longer want the source or build output, move the checkout to Trash after saving any local changes.
3. In **System Settings → Privacy & Security → Accessibility**, remove the Assemble entry if you granted access. In **System Settings → Notifications**, turn off Assemble notifications if you enabled them.

Saved profiles, task links and preferences stay on your Mac for a future reinstall.

### Optional full cleanup

Quit Assemble and any Desktop windows opened under a Assemble profile first. Save anything you want to keep. This step removes saved profile sign-ins, app-managed data and task links.

- In Finder, choose **Go → Go to Folder**, open `~/Library/Application Support/`, and move only the **Switchin** folder to Trash. This is the data folder used by Assemble.
- In Terminal, clear the app’s settings with `defaults delete local.switchin.prototype`. If macOS says the domain does not exist, there are no settings to clear for that identifier.
- Keep provider files such as `~/.codex` and `~/.claude/projects`. Claude profiles can link to the shared projects folder. Remove the Switchin folder itself without following a profile’s projects link.
- Codex retains the last selected login in its default configuration. To change it, sign in with the intended account directly in Codex.

Apple’s Command Line Tools, Git, Codex and Claude are separate installs. Keep them if you use them elsewhere.

## Development

The build uses `ASSEMBLE_SIGN_IDENTITY` when set, with `SWITCHIN_SIGN_IDENTITY` supported for existing setups. It also picks the Apple Development identity automatically when exactly one is available. Otherwise a fresh local build uses ad hoc signing, which may require Accessibility approval again on each rebuild. Use the same identity across builds. If switching from ad hoc signing, use **Show app** to locate the running build and replace the old Switchin entry in **System Settings → Privacy & Security → Accessibility**. Assemble checks silently for approval for five minutes after a blocked Claude sync. Use **Open and sync** to retry a full sync later.

After building, run the offline checks for usage and reset times, profile isolation, session discovery and resume routing, compressed Codex transcripts, turn detection and task linking. Live signed-in switching and handoff acceptance require manual checks with the desktop clients.

```sh
swiftc -D TESTING -module-cache-path .build/modules \
  Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift \
  Sessions.swift SessionsView.swift SessionActivity.swift CompressedSessions.swift Tasks.swift \
  DesktopTests.swift ActivityTests.swift TaskTests.swift CompressedTests.swift \
  -o .build/DesktopTests
.build/DesktopTests
```

See [desktop profile verification](adr/0008-desktop-profiles.md) for the optional live test and [glossary](../GLOSSARY.md) for project terminology.
