# Share personal preferences and scope memory by project and task

Personal preferences follow the user across all enabled agents and accounts. A project can override a preference locally. Project facts, resources and overrides stay within that project, even when the same account works on multiple projects.

Users need project decisions to follow them across agents and accounts, even when starting a new task. Every enabled session for a project receives the same project memory. Only sessions continuing a particular task receive that task’s history and checkpoints.

Capture established project facts automatically. Ask the user to confirm uncertain project decisions before sharing them across tasks. A task branch inherits context through the selected checkpoint. An explicit restore action is required to change existing source files. Continuation can recover a verified missing worktree in a separate directory under [the worktree recovery decision](0002-checkpoint-during-each-turn.md).

## Acceptance scenario

Claude is implementing authentication and Codex is fixing a migration in the same project. Both receive the project’s database conventions. Moving authentication to another Codex account carries over the authentication checkpoint and excludes the migration conversation, test output and pending steps. A new task receives personal preferences and project memory. Opening an unrelated project with that account carries over only the personal preferences.
