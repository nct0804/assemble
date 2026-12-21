# Experiment log

Every experiment behind [the benchmark data](README.md), in the order it ran. Dates are 2026, times UTC. IDs H1–H11 refer to [live-handoffs.csv](data/live-handoffs.csv) and A–Z to [codex-prompt-size-ab.csv](data/codex-prompt-size-ab.csv).

## E1. Baseline review of the original handoff (16 Dec)

**Question:** how much of a conversation does the original handoff prompt carry?
**Setup:** built the prompt for every eligible local session, read only. The prompt held the first request (1,200 characters) and the last 6 messages (850 each).
**Result:** 154 sessions found in 1.75 s; all 122 eligible ones produced a link. About 22–25% of the conversation text was kept. 84 of 140 Claude sessions lost part of the final answer, often the result summary. 10 lost the user's latest request. No git state, edited files or test results were carried.
**Decision:** improve the content step by step, testing each change with real handoffs.

## E2. Hidden Codex sessions (16 Dec)

**Question:** why does the Sessions tab show 22 of 84 main Codex sessions?
**Setup:** classified every rollout by `source`, `thread_source` and `originator`; listed threads through the Codex app server.
**Result:** Codex compresses rollouts older than about a week into `.jsonl.zst`, which the app did not read. Subagent and guardian runs (225) were already excluded correctly. The 60 compressed main files were 57 conversations; Codex itself lists 55. `thread/list` returned 80 threads in 0.15 s and read a compressed one in 0.40 s. See [session-corpus.csv](data/session-corpus.csv).
**Decision:** show the 55 through the app server, local sessions only.

## E3. First live handoffs and the opening line (16 Dec, H1–H4)

**Question:** does a real handoff carry the right context in both directions?
**Result:** Codex → Claude worked and linked both sessions (H1), but the first request appeared twice. Claude → Codex worked, but the fixed opening "Continue the coding task" made Codex ask which coding task, because both sessions were questions and answers (H2, H3). With the new opening, Codex answered in two sentences and stopped (H4: 26,252 input tokens, no tool call).
**Decision:** v2 opening; `[…]` marks every cut.

## E4. Length split by importance (16 Dec)

**Question:** can the prompt carry the latest answer whole without growing past Claude Desktop's limit?
**Setup:** latest message 5,500 characters, the other side's latest 2,000, initial request 2,000, older messages 800. Measured on 126 real sessions.
**Result:** 125 of 126 kept the whole last message. Median prompt 4,409 UTF-16 units, longest 10,804. Claude Desktop cuts prompt links at 14,336 units.
**Decision:** v3, with a 14,000-unit budget.

## E5. Long coding session handed off mid-task (16 Dec, H5)

**Question:** does a real unfinished coding task survive the handoff?
**Result:** Claude resumed at the right step and stopped for the user's choice. But 2 of the 6 "recent" messages came from the session start: the reader only looked at 512 KB at each end of a 17 MB transcript. 31 of 129 sessions over 1 MB were affected. 8 mid-session user requests were missing.
**Decision:** v4 reads the whole file (a 62 MB transcript takes about 1 s), drops progress updates and keeps earlier user requests at 350 characters each. On 127 sessions: 0 failures, median 5,167 units, longest 11,778.

## E6. Machine-written messages (16 Dec, H6–H7)

**Question:** why did a handoff of a long Claude session lose a key decision?
**Result:** the prompt passed off three messages from a pasted prompt, three compaction headers and a side-session notice as user requests. These took the room of the user's real instruction. 44 messages the user sent while Claude was working were stored in another record type and never read.
**Decision:** v5 keeps only messages the user wrote, using Claude's origin metadata. In the next handoff (H7, 8,013 characters) Codex recalled both mid-session instructions without opening a file.

## E7. Compaction summaries (16 Dec)

**Question:** can Claude's or Codex's own compaction shrink the handoff?
**Result:** 39 of 173 Claude transcripts carry a readable summary of 7,900–24,600 characters, typically about 15,300. 62 of 249 Codex rollouts were compacted, but the summary is encrypted. A summary alone is longer than the prompt budget, may be outdated, and is the model's own words.
**Decision:** use the latest Claude summary inside the budget, with the user's own requests verbatim.

## E8. Very long compacted session (16 Dec, H8)

