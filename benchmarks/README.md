# Handoff benchmarks

What does it cost to hand a coding conversation from one agent to another, and how much of the conversation survives? This folder holds every measurement taken while building Contextcrew's handoffs between Claude Code and Codex, from 16 to 24 December 2026: token counts, A/B runs, live handoffs, transcript surveys and timings. It also holds the scripts that produced them, so you can rerun them on your own sessions.

All numbers come from one Mac and its real local sessions. Most comparisons are single runs. Read them as direction, not as statistics. See [Limits](#limits).

## The results in pictures

Every chart is drawn from the files in [data](data) by [charts.py](scripts/charts.py).

### How each test worked

```mermaid
flowchart LR
    A[A real conversation] --> B[Hand it over<br>in different ways]
    B --> C[Ask the next agent<br>six questions]
    C --> D[Compare with<br>the original]
    C --> E[Read tokens from<br>its own records]
    D --> F[Keep the best way<br>in Contextcrew]
    E --> F
```

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/memory-dark.svg">
  <img src="../docs/charts/memory-light.svg" width="100%" alt="Right answers out of six and tokens added. Contextcrew: 6 and 3,698. Shared notes file: 6 and 33,704. Short, told to read a file: 6 and 31,236. Shorter handoff: 3 and 1,652. Short, file mentioned: 1 and 1,054.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/cost-dark.svg">
  <img src="../docs/charts/cost-light.svg" width="100%" alt="Tokens used before you ask: 30,542 with Contextcrew, 246,830 with an earlier wording that ran 6 commands. Tokens stored again after a 3-hour break: 72,654 for a new handoff, 206,921 for a typical long session, 623,604 or more for one in ten.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/price-dark.svg">
  <img src="../docs/charts/price-light.svg" width="100%" alt="First turn in Codex: 6.2 credits ready to use, 4.9 pasted. In Claude: $0.31 ready to use, $0.27 pasted. Conversation size: 3,301 tokens with Contextcrew, 205,317 for everything.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/away-dark.svg">
  <img src="../docs/charts/away-light.svg" width="100%" alt="Claude Code: $0.02 after 6 minutes, $0.37 after an hour, $0.35 for a new session. Codex: 0.3, 5.6 and 3.2 credits.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/idle-dark.svg">
  <img src="../docs/charts/idle-light.svg" width="100%" alt="Processor use over 72 seconds. Last build: 17.45% of a core open, 19.12% closed, 190 MB of memory at peak. This release: 0.16% open, 0.03% closed, 53 MB.">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../docs/charts/relay-dark.svg">
  <img src="../docs/charts/relay-light.svg" width="100%" alt="One real Codex conversation over 28 hours. The account changed seven times between accounts A, B and C, in the order A, B, C, A, B, C, B, C, while the conversation stayed the same.">
</picture>

## Key findings

1. **The handoff text is rarely the expensive part.** One Codex turn that only says "Reply with OK." costs 24,968 input tokens with the user's connectors and skills loaded, and 20,614 without them. The 14,000-character handoff prompt adds about 3,700 tokens on top. On the Claude side, the median first request of a plain session already carries 91,408 tokens of context.
2. **What the prompt tells the agent to do matters more than how long it is.** The same long conversation handed to Codex as a prompt cost 198,307 input tokens in its first turn. Two sentences asked the agent to verify results and find the branch, so it read its memories, ran git and opened the issue tracker before the user asked anything. Imported as earlier turns, it cost 28,612 tokens, ran no command and answered the same six questions correctly (H9 and H10 in [live-handoffs.csv](data/live-handoffs.csv)). With the v7 wording ("say where the work stands and wait"), the same prompt cost 30,542 tokens and ran nothing; the old wording cost 246,830 in the same test (E15 in [EXPERIMENTS.md](EXPERIMENTS.md), [codex-first-turn-repeats.csv](data/codex-first-turn-repeats.csv)).
3. **14,000 characters is the useful size.** At that budget Codex answered 6 of 6 questions about the earlier conversation. Cut to 6,000 characters, it saved about 2,000 tokens and dropped to 3 of 6 (runs A and B).
4. **A shared handoff file costs more than a prompt.** Pointing the agent at the full notes in a Markdown file scored 6 of 6 too, but added 31,000 to 34,000 tokens because the agent spent a tool call reading it. With weaker wording the agent never opened the file and scored 1 of 6 (runs C, C2 and D).
5. **When switching back and forth, opening a new session is the cost, not the handoff text.** A new Claude session costs 65,000–88,000 tokens of cache writes and a new Codex session about 16,000 uncached tokens, while the prompt is under 1,000 tokens. Returning to the agent's earlier session with only what changed cost 5–8 times less while its cache was warm (6 minutes later on both agents), and as much as or more than a new session after an hour (E16, [pingpong-chains.csv](data/pingpong-chains.csv)).
6. **Resuming a long session is the real token sink.** When a Claude Code session resumes after more than 3 hours, the cache has expired. The median resume rewrote 206,921 tokens and the 90th percentile 623,604 (93 resumes). Starting a fresh session from a trimmed handoff avoids that.
7. **Full imports are not free.** Codex's importer estimated 205,317 tokens for one whole 113-turn Claude session, against 3,301 tokens for the trimmed version. Tools that "import everything" still send all of it to the model when you write the next message.
8. **Claude's compaction summaries are worth carrying; Codex's cannot be read.** 39 of 173 Claude transcripts had a plain-text summary of 7,900 to 24,600 characters. Adding it let the receiving agent answer questions about mid-session decisions that the excerpts alone could not (H8 → H9). 62 of 249 Codex rollouts were compacted, but Codex stores the summary encrypted.

9. **A conversation can open ready to use in both directions.** Claude Code stored a trimmed 137 MB Codex conversation in 2.5 seconds without calling a model, and Claude Desktop opened it as earlier turns. It scored 6 of 6 on the same quiz as the prompt, for $0.31 instead of $0.27 (E17).
10. **The app itself had to get lighter.** Its closed window used 19% of a processor core. It now uses 0.03% (E18, [performance.csv](data/performance.csv), [app-cpu-trace.csv](data/app-cpu-trace.csv)).
11. **A Codex conversation continues across accounts.** 7 of 16 real conversations had continued under another account, and 4 returned to an earlier one (E19). This is not yet tested with two real Claude accounts.

## What changed because of the measurements

| Version | Change | Evidence |
| --- | --- | --- |
| v1 → v2 | The opening no longer assumes an unfinished coding task | Codex asked "which coding task?" (H2, H3); fixed in H4 |
| v2 → v3 | The latest message gets 5,500 characters instead of 850 | 84 of 140 sessions had lost part of the final answer |
| v3 → v4 | Read the whole transcript, keep earlier user requests, drop progress updates | Reading 512 KB at each end missed messages in 31 of 129 sessions over 1 MB (H5) |
| v4 → v5 | Carry only messages the user wrote | Pasted prompts and compaction headers were passed off as requests (H6) |
| v5 → v6 | Carry Claude's compact summary; keep short answers next to their question | 39 of 60 carried requests were 30 characters or less, like "Yes, both" (H8) |
| v6 → v7 | Claude → Codex goes through Codex's importer; no verify-first instruction | 198,307 vs 28,612 tokens for the same 6/6 (H9, H10) |
| v7 → 0.1.0 | Codex → Claude opens as a native session too | 6/6 without a prompt to send (E17) |

Per-version limits and real-data sweeps are in [prompt-policy-versions.csv](data/prompt-policy-versions.csv).

## Prompt-size A/B on Codex

One long Claude Code session (113 user turns, compacted) was handed to Codex in several forms. Each run asked the same six questions whose answers are known from the source conversation: how the user wants separate tasks run, a design decision made mid-session, a failed merge and what was done instead, what blocks three stories, when a record gets updated, and what the user's final "Yes, both" approved.

| Run | Handoff | Input tokens | Added to base | Tool calls | Correct |
| --- | --- | ---: | ---: | ---: | ---: |
| Z | "Reply with OK." | 24,968 | — | 0 | — |
| A | Contextcrew prompt, 13,742 characters | 28,666 | +3,698 | 0 | 6/6 |
| B | Prompt cut to 5,854 characters | 26,620 | +1,652 | 0 | 3/6 |
| B2 | 5,854 characters + strong pointer to notes | 26,664 | +1,696 | 0 | 3/6 |
| C | 3,403 characters + weak pointer to notes | 26,022 | +1,054 | 0 | 1/6 |
| C2 | 3,403 characters + strong pointer to notes | 56,204 | +31,236 | 1 | 6/6 |
| D | Pointer to notes only | 58,672 | +33,704 | 1 | 6/6 |

Runs used `codex exec --ephemeral -s read-only --json` with the default model in `~/.codex/config.toml`, which the output does not record. Full columns are in [codex-prompt-size-ab.csv](data/codex-prompt-size-ab.csv).

## Live handoffs

Eleven handoffs between the real Claude Desktop and Codex Desktop apps. Ten went through Contextcrew's buttons; H10 was imported by a test script that calls the same Codex importer. The user sent each first message, and the replies were checked against the source conversation. Token counts come from the receiving transcript.

| | Prompt pasted (H9) | Conversation imported (H10) |
| --- | ---: | ---: |
| Correct answers | 6/6 | 6/6 |
| Commands run on its own | 4 | 0 |
| Input tokens, first turn | 198,307 (157,890 cached) | 28,612 |
| First request alone | 31,491 | 28,612 |
| Time to answer | 31 s | 6 s |

The two runs used different models (gpt-6.2-sol and gpt-6.3-astra). The first request alone is comparable: about 31,500 against 28,600 tokens. The gap comes from the turns the agent started by itself. The other nine handoffs and what each one revealed are in [live-handoffs.csv](data/live-handoffs.csv).

## Data files

| File | Contents |
| --- | --- |
| [codex-prompt-size-ab.csv](data/codex-prompt-size-ab.csv) | The eight A/B runs above, with output and reasoning tokens and grading notes |
| [pingpong-chains.csv](data/pingpong-chains.csv) | Three five-hop Claude ↔ Codex chains (new session, return with a delta, import) and the native Codex → Claude runs, with per-hop tokens, cost, time and the cold-cache probes |
| [codex-first-turn-repeats.csv](data/codex-first-turn-repeats.csv) | Repeated prompt-vs-import pairs (E14) and the waiting test (E15), with an estimated credit cost per run |
| [account-switches.csv](data/account-switches.csv) | One real Codex conversation that moved between three accounts, without names or text (E19) |
| [live-handoffs.csv](data/live-handoffs.csv) | Eleven live handoffs: direction, method, prompt version, sizes, tokens, tool calls, time, outcome, finding |
| [prompt-policy-versions.csv](data/prompt-policy-versions.csv) | Excerpt limits per prompt version and what each real-data sweep found |
| [token-baselines.csv](data/token-baselines.csv) | Fixed costs, first-request context, resume costs, session sizes, compaction counts, limits |
| [session-corpus.csv](data/session-corpus.csv) | How many local sessions of each kind exist, and which ones the Sessions tab shows |
| [performance.csv](data/performance.csv) | Scan, read and import timings, and the app’s CPU and memory use |
| [external-references.csv](data/external-references.csv) | Reports from Reddit, Codex documentation and Paseo's source, with what was checked here |
| [EXPERIMENTS.md](EXPERIMENTS.md) | Every experiment in order: question, setup, result, decision |

Token columns use each client's own counts. Codex reports `input_tokens`, which includes `cached_input_tokens`. For Claude Code, "context" is `input_tokens + cache_creation_input_tokens + cache_read_input_tokens` of one request. Character counts are Swift UTF-16 units, which equal characters for most text.

## Reproduce on your own sessions

The scripts only read `~/.claude/projects` and `~/.codex/sessions` and print aggregates, never message text. Run them with Python 3 in isolated mode:

```sh
python3 -I benchmarks/scripts/token_baselines.py        # fixed costs, first request, resume after a pause
python3 -I benchmarks/scripts/session_sizes.py          # size of long Claude sessions, text vs tool output
python3 -I benchmarks/scripts/handoff_threads.py        # Codex conversations that came from a Contextcrew handoff
python3 -I benchmarks/scripts/account_switches.py       # Codex conversations continued under another account
```

To repeat the prompt-size A/B with your own conversation, put each handoff variant in a folder, write questions whose answers you know, and run:

```sh
sh benchmarks/scripts/codex_ab.sh variants/ questions.txt notes.md
```

Each run is ephemeral and read only, and costs about 25,000 to 60,000 Codex input tokens. Grade the answers by hand against the source conversation.

## Limits

- **Single runs.** Most A/B variants and each live handoff ran once. Model sampling alone can move a score by a question.
- **Mixed models.** Live handoffs span gpt-6.1-terra, gpt-6.2-sol and gpt-6.3-astra; the A/B runs used the configured default, which was not recorded. Claude models were not recorded either.
- **Caching.** Codex counts cached tokens inside `input_tokens`. Cached tokens are cheaper and may count differently against plan limits.
- **One machine.** Baselines depend on which connectors, skills and memories are loaded. The 4,354-token difference between runs Z and Z2 is this machine's user config.
- **Estimates.** Import sizes of 205,317, 289,244 and 3,301 tokens are Codex's own estimates, not measured turns.
- **Private source.** The six questions and the source conversation belong to a private project, so only the scores are published.
- **External reports.** The Reddit figures were not reproduced here.

## Privacy

Published files contain numbers, sizes and generic descriptions only. Prompts, transcripts, questions, answers, file paths and thread IDs stay in `benchmarks/private/`, which `.gitignore` excludes. Do not move anything from there into a commit.
