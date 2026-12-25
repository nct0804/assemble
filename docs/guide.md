# Contextcrew user and developer guide

Contextcrew was called Assemble until version 0.1.1. Your saved accounts and linked sessions carry over, because they are stored in the same place.

## Add and switch accounts

1. Click the **Contextcrew** menu bar icon, then select **Codex** or **Claude**. If the notch or a crowded menu bar hides the icon, press **Control–Shift–Command–A** or reopen `Contextcrew.app` in Finder to show the same popover. To keep the icon within reach, hold **Command** and drag it toward the clock. If the icon is completely hidden, move a visible item left first to free a slot. **Active** marks the most recently focused running instance for each provider, or its only running instance, when its data folder uniquely matches a listed account.
2. **Add Codex account** opens the default browser. Choose the intended ChatGPT account. Contextcrew waits up to five minutes for the matching callback, verifies the saved email with a new app-server process and adds the card. Selecting another Codex account requests a clean quit and waits for Codex to exit before launching the destination. Finish active work first.

   Codex opens its normal local workspace on every switch. Contextcrew saves the outgoing file-based ChatGPT login in a private profile and atomically replaces `~/.codex/auth.json`. This also changes the default CLI login. Avoid running two account switchers at once. Contextcrew checks the new account and restores the previous login if verification fails and the file has not changed elsewhere. A failed relaunch leaves the verified account selected.

   All accounts use the same local projects and chats, including edits and deletions. Cloud-only content remains subject to account access. Older private profile files are left in place and are not imported.
3. **Add Claude account** asks before quitting Claude. Finish active work, then choose **Continue in Claude**. Contextcrew waits for the current process to exit and opens one sign-in window. Sign in there and complete the browser prompt. Avoid reopening Claude from the Dock during sign-in. Contextcrew checks the new account and organization before saving the card. Cancelling or timing out closes the verified sign-in window and attempts to reopen the previous account.

   **Claude Code** shares the local `~/.claude/projects` directory, including transcripts and project memory. Only add accounts you trust with this data. Changes and deletions there affect all linked accounts. Contextcrew adds missing local session entries before launch. This depends on Claude Desktop’s file format. Existing entries and private project directories are never overwritten. Claude Chat, cloud Projects, account permissions and the standalone CLI login remain separate. Removing a card leaves the local link in place.

**Codex** checks email and workspace ID against the local login. **Claude** uses separate Desktop folders. Browser callbacks and Keychain entries may be shared. Check Chat and Code separately, especially after client updates.

## Continuing local sessions

Open **Sessions** to see local Codex and Claude Code conversations from the default, configured and saved profile stores. Contextcrew scans when the tab opens and refreshes it every 30 seconds while visible. Shared stores appear once. The list excludes Codex Guardian reviews and subagent runs, plus Claude Code subprocess sessions. Sessions with the same workspace path appear under the same project, and each conversation keeps its own session ID.

Codex compresses conversations it has not used for a while. Contextcrew asks the Codex server bundled with Codex Desktop to read them on this Mac, so they stay in the list and can be continued like any other session. Without Codex Desktop, those older sessions are not listed.

Contextcrew works with local sessions only. ChatGPT and Claude Chat conversations are stored by each service under the signed-in account, so they do not appear in **Sessions**.

**Continue** opens the exact conversation in Codex Desktop for sessions in the shared Codex store when Desktop is installed. For Claude Code, Contextcrew focuses a window already displaying the conversation or opens a matching session from the Claude Desktop account’s local history. Sessions without a verified Desktop match open in Terminal in the recorded workspace with the CLI’s sign-in. Terminal also handles other Codex stores. Cloud-only sessions and Claude Chat conversations are outside local discovery.

Sessions started without choosing a folder are listed together under **No project**.

Expand a project in **Sessions**, then click **Open in Codex** or **Open in Claude** beside a conversation. Contextcrew reads the local transcript and keeps the source app running. **Open in Codex** brings excerpts of a Claude conversation into Codex Desktop as earlier turns of a new conversation, named after the original with “(from Claude)”, and opens it there: type your next request. If Codex can’t import it, Contextcrew prepares a prompt instead. **Open in Claude** does the same in the other direction: the Codex conversation opens in Claude Desktop as earlier turns, named with “(from Codex)”. If Claude can’t store it, Contextcrew prepares a prompt for you to send. Claude Desktop may ask you to confirm the workspace. Finish or stop any other session still editing the same workspace before you go on. A deleted workspace is marked unavailable in Sessions.

