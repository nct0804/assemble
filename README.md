# Switchin’

Open Codex and Claude desktop profiles from the macOS menu bar. Compare five-hour and weekly usage before you switch, then jump back to the window you need.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/dashboard-dark.png">
    <img src="docs/dashboard-light.png" width="410" alt="Switchin’ showing two sample Codex profiles, usage bars, reset times and Open buttons">
  </picture>
</p>

**Prototype · macOS · SwiftUI and AppKit**
The preview uses fictional accounts. The app opens desktop profiles. Automatic task handoffs and shared memory are still [design proposals](docs/adr/).

## Build and run

Use a Mac with Git, the Swift compiler and the macOS SDK. Install the desktop client you want to use. The build script compiles the app locally and applies an ad hoc signature.

```sh
git clone https://github.com/nct0804/switchin.git
cd switchin
sh build-macos.sh
open .build/Switchin.app
```

1. Click **Switchin’** in the menu bar and select **Codex** or **Claude**. **Default** opens the client's usual profile.
2. Choose **Add account** for a separate profile. Wait for **Opening…** to finish. If folder verification fails, leave that window signed out.
3. Sign in through the desktop client. Check the email and workspace inside the client before starting work. Use **Open** to return to a profile.

**A verified folder does not prove which account is signed in.** Browser callbacks and Keychain entries may be shared. Check Chat and Code separately, especially after client updates.

## Reading usage

- **Codex** queries the app server bundled with the desktop client for account and rate-limit data.
- **Claude** reads the latest local usage sample for the active organization. For email and reset times, choose **Sync… → Start sync**. Allow macOS Accessibility access, open Claude’s account menu for two seconds, then leave **Settings → Usage** visible for a few seconds. Sync reads English labels for up to 90 seconds and caches results in local preferences.
- A dashed bar means the reading is missing or expired. Refreshing can still return a cached sample. In **Settings**, switch between used and remaining percentages, hide local reset times, mask emails or change the refresh interval.

## Local data

Additional profiles live under `~/Library/Application Support/Switchin/Profiles/`. The short profile code comes from the folder ID and stays visible when emails are masked. Masking only changes the display.

**Remove from Switchin’** drops the profile from the list and clears its cached Claude readings. It leaves windows, files and sign-ins intact. Sign out in the client first if needed.

## Development

After building, run the offline checks for usage parsing, reset times and profile configuration.

```sh
swiftc -D TESTING -module-cache-path .build/modules \
  Switchin.swift Desktop.swift Usage.swift ClaudeSync.swift Accounts.swift DesktopTests.swift \
  -o .build/DesktopTests
.build/DesktopTests
```

See [desktop profile verification](docs/adr/0008-desktop-profiles.md) for the optional live test and [glossary](GLOSSARY.md) for project terminology. The separate [Python handoff experiment](switchin_poc.py) reads local conversation text and can send it to another client with `--send`. Use only disposable test conversations.
