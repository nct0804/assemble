# Contributing to Assemble

Thank you for helping. Bug reports, test results and small fixes are all welcome.

## Before you start

- **Small fixes** can go straight to a pull request.
- **Anything larger**, such as a new feature or a change to how accounts or conversations are stored, starts with an [issue](https://github.com/nct0804/assemble/issues). That way you don’t spend time on something that can’t be merged.
- **Other agents**, such as OpenCode and Antigravity, are on the [roadmap](README.md#roadmap). Claude Code and Codex come first, so please open an issue before you start on another one.

Assemble does not switch accounts by itself when a limit runs out, and does not help people share an account. Changes that add either will not be merged. [Am I allowed to use several accounts?](README.md#am-i-allowed) explains why.

## Report a problem

[Open an issue](https://github.com/nct0804/assemble/issues/new) with:

- what you did, what you expected and what happened
- your versions of macOS, Assemble, Codex and Claude
- whether it involves switching agents or switching accounts

Issues are public. Leave out sign-in files, account emails, private conversations and anything from `~/Library/Application Support/Switchin`. Blur emails and titles in screenshots.

**Found a security problem?** Do not open an issue. [Report it privately](https://github.com/nct0804/assemble/security/advisories/new) instead, so that only the maintainer sees it. You need a GitHub account.

## Build and test

You need macOS 14 or later, Git and Apple’s Command Line Tools (`xcode-select --install`). There are no other dependencies and no Xcode project.

```sh
git clone https://github.com/nct0804/assemble.git
cd assemble
sh test-macos.sh
sh build-macos.sh
open .build/Assemble.app
```

- `test-macos.sh` runs offline with sample data. It sends nothing and reads none of your real sessions.
- **Your build is not a sandbox.** It uses the same saved accounts and settings as an installed Assemble. Quit the installed app first, and finish any active work before you switch accounts.
- Without a signing certificate, macOS may ask for Accessibility access again after each build. The [guide](docs/guide.md#development) covers signing.

## Find your way around

| To change | Look in |
| --- | --- |
| Menu bar, popover and settings | `Switchin.swift` |
| Accounts tab and saved accounts | `Accounts.swift`, `Desktop.swift` |
| Usage and reset times | `Usage.swift`, `ClaudeSync.swift`, `ClaudeCodeUsage.swift` |
| Finding and listing conversations | `Sessions.swift`, `SessionsView.swift`, `CompressedSessions.swift` |
| Moving a conversation to the other agent | `Sessions.swift` (`HandoffPrompt`), `CodexImport.swift`, `ClaudeImport.swift` |
| Links between conversations | `Tasks.swift` |

The [design decisions](docs/adr/README.md) record why things work this way, and the [glossary](GLOSSARY.md) defines the words we use. Switchin’ was the first name of Assemble and remains in some file names.

If you add a Swift file, also add it to the list in `build-macos.sh`. The tests pick up new files by themselves, the build does not.

## Send a pull request

1. Keep it to one change, and explain what was wrong or missing.
2. Run `sh test-macos.sh`. Add a check if you fixed a bug in something the tests can reach.
3. Say what you tried by hand. The tests cannot cover signed-in accounts or the real Codex and Claude apps.
4. For a visible change, add a screenshot with sample data.

Using an AI agent is fine. Please read and test the result yourself before you send it.

Contributions are released under the [MIT License](LICENSE), like the rest of the project.
