# Keep account and client selection independent of task capture

Users can open a client or select a profile with recording disabled. Only an explicit continuation sends task context. Treat ChatGPT and Codex within the OpenAI desktop app, and Chat and Code within Claude Desktop, as separate destinations for continuity. Check each destination’s signed-in identity and capabilities before delivery.

## Account lifecycle

Use provider sign-in and separate CLI configuration directories. A profile label records user intent. Verify the actual account before claiming a successful switch. Removing a local label and signing out are separate operations.

Keep continuation pending during sign-in. Resume automatically in Desktop when the selected account and organization are verified. If sign-in opens a different identity, keep the request pending and ask the user to correct it.

Before switching accounts in a desktop app that needs to restart, show one warning that the switch can interrupt active sessions. Let the user cancel to finish or stop the running work, or proceed with a clean restart. Restart only the affected app. A cancelled or failed switch keeps the continuation available for retry.

## Compatibility findings on 2026-12-15

- Codex CLI and its IDE extension share cached authentication by default. A fresh CODEX_HOME was signed out in local testing. The installed third-party switcher documents a Desktop restart and file-based credential change. Desktop Chat identity still needs independent verification. [Authentication](https://learn.chatgpt.com/docs/auth) · [Switcher](https://github.com/liuzhao1225/codex-account-switcher)
- Claude Code supports multiple claude.ai logins using separate CLAUDE_CONFIG_DIR directories. Desktop requires a restart for this variable. Changing the directory alone does not establish the Chat account. [CLI](https://code.claude.com/docs/en/authentication) · [Desktop](https://code.claude.com/docs/en/desktop)
- Gemini CLI documents interactive authentication. Antigravity logout affects stored profiles and caches. [Gemini](https://geminicli.com/docs/reference/commands/) · [Antigravity](https://antigravity.google/docs/install/?tab=ide)
- OpenCode documents named account switching. The local 1.18.30 CLI exposes list, login and logout only. Detect available commands at runtime. [OpenCode](https://opencode.ai/docs/cli/providers/#accounts)
