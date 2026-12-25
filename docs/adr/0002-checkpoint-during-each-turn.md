# Save task progress throughout each turn

An agent can hit a usage limit before it can summarize its work. For tasks with capture enabled, Contextcrew saves the request when submitted and updates a private local checkpoint as actions start and results arrive, independently for each task in a project. Recovery uses the latest checkpoint and any available work in progress, so it requires neither another response from the outgoing agent nor a separate paid AI service.

Cloud conversation capture requires explicit opt-in for each task. If there is no accessible conversation or saved checkpoint, show that the cloud context is unavailable and let the user provide a checkpoint or export.

For the first release, cloud capture uses an explicit saved handoff or a task-specific import supplied by the user. Prioritize automatic local checkpointing. Add automatic cloud capture after validating a reliable way to collect updates.

## Recovery

When the outgoing agent is still editing the same workspace, keep the switch pending until the turn finishes or the user stops it. Then capture the current changes and record any unresolved tool outcomes before preparing the handoff.

Verify the session’s recorded workspace at continuation time. Claude Code transcripts can outlive their worktrees and remain visible in Sessions. Keep the transcript available as task context, surface the missing workspace, and skip native resume against that path. The parent checkout can identify the project, but it does not establish the task’s working tree or recover uncommitted changes.

Recover a missing worktree automatically when Contextcrew can verify the repository, exact commit, and full uncommitted state, including task files Git does not track. Reuse a verified matching worktree or recover into a dedicated worktree without overwriting existing files. Continue in Desktop as part of the same request. Ask the user where to continue if any required state is uncertain or unavailable.

After the user selects a destination and signs in, Contextcrew delivers a compact handoff without clipboard work. Include the goal, constraints, decisions, attempted approaches, current work, blockers and next steps, with relevant history available on demand. Include changed files, Git state and test results when relevant. Mark missing outcomes as unknown so the receiving agent can check what happened before repeating an action.

## Acceptance scenario

Interrupt a turn after two files have changed and a test has started, before its result arrives. Repeat with a different account in the same client and with a different agent. The recipient must recover the latest request, inspect the existing edits and identify the unconfirmed test result without requiring the user to repeat the prompt or exposing another task’s history.

In a disposable repository, retain a Claude transcript after removing its worktree. Verify that one continuation restores the recorded commit, edits and untracked task files in a recoverable case. Repeat with missing recovery data and verify that the user is asked before launch.
