#!/usr/bin/env python3
"""Summarize codex exec --json runs made by codex_ab.sh: tokens, tool calls, answer.

Usage: python3 -I ab_summary.py <results-dir>
"""
import glob, json, os, sys

folder = sys.argv[1]
print("run,prompt_chars,input_tokens,cached_input_tokens,output_tokens,reasoning_output_tokens,tool_calls")
answers = {}
for path in sorted(glob.glob(os.path.join(folder, "*.jsonl"))):
    name = os.path.basename(path)[:-6]
    usage, calls, answer = {}, 0, ""
    for line in open(path, errors="replace"):
        try:
            record = json.loads(line)
        except ValueError:
            continue
        item = record.get("item") or {}
        if record.get("type") == "turn.completed":
            usage = record["usage"]
        if record.get("type") == "item.completed" and item.get("type") in ("command_execution", "mcp_tool_call"):
            calls += 1
        if record.get("type") == "item.completed" and item.get("type") == "agent_message":
            answer = item.get("text", "")
    source = os.path.join(folder, name + ".in")
    chars = len(open(source, errors="replace").read()) if os.path.exists(source) else ""
    print(",".join(str(x) for x in (name, chars, usage.get("input_tokens"), usage.get("cached_input_tokens"),
                                     usage.get("output_tokens"), usage.get("reasoning_output_tokens"), calls)))
    answers[name] = answer
print()
for name, answer in answers.items():
    print(f"== {name}\n{answer}\n")
