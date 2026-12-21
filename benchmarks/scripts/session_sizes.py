#!/usr/bin/env python3
"""How big long Claude Code sessions are, and how much of that is tool output. Read only.

For sessions with at least --min-turns user turns, prints medians and p90 of:
conversation text, tool input and output, both since the last compaction, and the
context size of the last request. Prints aggregates only.

Usage: python3 -I session_sizes.py [--min-turns 10]
"""
import argparse, glob, json, os, statistics as st


def block_size(block):
    kind = block.get("type")
    if kind == "text":
        return "text", len(block.get("text", ""))
    if kind == "tool_use":
        return "tool", len(json.dumps(block.get("input"), ensure_ascii=False))
    if kind == "tool_result":
        content = block.get("content")
        if isinstance(content, str):
            return "tool", len(content)
        return "tool", sum(len(part.get("text", "")) for part in content or [] if isinstance(part, dict))
    return None, 0


def measure(path):
    total = {"text": 0, "tool": 0}
    since = {"text": 0, "tool": 0}
    turns, last_context = 0, 0
    for line in open(path, errors="replace"):
        try:
            record = json.loads(line)
        except ValueError:
            continue
        if record.get("isSidechain"):
            continue
        if record.get("isCompactSummary"):
            since = {"text": 0, "tool": 0}
        if record.get("type") not in ("user", "assistant"):
            continue
        content = record["message"].get("content")
        if isinstance(content, str):
            content = [{"type": "text", "text": content}]
        for block in content or []:
            kind, size = block_size(block)
            if kind:
                total[kind] += size
                since[kind] += size
                turns += kind == "text" and record["type"] == "user"
        usage = record["message"].get("usage") or {}
        context = sum(usage.get(k, 0) for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"))
        last_context = context or last_context
    return turns, total, since, last_context


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--min-turns", type=int, default=10)
    args = parser.parse_args()
    rows = []
    for path in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
        turns, total, since, last = measure(path)
        if turns >= args.min_turns:
            rows.append((total["text"], total["tool"], since["text"], since["tool"], last))
    print("sessions", len(rows))
    names = ("text chars", "tool chars", "text chars since compaction", "tool chars since compaction", "last context tokens")
    for index, name in enumerate(names):
        values = sorted(row[index] for row in rows)
        if values:
            print(f"{name}: median {int(st.median(values))}, p90 {values[int(len(values) * 0.9)]}")