If the agent is in the middle of a turn, **Continue** and **Open in Codex / Claude** wait for that turn to end and then open automatically. The row shows where the session will open, and **Cancel** stops waiting. Quitting Contextcrew also cancels the wait. If Contextcrew can no longer confirm that the turn ended, it opens nothing and tells you. When activity can’t be determined at the start, it continues right away.

Sessions connected by a handoff belong to the same task and show a link icon with how many sessions the task has. Click it to list them below the row in handoff order: number 1 is the original, each following number is the next session, and the highlighted line is the session you clicked. The time shows when each one started, as a date after seven days. A branch icon names the Git worktree a session runs in; sessions in the project’s main folder have none. The prepared prompt, and the first message of an imported conversation, end with a reference line that lets Contextcrew recognize the new session, so keep that line when you edit the prompt.

An account switch that needs to restart Codex or Claude asks first. Cancel if you need to finish or stop active work in that app.

Under **Settings → Memory and privacy**, turn off local discovery or hide conversation titles and previews. Contextcrew keeps the index in memory only. Links between sessions of one task are saved in `~/Library/Application Support/Switchin/tasks.json` as IDs, dates and the project path, without titles or messages. It leaves transcripts and provider-managed memory at their existing locations.

## Reading usage

- **Codex** queries the app server bundled with the desktop client for account and rate-limit data.
- **Claude** uses local usage history and cached readings. Claude Desktop only adds to its history when it starts or while its own menu is in use, so Contextcrew also asks Claude Code. When Claude Code is signed in to a listed account, Contextcrew runs its `/usage` command as the popover opens, on scheduled checks and on Refresh. The command calls no model and stores no session. Claude Code requests the numbers with its own login, which Contextcrew never reads. Startup, scheduled checks and account switches can read visible information without opening menus or Settings. After a new sign-in, Contextcrew may briefly open the account menu to read the email. While Contextcrew runs, a separate monitor checks each profile’s local file metadata about every 30 seconds, even with the popover closed and reminders off. The monitor itself needs no Accessibility, network requests or launching Claude. The monitor updates usage when Claude writes new samples.
- **Reset times** use verified readings when available. “Est.” marks a projection from a zero-to-positive transition in closely spaced samples or a weekly drop after a verified reset. Estimates never trigger reminders or clear usage. If evidence is insufficient, the reset time stays unavailable.
- **Claude Free** shows the last observed chat input status or a recognized English message-limit notice, with the time checked. An enabled input does not guarantee that Claude will accept the next message. The Free card is excluded from percentage averages. Contextcrew reads the email from the account menu and uses the sidebar display name if it is unavailable.
- **Refresh** on the Claude tab gets a new reading for the account Claude Code is signed in to, and checks local usage for every other saved profile. It works with Claude closed and keeps the last reading’s timestamp if there is nothing newer. To open and sync a specific account manually, choose **Settings → Claude accounts → your email → Open and sync**. Email and usage are saved separately on this Mac for each profile, account and organization.
- A dash and an empty bar mean the reading is missing or expired. Refreshing can still return a cached sample. In **Settings**, hide percentages, switch between remaining and used allowance, hide local reset times, mask emails or change the refresh interval.
- Codex cards also show **Valid until**, the end of the paid period known to the saved sign-in, and **Resets left**, the usage limit resets Codex reports as available. A renewal can take a while to appear. Claude provides neither, so its cards show the last reading. Its plan appears once Claude Desktop or Claude Code has reported it.
- The Codex and Claude tabs show the average allowance for the five-hour (5h) and weekly (7d) windows. A fuller bar means more left, unless you turn off **Show remaining allowance**. Bars turn orange at 30% left and red at 10%. Each account with a current reading counts equally in that window. A dash means no current reading is available.
- Turn on **Settings → Remind me when usage is low** and allow macOS notifications. While Contextcrew runs, it checks both providers every five minutes, including when the popover is closed. Each provider and window alerts once at 20% remaining or below and re-arms when the average rises above 20%. Background checks use the same Claude readings.

## Local data

Cancel stops waiting and does not add a card. Pending or cancelled sign-in folders can remain on disk. Additional profiles live under `~/Library/Application Support/Switchin/Profiles/`. Masking only changes the display.

