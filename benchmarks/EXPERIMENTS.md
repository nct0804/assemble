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
**Decision:** v7: Contextcrew's Open in Codex imports the conversation, with the prompt as fallback. The prompt's opening no longer asks the agent to verify results before the user asks for something.

## E13. Import from the Contextcrew button (21 Dec, H11)

**Result:** Contextcrew imported 18 turns of a long Claude session in 0.13 s, in the right folder, with the task link intact. The first request cost 29,345 tokens. Codex named the conversation after the import note rather than the Claude title.
**Decision:** v7.1 names the conversation "<Claude title> (from Claude)" with `thread/name/set` right after the import, checked against the real Codex folder. The 415,268 input tokens of that first turn came from the 8 tool calls the agent made for the user's open-ended message, each rereading about 50,000 tokens of mostly cached context, not from the import.

## E14. Repeated prompt-vs-import A/B (21 Dec, runs P1–P4)

**Question:** on one fixed model, which first turn costs less: the imported conversation or the pasted prompt?
**Setup:** run by Codex. The H8 session, gpt-6.3-astra at medium, six questions with a no-tools instruction, four pairs in alternating order. Import: an ephemeral `thread/fork` of an imported thread with `excludeTurns`. Prompt: an ephemeral `thread/start` with the v7 prompt. Reviewed against the raw result files.
**Result:** both scored 5/6 in every run; the missed question was about a detail the excerpts leave out. Total input was close (import 23,641–27,275, prompt 24,961–28,545), and the second run of each pair was about 3,600 tokens larger whichever method it used. The difference is caching: the prompt reused 11,520 cached tokens of Codex's own instructions every time, while an imported thread starts with the old turns, so that shared beginning no longer matches and nothing is cached. The same holds in Codex Desktop: the first turn of both imported threads (H10, H11) had 0 cached tokens, the pasted prompt (H9) 13,056. P4's import was almost fully cached only because it repeated P2's fork. Leaving P4 out and pricing at the rate card (cached input at 1/20), the first turn costs about 4.9–5.7 credits imported and 3.0–3.7 pasted. Later turns are cached either way.
**Decision:** the cost gap is one first turn per handoff, about 2 credits on Astra. It does not settle the default by itself; E15 was the open question.

## E15. Does the v7 prompt make the agent wait? (21 Dec, runs W1–W4)

**Question:** H9 cost 198,307 tokens because the prompt told the agent to verify results. Does the v7 wording ("if the user added no request, say where the work stands and wait") stop that?
**Setup:** the prompt alone, no user request, sent with `codex exec --ephemeral -s read-only --json`, gpt-6.3-astra at medium. W1, W2: the H8 session with the v7 wording. W3: this project's own Claude session. W4: the H8 session with the v6.1 wording as a control.
**Result:** with v7 wording all three runs ran no command, answered in two sentences of where the work stood and stopped: 29,865–30,542 input tokens, 11,136 cached, 6–7 s, about 4.0 credits. With the v6.1 wording the agent read its memories, ran git and the GitLab CLI, tried the browser and took 32 s: 246,830 input tokens, about 8.7 credits.
**Decision:** the wording, not the method, caused H9's cost. With v7 wording a pasted prompt is now the cheapest first turn (about 4.0 credits against about 5.7 imported). The import still shows the earlier turns in Codex's sidebar; whether that is worth about 1.7 credits per handoff is a product decision.

## E16. Switching back and forth (21–22 Dec, chains A–C)

