# Codex account switching on macOS

## Why the sidebar behaves differently

[Codex Account Switcher](https://github.com/liuzhao1225/codex-account-switcher) keeps one active Codex home. Its saved account folders supply sign-ins. It launches Desktop normally, so the existing local project database, session files and Desktop settings stay together. This explains why the approach can preserve the sidebar without translating project IDs. Account-specific visibility rules and cloud history still belong to Codex.

Before the shared-workspace change, Contextcrew launched secondary accounts with their own Codex home and Electron data. [Desktop.swift](../Desktop.swift) shared the app-server database and sessions, then reconciled selected sidebar records. [Contextcrew.swift](../Contextcrew.swift) inferred the active account from the process’s open folder. That identifies the profile but cannot detect a different sign-in inside it. The previous database checks established that sidebar records could be copied. They did not establish that Desktop rendered those projects.

## Source evidence

The installed bundle reports 0.2.5. The corresponding upstream [tag](https://github.com/liuzhao1225/codex-account-switcher/tree/v0.2.5) resolves to `1c63d7a27fbc9a4a482860f8852999b703e69c09`. The [reviewed branch revision](https://github.com/liuzhao1225/codex-account-switcher/tree/0addd0e05baf03ef5f801df592c89fbf3c08a2fb) has identical SwitchService, DesktopController and SwitchServiceTests files. Other files differ. The version label alone cannot establish binary equivalence.

| Question | Observed in the release source |
| --- | --- |
| What changes on a click? | [AccountController](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/AccountController.swift#L540-L581) serializes changes, cancels usage refresh, reconciles the active identity and skips an already active account. |
| What stays in place? | [AccountStore](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/AccountStore.swift#L661-L716) saves the outgoing sign-in and installs the requested one in the same [active home](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/AccountStore.swift#L73-L78). [DesktopController](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/CodexAccountSwitcher/DesktopController.swift#L46-L71) waits for exit and opens the app without a profile override. |
| How is identity checked? | [CodexClient](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/CodexClient.swift#L1421-L1426) requests identity from a Codex session. [Models](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/Models.swift#L293-L307) checks account IDs and available emails. Email alone cannot match a known workspace ID. |
| What happens on failure? | [SwitchService](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Sources/SwitcherCore/SwitchService.swift#L27-L126) attempts restoration on verification or registry failure. A failed relaunch leaves the verified target active and reports the launch error separately. |

## Recommendation for Contextcrew

Adopt a single stable Desktop workspace and verify the actual account before showing Active. Keep Claude independent. Preserve the old profiles until a signed-in round trip succeeds. Avoid further direct writes to undocumented sidebar tables once the shared workspace has been validated.

The shared default CLI login was accepted after this study. The [implementation decision](adr/0008-desktop-profiles.md) supersedes the earlier Desktop-only isolation requirement. The UI remains focused on Desktop.

## Verification and gaps

Ran all three [SwitchService tests](https://github.com/liuzhao1225/codex-account-switcher/blob/v0.2.5/Tests/SwitcherCoreTests/SwitchServiceTests.swift#L5-L76) against each revision in isolated Swift packages using the upstream core and mock fixtures. Both runs passed. They cover ordering, failure at each stage, retry and failed restoration. They do not launch Desktop or exercise real accounts.

Acceptance requires A → B → A with the same project names and an existing conversation visible in Desktop on each first launch. Verify the destination identity, reopen through the Dock, and check that a cancelled quit leaves the original sign-in intact. Check CLI identity before and after if Desktop-only isolation is required.
