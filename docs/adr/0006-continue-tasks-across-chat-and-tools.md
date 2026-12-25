# Support task continuity in chat and tool-enabled clients

A user can continue a task entirely in conversation. The handoff carries the goal, current work, decisions, constraints, open questions and next action. Users can switch without classifying the task or selecting a local folder.

## Destination capabilities

Include relevant materials the user has chosen to share. Identify anything the destination cannot access. Distinguish a proposed change from an applied change and record verification separately.

When a user continues a task in a new chat, carry its existing project association with the handoff. Keep unrelated conversations separate, even when they use the same account. A provider’s project container can stay in its original client.

## Evidence from the prototype

Claude Desktop Chat recovered a conversation-only acceptance tag and proposed a fix from an interrupted Codex task. The experiment used a checkpoint attachment and a separate local step to apply the fix. All six tests passed on a copy. Automatic delivery into Chat and direct editing through Claude Code remain unverified.

The Contextcrew app itself currently covers local sessions only. See [List only local sessions the user worked in](0010-list-local-main-sessions.md).