**Question:** when a user keeps switching between Claude and Codex, what does each switch cost in time and tokens, and does context survive?
**Setup:** a small Python project built over five hops, Claude → Codex → Claude → Codex → Claude. Each hop did real work and planted one fact (no numpy because there is no pip; Lan's exact 'empty input' message; unittest because CI has no pytest; sample variance because of STDEV.S; version 0.3.0 "Heron"). Hop 5 asked six questions without tools. Three chains ran in parallel: A opens a new session with the full prompt every hop; B opens a session the first time and later returns to it with only what happened elsewhere (a delta); C imports into Codex and prompts into Claude. `claude -p` with Sonnet and the user's settings; `codex exec` with gpt-6.3-astra at medium in a separate CODEX_HOME. Both CLIs report cumulative usage when a session is resumed, so each hop's own usage was computed from the difference.
**Result:** all three chains answered 6/6 and ended with passing tests. Building a prompt or delta took 5–40 ms, an import 0.4–3.2 s; agent time did not depend on the method. The prompt grew from 1,258 to 3,458 characters over four handoffs and stays under the 14,000 budget; deltas were 848–1,256. The handoff text is not what costs: a new session is. A new Claude session wrote 65,000–88,000 tokens to the cache (about $0.27–0.37; "Reply with OK." alone cost $0.35); a new Codex session left about 16,000 tokens uncached (about 4.9 credits per working hop, 6.2 when imported). Returning to the existing session with a delta cost $0.04–0.05 on Claude and 1.7 credits on Codex, 5–8 times less. Six minutes later both caches were still warm (Claude $0.016, Codex 0.31 credits for "Reply with OK."). After 65 minutes Claude wrote the whole 91,000-token context again, $0.37, as much as a new session; on a longer session it would cost more. A later run measured Codex: after more than an hour only its shared 9,472-token prefix was cached, and "Reply with OK." cost 5.5–5.6 credits against 3.2 in a new session. Claude after more than an hour cost $0.33. Probes timed from a warm-up: Claude after 30 minutes was partly cached ($0.17, about half a new session); Codex after 45 minutes was partly cached (4.24 credits, more than a new session); Codex after 20 minutes failed because the active account had no credits. The user was switching Codex accounts during these probes, and prompt caches are likely kept per account, so the Codex timings are uncertain.
**Decision:** a prompt in a new session is the one method every agent supports, and costs about the same however long the session is. Returning to the agent's earlier session with a delta is worth adding where an agent supports it, but only while its cache is verified warm: within 10 minutes of that session's last turn (6 minutes measured warm on both), on the same account. Otherwise a new session with the prompt is cheaper or equal.

## E17. Codex → Claude without a prompt (22 Dec)

**Question:** can the user open a Codex conversation in Claude and simply keep typing, with no handoff prompt?
**Survey:** `session-migrate`, `casr` and `resume-from` all convert a transcript into a new native session instead of a prompt; `resume-from` also trims it to a token budget. Claude Desktop accepts `claude://resume?session=<id>` and imports that CLI session. OpenCode has an official `opencode import <file>`. No official Antigravity importer was found; third-party tools write its database directly.
**Setup:** the Codex session of chain A, hop 4, written as Claude turns with the app's own excerpts. `claude -p --resume <file> --fork-session --session-id <id> "/rename <title>"` then makes Claude store the session itself. OpenCode was tried with a two-message file in a separate data folder.
**Result:** Claude stored a named session in 1.0 s with `--safe-mode --strict-mcp-config`, without a model call. The quiz scored 6/6 for $0.309, against $0.267 for the prompt; continuing the stored session by ID cost $0.274. Contextcrew can read the session and hand it on. OpenCode imported and listed its session. Claude reported all of its cache writes as one-hour entries.
**Follow-up (23 Dec):** Claude Desktop imported the stored session from the link (its log confirms it). The app's own code stored a real Codex conversation (137 MB, 159 messages) in 2.5 s as 44 turns. Asked for the goal, the latest result and the next step, Claude answered all three correctly without tools: $0.051 in safe mode, so not comparable with the costs above.
**Not tested:** how stable resuming from a file path is, which Claude's help does not document.
**Decision:** native turns replace the prompt in both directions; the prompt stays as the fallback (ADR 0012).

## E18. What Contextcrew costs while it runs (23 Dec)

**Question:** is the app light enough to stay in the menu bar all day?
**Setup:** the last published build (commit 0957771) and the new one, side by side on the same 271 local sessions, with one agent at work. The Sessions tab was open for 24 seconds of measured CPU time, then the window was closed for 32 seconds, which includes a refresh.
**Result:** the old build used 17.5% of a core with the list open and 19.1% with the window closed. A pulsing icon redrew the window without end, the closed window kept refreshing, and every refresh read every transcript. The build also ran without compiler optimization. The new build used 0.16% and 0.03%. A refresh takes 0.054 s of CPU instead of 2.34 s; the first one takes 1.7 s. Preparing a handoff from the two largest transcripts (198 and 154 MB) takes 2.0 and 1.2 s.
**Second run:** both builds were recorded every 2 s for 72 s from launch (`app-cpu-trace.csv`). The old build stayed near 18% with the window open and kept waking for refreshes after it closed; the new one returned to 0% after each scan.
**Memory, corrected:** a first single run suggested 283 → 101 MB of resident memory. Three launches per build did not confirm it: both builds peaked near 190 MB, because the first scan kept the start of every transcript until it ended. Freeing each one after reading brought the peak to 53 MB (median of 3).
**Stability check before 0.1.0:** 300 scans in a row and 40 at the same time kept memory flat (188 to 190 MB in the test tool, before the fix above). Of 203 real conversations, 164 could be handed over (median 0.04 s, slowest 1.8 s) and 39 were refused with a reason, such as a deleted folder. About 5,000 deliberately damaged transcripts caused no crash. Opening and closing the window 60 times left no leaks, and CPU time stood still afterwards. The check also found that a transcript that was unreadable for a moment stayed hidden until it changed; it is now read again.
**Claude usage, added after these measurements:** Claude Desktop’s own usage history was 20 hours old, 0% and 99% used where the account was at 50% and 17%. Contextcrew now runs Claude Code’s `/usage` when the window opens and on scheduled checks. One run took 2.1 s and 1.4 s of processor time in a separate process, with 0 tokens. The CPU figures above cover only Contextcrew itself.
**Decision:** no endless animation, no work while the window is closed, only changed transcripts are read again, each transcript is freed after reading, and release builds are optimized.

## E19. Same conversation, different Codex accounts (24 Dec)

**Question:** does a Codex conversation really continue after an account switch, or does it start over?
**Setup:** read only, on one Mac’s real Codex history. Transcripts do not name the account, but they record when the weekly limit resets, and that time differs per account. A second reset time that appears while the first window is still open means another account answered in the same conversation. Subagent runs, `codex exec` runs, forks and transcripts with more than one header were left out. Script: [account_switches.py](scripts/account_switches.py). The conversation in the figure is in `account-switches.csv`.
**Result:** of 16 main conversations that qualified, 7 continued under another account, with 22 account changes in total. 4 of them returned to an account used earlier. Separately, the app’s own check confirmed 6 saved sign-ins for 5 different accounts without changing them.
**Limits:** the account is inferred from the reset time, and the transcripts do not say which tool made each switch. No answers were graded. Claude is not covered: only one Claude account was available, so switching there has been tested with sample data only.
**Decision:** the README says "same conversation" for accounts and states that Claude switching is untested with two real accounts.

## Open questions

- Switch between two real Claude accounts and check that a Claude Code conversation resumes in both.

- Find where Codex and Claude caches expire between 10 and 45 minutes, on one fixed account; check whether a Codex account switch drops the cache.

- Repeat E15 on a session that ends mid-task, where "wait" competes with unfinished work.
- Codex's own limit for prompt links near 14,000 characters has not been tested.
- The first-request cost of a handoff to Claude (about 128,000–135,000 tokens in two handoffs) has not been broken down into connectors, skills and prompt.
- Measure how much turning off unused connectors saves on each client.
