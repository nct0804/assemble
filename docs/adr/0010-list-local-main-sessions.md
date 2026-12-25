# List only local sessions the user worked in

The Sessions tab lists conversations stored on this Mac that the user took part in directly. Chat conversations in ChatGPT and Claude stay out of scope: each service keeps them under the signed-in account, and reading them would need separate access per account. Subagent runs, Codex Guardian reviews and unattended `codex exec` runs are left out because the user never worked in them.

Codex compresses transcripts it has not used for a while to `.jsonl.zst`. These are still main sessions and belong in the list. macOS has no built-in decoder for this format, so Contextcrew asks the Codex server bundled with Codex Desktop instead of shipping a decoder:

- `thread/list` supplies the session’s workspace and title. Codex returns interactive sessions by default, so a compressed file that it does not list stays hidden.
- `thread/turns/list` supplies the first request and the latest turns for a handoff, without loading the whole conversation.

Transcripts that are not compressed are still read directly, so recent sessions do not depend on the server. If it is unavailable, Contextcrew keeps those sessions and says that older ones could not be read.

On 2026-12-16 a read-only check with Codex 0.178.0-alpha.5 found 57 compressed main conversations on one Mac. Codex listed 55 of them. The other two were a `codex exec` run and a conversation that Codex no longer lists. The check changed no transcript file.
