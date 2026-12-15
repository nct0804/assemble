# Save task progress throughout each turn

An agent can hit a usage limit before it can summarize its work. Switchin’ automatically saves the request when submitted and updates a private local checkpoint as actions start and results arrive, independently for each task in a project. Recovery uses the latest checkpoint and any available work in progress, so it requires neither another response from the outgoing agent nor a separate paid AI service.

## Recovery

After the user selects a destination and signs in, Switchin’ delivers a compact handoff without clipboard work. Include the goal, constraints, decisions, attempted approaches, current work, blockers and next steps, with relevant history available on demand. Include changed files, Git state and test results when relevant. Mark missing outcomes as unknown so the receiving agent can check what happened before repeating an action.

## Acceptance scenario

Interrupt a turn after two files have changed and a test has started, before its result arrives. Repeat with a different account in the same client and with a different agent. The recipient must recover the latest request, inspect the existing edits and identify the unconfirmed test result without requiring the user to repeat the prompt or exposing another task’s history.