**Question:** can the receiving agent answer questions about the middle of a long session?
**Result:** partial. Codex continued the last task and re-checked the issue tracker. It could not say which decision was made mid-session, which files changed, or which attempt failed. The prompt was 6,719 characters, under half the budget. 39 of its 60 carried requests were 30 characters or less, such as "Yes, both", with no question beside them. The compact summary held all three answers.
**Decision:** v6: carry the summary, pair short answers with the end of the reply they answer, carry end-of-turn questions and dialog answers, drop slash commands. The same session's prompt grew to 13,480 units. On 79 sessions: 0 failures, median 4,954, longest 13,848.

## E9. Removed worktrees (17 Dec)

**Result:** 51 sessions lived in 23 worktrees that had been deleted except for `node_modules`, so the agent would start with no code. All 51 have a git project folder above them, and 50 have a branch name in the transcript.
**Decision:** v6.1 hands off from the project folder with a note naming the earlier branch. 37 sessions whose folder is gone entirely stay unavailable.

## E10. Prompt-size and shared-file A/B (17 Dec, runs Z–D)

**Question:** can a shorter prompt, or a shared Markdown file, cut token use without losing context?
**Setup:** the E8 session in four sizes: 3,403, 5,854 and 13,742 characters, plus a full 31,919-character export as `notes.md`. Six questions with known answers. Ephemeral, read-only `codex exec` runs, one per variant.
**Result:** the 13,742-character prompt scored 6/6 for 3,698 tokens over the base. The 5,854-character prompt saved 2,046 more tokens and scored 3/6. A file pointer scored 6/6 only when the wording made the agent read the file, which added 31,000–34,000 tokens. With weaker wording it scored 1/6. A turn that only says "Reply with OK." already costs 24,968 tokens, or 20,614 without the user's connectors and skills. The eight runs used about 268,000 input tokens, 157,000 of them cached.
**Decision:** keep the 14,000 budget; no shared handoff file.

## E11. Resume and import costs (17 Dec)

**Question:** where do handoff tokens actually go, and what would a "full import" cost?
**Setup:** surveyed usage records in all local transcripts; read Paseo's installed source; ran Codex's official importer in an isolated home folder.
**Result:** Claude sessions resumed after more than 3 hours rewrite a median of about 207,000 tokens into the cache (p90 about 624,000). Paseo shows the imported history without cost, but the model reads it all on the next message; when switching providers it attaches up to 100,000 characters. Codex estimated 205,317 tokens for importing the E8 session whole and about 3,100 for a trimmed version. The importer ran in 0.1 s.
**Decision:** for Claude → Codex, import a trimmed conversation instead of pasting a prompt.

## E12. Prompt vs import on the real Codex app (21 Dec, H9–H10)

**Question:** with the same six questions, how do a pasted prompt and an imported conversation compare?
**Result:** both scored 6/6. The pasted prompt (H9) made Codex read its memories, run `git status` and open the issue tracker before the user asked anything: 198,307 input tokens in the first turn, 4 tool calls, 31 s. The imported conversation (H10) treated the excerpts as history and waited: 28,612 tokens, no tool call, 6 s. The first request alone was close: 31,491 against 28,612.
**Decision:** v7: Assemble's Open in Codex imports the conversation, with the prompt as fallback. The prompt's opening no longer asks the agent to verify results before the user asks for something.

## E13. Import from the Assemble button (21 Dec, H11)

**Result:** Assemble imported 18 turns of a long Claude session in 0.13 s, in the right folder, with the task link intact. The first request cost 29,345 tokens. Codex named the conversation after the import note rather than the Claude title.
**Decision:** v7.1 names the conversation "<Claude title> (from Claude)" with `thread/name/set` right after the import, checked against the real Codex folder. The 415,268 input tokens of that first turn came from the 8 tool calls the agent made for the user's open-ended message, each rereading about 50,000 tokens of mostly cached context, not from the import.

## Open questions

- Repeat the A/B and the H9/H10 comparison several times on one fixed model.
- Codex's own limit for prompt links near 14,000 characters has not been tested.
- Claude has no importer, so Codex → Claude still uses a prompt; its first-request cost (about 128,000–135,000 tokens in two handoffs) has not been broken down into connectors, skills and prompt.
- Measure how much turning off unused connectors saves on each client.
