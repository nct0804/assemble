# Keep task handoffs independent of accounts and sessions

A user may change accounts within one client, move between clients, or change agents entirely while working on the same task. Switchin’ keeps a private local handoff for the task so that a new session can continue even when the original conversation is unavailable. The user chooses the recipient and handles sign-in through the provider’s client.

## Consequences

Users can change coding clients, change accounts within a client, or do both at once. Track the selected client, provider and account independently so that a multi-provider client such as OpenCode can represent each destination accurately. The type of task does not restrict the choice of destination.

The first release targets a macOS menu bar companion for Codex and Claude Code across their CLI and graphical interfaces. The broader compatibility target includes Gemini CLI, Antigravity, and OpenCode. Offer named account profiles where provider integrations support account selection. Keep credentials outside handoffs.

Test both a change of agent and a change of account with the same agent. For a coding task, the receiving session must be able to continue in the same working tree, identify the outstanding test failure, and preserve existing edits without asking the user to repeat the task.
