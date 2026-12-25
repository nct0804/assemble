# Keep task handoffs independent of accounts and sessions

A user may change accounts within one client, move between clients, or change agents entirely while working on the same task. Contextcrew keeps a private local handoff for the task so that a new session can continue even when the original conversation is unavailable. The user chooses the recipient and handles sign-in through the provider’s client.

After the user chooses a destination, prefer native resume when the selected account can open the exact conversation associated with the task. Otherwise, start a session there with the latest available task context and associate it with the same task. Keep that association across switches in either direction.

Continuing in another desktop app keeps the source app running. If the source agent is actively changing the same working tree, wait for that turn to finish or for the user to stop it before sending the handoff. Other work in the source app can continue.

Choosing Continue for a destination authorizes Contextcrew to send the task handoff there after verifying the selected account and session. Start a new session with the handoff automatically when needed. When a resumed session is behind the latest checkpoint, send the progress since that session last received context. When the session is current, open it directly. The normal flow requires one action after choosing a destination, with no draft review or clipboard step.

Prefer Desktop for Claude Code. If Desktop cannot open the exact session, start a new Desktop session with the handoff after verifying its workspace and account. Offer exact resume in Terminal as an explicit fallback when Contextcrew can verify the session and selected account there.

After interruption, locate the same destination session and reconcile delivery before acting. Reuse a confirmed delivery and retry automatically only when failure is confirmed. Ask before resending if the delivery outcome remains unknown. Preserve the checkpoint throughout.

## Consequences

Users can change coding clients, change accounts within a client, or do both at once. Track the selected client, provider and account independently so that a multi-provider client such as OpenCode can represent each destination accurately. The type of task does not restrict the choice of destination.

The first release targets Codex and Claude Code on macOS, with Desktop as the primary experience. Keep task context local and independent of the client so additional agents and operating systems can be supported later. Use existing local history and workspace state where available. Checkpointing and delivery are internal details of Continue. Keep credentials outside handoffs.

Gate the first release on signed-in Desktop tests. Verify exact session resume across Codex accounts, exact resume and handoff across Claude accounts, and a Claude → Codex → Claude round trip with automatic delivery. Exercise interrupted sign-in, deleted worktree recovery, and interrupted delivery. For a coding task, the receiving session must be able to continue in the verified working tree, identify the outstanding test failure, and preserve existing edits without asking the user to repeat the task.