**Remove from Contextcrew** drops the profile from the list and clears its cached Claude readings. It leaves windows, files and sign-ins intact. Sign out in the client first if needed.

## Update and uninstall

### Update a downloaded app

Quit Contextcrew from **Settings**, then run this line in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/nct0804/contextcrew/main/install.sh | sh
```

If you still have **Assemble**, quit it before you run the line. The installer replaces it with Contextcrew.

To update by hand instead, download the new version from [Releases](https://github.com/nct0804/contextcrew/releases), replace **Contextcrew** in **Applications**, and allow it again under **System Settings → Privacy & Security**. If you still have **Assemble** there, quit it and delete it yourself, because dragging does not replace it.

Either way, macOS may ask for Accessibility access again, because this version is not signed with an Apple Developer ID. If Contextcrew, or its old name Assemble, is already on in the list but **Open and sync** still asks, remove it there and choose **Open and sync** again.

### Update a source installation

1. Finish active work and quit Contextcrew from **Settings**. If your running build is named Assemble or Switchin’, quit it there first.
2. In your existing checkout, run the commands below. If Git reports local changes or a branch conflict, preserve your work and resolve it before rebuilding.
3. If prompted after rebuilding, approve the new build under **System Settings → Privacy & Security → Accessibility** for Claude sync.

```sh
git pull --ff-only
sh build-macos.sh
sh install-macos.sh
open /Applications/Contextcrew.app
```

If you are updating from Assemble or Switchin’, launch the installed Contextcrew app from Applications. Contextcrew uses the existing profiles, task links and preferences. For a first installation, follow [Install](../README.md#install).

### Remove the app and keep your profiles

1. In Contextcrew, choose **Settings → Quit Contextcrew**. If it is unresponsive, quit it from Activity Monitor.
2. In Finder, move Contextcrew from Applications to Trash. You can also remove any development builds in the checkout’s `.build` folder.
3. In **System Settings → Privacy & Security → Accessibility**, remove the Contextcrew entry if you granted access. In **System Settings → Notifications**, turn off Contextcrew notifications if you enabled them.

Saved profiles, task links and preferences stay on your Mac for a future reinstall.

### Optional full cleanup

Quit Contextcrew and any Desktop windows opened under a Contextcrew profile first. Save anything you want to keep. This step removes saved profile sign-ins, app-managed data and task links.

- In Finder, choose **Go → Go to Folder**, open `~/Library/Application Support/`, and move only the **Switchin** folder to Trash. This is the data folder used by Contextcrew.
- In Terminal, clear the app’s settings with `defaults delete local.switchin.prototype`. If macOS says the domain does not exist, there are no settings to clear for that identifier.
- Keep provider files such as `~/.codex` and `~/.claude/projects`. Claude profiles can link to the shared projects folder. Remove the Switchin folder itself without following a profile’s projects link.
- Codex retains the last selected login in its default configuration. To change it, sign in with the intended account directly in Codex.

Apple’s Command Line Tools, Git, Codex and Claude are separate installs. Keep them if you use them elsewhere.

## Development

The build uses `CONTEXTCREW_SIGN_IDENTITY` when set, with `SWITCHIN_SIGN_IDENTITY` supported for existing setups. It also picks the Apple Development identity automatically when exactly one is available. Otherwise a fresh local build uses ad hoc signing, which may require Accessibility approval again on each rebuild. Use the same identity across builds. If switching from ad hoc signing, use **Show app** to locate the running build and replace the old Switchin entry in **System Settings → Privacy & Security → Accessibility**. After a blocked **Open and sync**, Contextcrew shows the macOS prompt, checks for approval for five minutes and then finishes the sync by itself. After that, choose **Open and sync** again.

After building, run the offline checks for usage and reset times, profile isolation, session discovery and resume routing, compressed Codex transcripts, turn detection and task linking. Live signed-in switching and handoff acceptance require manual checks with the desktop clients.

```sh
sh test-macos.sh
```

`sh release-macos.sh` packages a build for download, signed ad hoc. Change the version in `build-macos.sh` first, and attach both `Contextcrew.zip` and `Contextcrew.zip.sha256` to the release, because `install.sh` downloads them by name.

See [desktop profile verification](adr/0008-desktop-profiles.md) for the optional live test and [glossary](../GLOSSARY.md) for project terminology.
