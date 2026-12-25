# Contributing to Contextcrew

Thank you for helping. Bug reports, test results and small fixes are all welcome.

## Before you start

**Not every pull request will be accepted.** To be sure your work is not wasted, ask first: open a [draft pull request](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/proposing-changes-to-your-work-with-pull-requests/about-pull-requests#draft-pull-requests) that describes the change you want to make, with little or no code. You will get feedback, and an answer on whether the change would be adopted, before you spend time on it. An [issue](https://github.com/nct0804/contextcrew/issues) works just as well.

- **Small fixes**, such as a typo or a clear bug, don’t need this. Send them directly.
- **Larger changes** do, such as a new feature or a change to how accounts or conversations are stored.
- **Other agents**, such as OpenCode and Antigravity, do too. They are on the [roadmap](README.md#roadmap), but Claude Code and Codex come first.

Contextcrew does not switch accounts by itself when a limit runs out, and does not help people share an account. Changes that add either will not be merged. [Am I allowed to use several accounts?](README.md#am-i-allowed) explains why.

## Report a problem

[Open an issue](https://github.com/nct0804/contextcrew/issues/new) with:

- what you did, what you expected and what happened
- your versions of macOS, Contextcrew, Codex and Claude
- whether it involves switching agents or switching accounts

Issues are public. Leave out sign-in files, account emails, private conversations and anything from `~/Library/Application Support/Switchin`. Blur emails and titles in screenshots.

**Found a security problem?** Do not open an issue. [Report it privately](https://github.com/nct0804/contextcrew/security/advisories/new) instead, so that only the maintainer sees it. You need a GitHub account.

## Add a translation

Contextcrew and its documentation are in English only so far.

- **README and guide:** translations are welcome now. Put the language code in the file name, such as `README.vi.md` or `docs/guide.vi.md`, and link to it at the top of the English version. Keep the button names in English, because that is what people see in the app. Say in the pull request whether you speak the language or used a translation tool.
- **The app:** not ready for translations yet, because its text is written directly in the code. If you would like to help prepare it, open a draft pull request with your idea first.

Please also say whether you can help keep the translation up to date.

## Build and test

You need macOS 14 or later, Git and Apple’s Command Line Tools (`xcode-select --install`). There are no other dependencies and no Xcode project.

```sh
git clone https://github.com/nct0804/contextcrew.git
cd contextcrew
sh test-macos.sh
sh build-macos.sh
open .build/Contextcrew.app
```

- `test-macos.sh` runs offline with sample data. It sends nothing and reads none of your real sessions.
- **Your build is not a sandbox.** It uses the same saved accounts and settings as an installed Contextcrew. Quit the installed app first, and finish any active work before you switch accounts.
- Without a signing certificate, macOS may ask for Accessibility access again after each build. The [guide](docs/guide.md#development) covers signing.

## Contribute code

| To change | Look in |
| --- | --- |
| Menu bar, popover and settings | `Switchin.swift` |
| Accounts tab and saved accounts | `Accounts.swift`, `Desktop.swift` |
| Usage and reset times | `Usage.swift`, `ClaudeSync.swift`, `ClaudeCodeUsage.swift` |
| Finding and listing conversations | `Sessions.swift`, `SessionsView.swift`, `CompressedSessions.swift` |
| Moving a conversation to the other agent | `Sessions.swift` (`HandoffPrompt`), `CodexImport.swift`, `ClaudeImport.swift` |
| Links between conversations | `Tasks.swift` |

The [design decisions](docs/adr/README.md) record why things work this way, and the [glossary](GLOSSARY.md) defines the words we use. Switchin’ was the first name of Contextcrew, which was also called Assemble until version 0.1.1, and Switchin’ remains in some file names.

If you add a Swift file, also add it to the list in `build-macos.sh`. The tests pick up new files by themselves, the build does not.

## Send a pull request

1. Keep it to one change, and explain what was wrong or missing.
2. Run `sh test-macos.sh`. Add a check if you fixed a bug in something the tests can reach.
3. Say what you tried by hand. The tests cannot cover signed-in accounts or the real Codex and Claude apps.
4. For a visible change, add a screenshot with sample data.

Using an AI agent is fine. Please read and test the result yourself before you send it.

Contributions are released under the [MIT License](LICENSE), like the rest of the project.
