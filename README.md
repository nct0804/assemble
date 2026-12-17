<p align="center">
  <img src="docs/brand/icon.svg" width="88" alt="Switchin’ logo">
</p>

<h1 align="center">Switchin’</h1>
<p align="center"><strong>Start a task in Claude. Carry it forward in Codex. Or go the other way.</strong></p>
<p align="center">A macOS workspace for AI agents, with cross-agent handoffs, saved accounts, and usage in one menu.</p>

<p align="center">
  <a href="#install-on-macos">Install on macOS</a>
  · <a href="docs/guide.md">User guide</a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nct0804">
    <img alt="Buy Me a Coffee" src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png">
  </a>
</p>

<img src="docs/handoff.png" alt="Claude and Codex can hand off in either direction. Switchin’ carries recent excerpts into a draft in the same workspace. You review and send it, and Switchin’ links both conversations as one task.">

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/dashboard-dark.png">
    <img src="docs/dashboard-light.png" width="410" alt="Illustrative Switchin’ dashboard with two saved Codex accounts, an active-account badge, usage bars and reset times">
  </picture>
</p>

| Available in the prototype | Planned |
| --- | --- |
| **Claude ↔ Codex handoffs** with a draft you review and send | Automatic checkpoints and shared project memory |
| **Saved account switching** without manually signing out each time. The app can ask to restart the client. | Automatic account switching before a rate limit and parallel accounts within the same client |
| **Usage dashboard** with per-account readings where available, reset times, and optional low-usage alerts | Antigravity and OpenCode support |

Usage updates as clients publish readings. The dashboard can show cached or estimated values.

## Install on macOS

Install [Codex](https://openai.com/codex/) or [Claude Desktop](https://claude.com/download). You’ll also need Git and Apple’s Command Line Tools. If `swiftc --version` fails, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/nct0804/switchin.git
cd switchin
sh build-macos.sh
open .build/Switchin.app
```

1. Click **Switchin’** in the menu bar and add your account under **Codex** or **Claude**.
2. Open **Sessions**, expand a project, and select **Open in Codex** or **Open in Claude**. Review and send the draft in the destination app.
3. Check **Accounts** for usage. For a full Claude usage sync, choose **Open and sync** and grant Accessibility access when prompted.

Builds run locally from source. Codex switching also changes the default CLI login. Claude profiles share local Claude Code project data. See the [user and developer guide](docs/guide.md) for storage, permissions, troubleshooting, and tests.

To update or uninstall, including optional removal of saved profiles and permissions, follow the [update and uninstall guide](docs/guide.md#update-and-uninstall).

[Support development on Buy Me a Coffee](https://buymeacoffee.com/nct0804)

## License

Switchin’ is licensed under the [MIT License](LICENSE).
