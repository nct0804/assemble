# Link sessions into tasks through the handoff itself

A handoff opens the destination through a deep link, and the client never reports which session it created. Contextcrew therefore puts the task’s random identifier in the handoff. When a later scan finds a session whose first user message carries a known identifier, that session joins the task. This works after a restart, when the draft is sent much later, and when the user rewrites the text around the marker.

The marker is one line that closes the quoted excerpts: `End of excerpts. Contextcrew task reference: <UUID>`. It states where the prior conversation ends, asks nothing of the receiving agent, and contains no path, email or account data. Claude Desktop cuts a prompt at 14,336 UTF-16 units, so each excerpt is bounded to keep the closing line.

Link a session only when all of these hold:

- The marker is an exact line in the first message the user sent. Later quotations, quoted or indented lines, and messages naming two tasks do not count.
- The task is known and belongs to the same project. A Claude worktree belongs to its parent project whichever client opened it.
- The session ID is unique in its store and the session is not already in a task. The first link is permanent.

A task is a flat set of sessions in the order they joined. Handing off from any of them reuses the task, so A → B → C and A → B → A each stay one task. Two handoffs from the same session are two task branches, and both sessions join the same task because they share its goal. The latest session is the one most recently used according to the current scan, overall or for one client.

A handoff that was opened but never sent leaves a task with only its source session. Keep it so a late draft can still link, reuse it when the user tries again, and do not present it as linked. Remove it at a later handoff once it has gone 90 days without a new attempt.

When a session that began with a handoff is handed on, pass along the original request, the excerpts it received and what the user added. Leave out the surrounding instructions and the old marker. The text then stays the same size however long the chain grows. The initial request appears once, not again among the recent messages. The latest message may use 5,500 UTF-16 units, and the latest one from the other side and the initial request 2,000 each. Older messages share the rest of 14,000, in this order: the reply before the latest exchange, up to 800; Claude's summary; earlier requests from newest to oldest, up to 350 each; the same requests up to 1,200; older replies, up to 350 each. Each step needs the one before it to fit. Requests come before replies because the decisions in them may still apply. A request of up to 40 units, such as "Yes, both", is kept only together with the last 300 units of the reply it answers. Of the replies within one turn, only the last is passed on, since the others are progress updates. This stays below the 14,336 units Claude Desktop accepts. Text that was cut ends in `[…]`, and `[…]` on its own line marks messages that were left out. The opening lines do not assume that coding work is unfinished, and earlier opening lines are still recognized.

Claude stores more than the user's own words as user messages: notifications, its own commands such as `/model`, and messages from other sessions. These are left out, except as a session's first message, because a session started by another one begins with its brief. What the user sends while Claude is working is stored separately and is included. A handoff prompt counts as received only in the first message. Pasted later, it is a quotation from another conversation, so only the text around it is passed on.

When Claude has compacted a conversation, its latest summary is passed on where it was written, because it records decisions, files, failed attempts and open work that the excerpts miss. It uses up to 6,000 units and at most two thirds of the room that is left. The sections that repeat messages, hold general knowledge or suggest a next step are skipped, and short sections stay whole. The prompt says that the summary may be outdated and that later messages take precedence. Codex encrypts its summaries, so they cannot be used. The question Claude Desktop shows in a box at the end of a turn is added to the reply, and choices made in a question dialog count as requests.

Removing a worktree can leave ignored files behind. If the project uses Git and the worktree no longer has a `.git`, the new session starts in the project’s main folder, or in an outer worktree that still exists. The prompt then says that the worktree was removed, names the branch Claude last recorded there, and asks the agent to find that branch before editing and not to switch branches over uncommitted changes. Contextcrew does not switch branches itself. The session can still be opened in its own client. A worktree whose folder is gone entirely stays unavailable.

## Storage

Tasks are saved in `~/Library/Application Support/Contextcrew/tasks.json`, in a private folder and file, replaced atomically. The file holds a format version, task and session identifiers, the client, the project folder and dates. It never holds titles or conversation text. Any format change must raise the version.

Read the file again before each change so that two running copies of Contextcrew do not erase each other’s tasks. Leave a damaged file or one from another version untouched. Links then last until Contextcrew quits, and a storage problem never blocks a handoff.

## Consequences

Linking needs no access to either client’s private state, and adds about 2% to a scan because transcripts are searched for the marker before any extra decoding. A session appears in its task at the next scan rather than immediately. If the user deletes the marker line, the session works normally but stays separate. Pasting a complete handoff into a new session of the same project links that session too.

Contextcrew records membership, not which session each one came from. That is enough to find the latest session, but not to draw a branch history.

## Acceptance scenario

Hand a Claude session in a worktree to Codex, quit Contextcrew, edit the draft and send it. After reopening Contextcrew, both sessions belong to one task. Hand the Codex session back to Claude and verify that the new prompt contains the original request once, with no nested instructions or earlier marker, and that all three sessions share the task. Repeat with an unsent draft, a different project and a quoted marker, and verify that nothing is linked.

## Deferred

- **Return to the existing session.** When the task already has a session in the destination client, offer to open it and send only the progress since it last received context, as described in [the handoff decision](0001-portable-task-handoffs.md). This needs a record of what each session has received. Fall back to a new handoff when that session cannot be opened.
- Checkpoints for task branches, and starting a separate task from an existing session.
- Codex worktrees under `~/.codex/worktrees`. Their path does not name the parent project, so a handoff moved into one stays separate.
- Sessions whose first user message lies beyond the part of the transcript a scan reads. For compressed Codex transcripts, see [local main session discovery](0010-list-local-main-sessions.md).
