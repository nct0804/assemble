<h1 align="center"><img src="docs/brand/github-banner.webp" width="960" alt="Assemble. Four color-coded groups of identical robot icons orbit Working Sessions. Repeated icons show multiple accounts for the same agent. White corners mark the active account."></h1>
<p align="center"><strong>Different agents. Same task.</strong></p>
<p align="center">
  Move a conversation between Claude Code and Codex with one click, and keep typing.<br>
  A native menu bar app for macOS.
</p>

<p align="center">
  <a href="#install"><img src="https://img.shields.io/badge/macOS-14%2B-1c7a54?style=flat-square" alt="macOS 14 or later"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Apple_silicon_%26_Intel-1c7a54?style=flat-square" alt="Apple silicon and Intel"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-1c7a54?style=flat-square" alt="MIT License"></a>
</p>

<p align="center">
  <a href="https://github.com/nct0804/assemble/releases/latest/download/Assemble.zip"><img src="https://img.shields.io/badge/Download_for_macOS-1c7a54?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#benchmarks">Benchmarks</a> ·
  <a href="docs/guide.md">Guide</a>
</p>

You are halfway through a task and hit a usage limit. Or the other agent is simply better at the next step. Usually that means explaining the whole job again.

With Assemble you click **Open in Claude** or **Open in Codex**, and the conversation opens there, ready for your next message. No prompt to write and no summary to paste.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/sessions-dark.png">
  <img src="docs/charts/sessions-light.png" width="100%" alt="The Sessions tab with sample data. Two conversations are marked as running, one in Claude Code and one in Codex, and each project names the agents at work in it. Each conversation has a Continue button and a button that opens it in the other agent. Two conversations about the same task show that they are linked.">
</picture>

## Why Assemble

- **One click, both directions.** Claude Code to Codex and back, with your goal, your decisions and the latest messages.
- **You stay in charge.** The next agent is told to wait for your request, not to start running commands.
- **Follow the task.** Handed-over conversations stay linked, numbered from the original to the latest.
- **Your usage in view.** What is left and when it resets, for every account you save.
- **Local by design.** No Assemble account, no Assemble server. Your conversations stay on your Mac until you continue one in an agent.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/results-dark.svg">
  <img src="docs/charts/results-light.svg" width="100%" alt="Messages to paste: 0 instead of 1. Tokens to catch up: 3,698 instead of 33,704. Tokens before you ask: 30,542 instead of 246,830. CPU with the window closed: 0.03% instead of 19%.">
</picture>

## How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/flow-dark.svg">
  <img src="docs/charts/flow-light.svg" width="100%" alt="From a 137 MB Codex conversation with 159 messages, your goal, what you asked and decided, and the latest messages move to a Claude session of 44 turns in 2.5 seconds. Tool output stays behind. You type your next request.">
</picture>

1. **You click.** Assemble reads the conversation from your Mac. The original is never changed.
2. **It picks what matters.** Your first request, what you asked since, and the latest messages, up to about 14,000 characters. Tool output stays behind.
3. **The other agent opens it** as earlier turns, in the same project folder. If that is not possible, Assemble prepares a message for you to send instead.
4. **You keep typing.** The picked messages go to that agent’s provider with your next request, like any other chat.

## Accounts and usage

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/accounts-dark.png">
  <img src="docs/charts/accounts-light.png" width="100%" alt="The Accounts tab with sample data. Codex and Claude each show the average left of the 5-hour and weekly limits. Two saved Codex accounts show their plan, what is left, when it resets, how long the plan is valid and how many resets are left.">
</picture>

The bars show what is left, and turn orange and then red as it runs out. **Settings** can hide the percentages or show what is used instead. Codex also reports how long a plan is valid and how many limit resets you have left. Claude does not.

Switching Codex accounts also changes the login of the Codex command line. Usage can be cached or estimated. The Claude account your Claude Code is signed in to updates by itself. For a full reading of another Claude account, choose **Open and sync** and allow Accessibility access when asked.

