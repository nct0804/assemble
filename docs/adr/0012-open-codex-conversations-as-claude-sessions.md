# Open Codex conversations as Claude sessions

**Open in Claude** no longer prepares a prompt the user has to send. Contextcrew writes the excerpts as a short Claude Code transcript in a private temporary folder. It then runs `claude -p --resume <file> --fork-session --session-id <new id> "/rename <title>"` in the conversation’s folder, and opens `claude://resume?session=<new id>`. Claude Desktop imports the session and shows the excerpts as earlier turns. The temporary folder is deleted.

Claude Code stores the session itself, so Contextcrew never writes into `~/.claude`. `/rename` is a command Claude Code runs locally: no model is called and nothing is charged. Safe mode leaves out the user’s hooks, plugins and connectors. Contextcrew uses the Claude Code that Claude Desktop downloads, then one the user installed.

The excerpts are the same as for Codex imports (ADR 0011) and stay below 14,000 characters. A title keeps only its last source, such as “(from Codex)”. When the conversation is handed on again, the stored `/rename` command marks where the excerpts end.

On 2026-12-23 a 137 MB Codex conversation with 159 messages was stored in 2.5 seconds. Claude then named its goal, latest result and next step correctly from the excerpts.

Resuming from a file path and the `claude://resume` link are not documented by Anthropic and may change. If Claude Code is missing, fails, stores nothing or takes longer than 20 seconds, Contextcrew prepares the prompt as before. It cannot tell whether Claude Desktop accepts the link afterwards.
