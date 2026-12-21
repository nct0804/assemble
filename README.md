<h1 align="center"><img src="docs/brand/github-banner.webp" width="960" alt="Assemble. Four color-coded groups of identical robot icons orbit Working Sessions. Repeated icons show multiple accounts for the same agent. White corners mark the active account."></h1>
<p align="center"><strong>Different agents. Same task.</strong></p>
<p align="center">Switch between saved accounts within Claude or Codex, hand the same task between them, and see account usage from the macOS menu bar.</p>

<p align="center">
  <a href="#install-on-macos">Install on macOS</a>
  · <a href="docs/guide.md">User guide</a>
  · <a href="benchmarks/README.md">Handoff benchmarks</a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nct0804">
    <img alt="Buy Me a Coffee" src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png">
  </a>
</p>

<img src="docs/handoff.png" alt="Claude and Codex can hand off in either direction. Assemble carries recent excerpts into a draft in the same workspace. You review and send it, and Assemble links both conversations as one task.">

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/dashboard-dark.png">
    <img src="docs/dashboard-light.png" width="410" alt="Illustrative Assemble dashboard with two saved Codex accounts, an active-account badge, usage bars and reset times">
  </picture>
</p>

| Available in the prototype | Planned |
| --- | --- |
| **Claude ↔ Codex handoffs** with a draft you review and send | Automatic checkpoints and shared project memory |
| **Saved account switching** without manually signing out each time. The app can ask to restart the client. | Automatic account switching before a rate limit and parallel accounts within the same client |
| **Usage dashboard** with per-account readings where available, reset times, and optional low-usage alerts | Antigravity and OpenCode support |

Usage updates as clients publish readings. The dashboard can show cached or estimated values.

## Install on macOS

Assemble requires macOS 14 (Sonoma) or later and supports Apple silicon and Intel Macs that can run it.

Install [Codex](https://openai.com/codex/) or [Claude Desktop](https://claude.com/download). You’ll also need Git and Apple’s Command Line Tools. If `swiftc --version` fails, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/nct0804/assemble.git
cd assemble
sh build-macos.sh
sh install-macos.sh
open /Applications/Assemble.app
```

After installation, find Assemble in **Finder → Applications** and **Launchpad** (macOS 14–15) or **Spotlight → Apps** (macOS 26). If your account cannot write to Applications from Terminal, copy `.build/Assemble.app` there in Finder.

1. Click **Assemble** in the menu bar or press **Control–Shift–Command–A**, then add your account under **Codex** or **Claude**.
2. Open **Sessions**, expand a project, and select **Open in Codex** or **Open in Claude**. Codex opens the conversation as earlier turns, ready for your next request. In Claude, review and send the draft.
3. Check **Accounts** for usage. For a full Claude usage sync, choose **Open and sync** and grant Accessibility access when prompted.

Builds run locally from source. Codex switching also changes the default CLI login. Claude profiles share local Claude Code project data. See the [user and developer guide](docs/guide.md) for storage, permissions, troubleshooting, and tests.

To update or uninstall, including optional removal of saved profiles and permissions, follow the [update and uninstall guide](docs/guide.md#update-and-uninstall).

[Support development on Buy Me a Coffee](https://buymeacoffee.com/nct0804)

## Benchmarks

Each change to the handoffs was tested on real Claude Code and Codex sessions. In the handoff comparisons below, the receiving agent answered six questions about the earlier conversation, and its token use was read from its own transcript.

| Finding | Measured |
| --- | --- |
| Handing a long Claude session to Codex as an imported conversation instead of a pasted prompt | **28,612** vs 198,307 input tokens in the first turn, both 6/6 correct, 0 vs 4 commands run unasked |
| Assemble's 14,000-character handoff against a 6,000-character one | 6/6 vs 3/6 correct for **+3,698** vs +1,652 tokens over a 24,968-token base turn |
| Pointing the agent at a shared Markdown handoff file | 6/6 only when it read the file, at **+31,236 to +33,704** tokens; 1/6 when it didn't |
| Resuming a Claude Code session after more than 3 hours | median **206,921** tokens rewritten into the cache (p90 623,604, 93 resumes) |
| Codex's estimate for importing one whole 113-turn session vs Assemble's trimmed version | 205,317 vs **3,301** tokens |

Results come from one Mac and mostly single runs, so read them as direction rather than statistics. The [benchmark report](benchmarks/README.md) has the method, limits and seven data files. The [experiment log](benchmarks/EXPERIMENTS.md) lists every test and the change it led to. Read-only [scripts](benchmarks/scripts) repeat the measurements on your own sessions.

## License

Assemble is licensed under the [MIT License](LICENSE).