## Benchmarks

Handing work over is easy to claim and hard to check. So we asked the next agent questions about the conversation it received, and read the tokens from its own records.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/memory-dark.svg">
  <img src="docs/charts/memory-light.svg" width="100%" alt="Right answers out of six and tokens added. Assemble: 6 and 3,698. Shared notes file: 6 and 33,704. Short, told to read a file: 6 and 31,236. Shorter handoff: 3 and 1,652. Short, file mentioned: 1 and 1,054.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/cost-dark.svg">
  <img src="docs/charts/cost-light.svg" width="100%" alt="Tokens used before you ask: 30,542 with Assemble, 246,830 with an earlier wording that ran 6 commands. Tokens stored again after a 3-hour break: 72,654 for a new handoff, 206,921 for a typical long session, 623,604 or more for one in ten.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/idle-dark.svg">
  <img src="docs/charts/idle-light.svg" width="100%" alt="Processor use over 72 seconds. Last build: 17.45% of a core open, 19.12% closed, 190 MB of memory at peak. This release: 0.16% open, 0.03% closed, 53 MB.">
</picture>

**What these numbers don’t show.** The tests ran on one Mac, mostly once each, so read them as direction rather than statistics. A conversation that opens ready to use costs slightly more on its first turn than a pasted message: 6.2 instead of 4.9 credits in Codex, $0.31 instead of $0.27 in Claude.

The [benchmark report](benchmarks/README.md) has all 18 experiments, including the ones that failed, with the measurements and the scripts behind them.

## Install

You need macOS 14 (Sonoma) or later, on Apple silicon or Intel, and [Codex](https://openai.com/codex/) or [Claude Desktop](https://claude.com/download). Install both to move conversations between them.

### Install with one line

Open **Terminal**, paste this line and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/nct0804/assemble/main/install.sh | sh
```

It downloads the latest release, checks it, puts Assemble in **Applications** and opens it. To update later, quit Assemble and run the line again.

This early version is not notarized by Apple, and macOS does not warn you about that when an app is installed this way. You can read [the script](install.sh) first.

### Install by hand

1. [Download Assemble](https://github.com/nct0804/assemble/releases/latest/download/Assemble.zip), open the file, and drag **Assemble** to **Applications**.
2. Open Assemble. macOS blocks it the first time because it is not notarized.
3. Go to **System Settings → Privacy & Security**, scroll down, and choose **Open Anyway**.

### Build it yourself

You need Git and Apple’s Command Line Tools. If `swiftc --version` fails, run `xcode-select --install` and finish the installer first.

```sh
git clone https://github.com/nct0804/assemble.git
cd assemble
sh build-macos.sh
sh install-macos.sh
open /Applications/Assemble.app
```

After installation, find Assemble in **Finder → Applications** and **Launchpad** (macOS 14–15) or **Spotlight → Apps** (macOS 26). If your account cannot write to Applications from Terminal, copy `.build/Assemble.app` there in Finder.

### First steps

1. Click the **Assemble** icon in the menu bar, or press **Control–Shift–Command–A**.
2. Open **Sessions**, choose a project, and click **Open in Claude** or **Open in Codex** beside a conversation.
3. Type your next request in the window that opens.

The [user guide](docs/guide.md) covers accounts, storage, permissions, troubleshooting, and [updating and uninstalling](docs/guide.md#update-and-uninstall).

## Roadmap

- [x] Hand conversations over between Claude Code and Codex
- [x] Several accounts, with usage and reset times
- [ ] OpenCode and Antigravity
- [ ] Switching before an account runs out
- [ ] Automatic checkpoints and shared project memory

## Support and license

Assemble is free and open source under the [MIT License](LICENSE). If it saves you time, you can support its development.

<p align="center">
  <a href="https://buymeacoffee.com/nct0804">
    <img alt="Buy Me a Coffee" src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png">
  </a>
</p>
