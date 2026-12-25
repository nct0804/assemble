# Recognize the same project across clients and accounts

Contextcrew assigns a persistent local identity to each project so that opening the same workspace in another enabled client or account automatically selects the same project memory. Project instructions may differ between clients, and several tasks can share a directory. Resolve the project from the workspace and the task from the session or explicit handoff.

## Acceptance scenario

Open the same folder in Claude Code and Codex under different accounts with two tasks in progress. Both clients should recognize the project without repeated setup. Continuing one task must select its checkpoint even if the other task was updated more recently.
