#!/usr/bin/env python3
"""Token use of Codex conversations that came from a Contextcrew handoff. Read only.

Covers both delivery methods: a prefilled prompt (first user message carries the
task reference) and an imported conversation (first user message starts with
"[Contextcrew imported", or "[Assemble imported" or "[Switchin imported" from builds
under the earlier names). Prints one CSV row per conversation with sizes and token
counts only, never message text.

Usage: python3 -I handoff_threads.py > handoffs.csv
"""
import csv, glob, json, os, sys
from datetime import datetime

MARKER = "Switchin task reference"
IMPORTED = ("[Contextcrew imported", "[Assemble imported", "[Switchin imported")


def text_of(payload):
    return "".join(part.get("text", "") for part in payload.get("content", []) if isinstance(part, dict))


def summarize(path):
    row = {"method": None, "chars": 0, "model": None, "first_request_input": None,
           "first_turn_input": None, "first_turn_cached": None, "first_turn_tool_calls": 0,
           "first_turn_seconds": None, "started": None}
    calls, usage, began, done = 0, None, None, False
    for line in open(path, errors="replace"):
        try:
            record = json.loads(line)
        except ValueError:
            continue
        payload = record.get("payload") or {}
        kind = payload.get("type")
        if record.get("type") == "session_meta" and "subagent" in json.dumps(payload.get("source")):
            return None  # subagents and Codex's own review threads
        if record.get("type") == "turn_context":
            row["model"] = row["model"] or payload.get("model")
        if row["method"] is None and kind == "message" and payload.get("role") == "user":
            text = text_of(payload)
            if text.lstrip().startswith(IMPORTED):
                row["method"], row["started"] = "import", record.get("timestamp")
            elif MARKER in text:
                row["method"], row["chars"], row["started"] = "prompt", len(text), record.get("timestamp")
        if row["method"] == "import" and kind == "message" and payload.get("role") == "user":
            row["chars"] += len(text_of(payload))
        if done:
            continue
        if kind == "task_started":
            began = record.get("timestamp")  # start of the turn the next task_complete ends
        if kind in ("function_call", "custom_tool_call", "local_shell_call"):
            calls += 1
        if kind == "token_count" and payload.get("info"):
            last = payload["info"]["last_token_usage"]["input_tokens"]
            if last:  # an import is recorded as a turn with no tokens
                usage = payload["info"]["total_token_usage"]
                if row["first_request_input"] is None:
                    row["first_request_input"] = last
        if kind == "task_complete" and row["method"] and usage:
            row["first_turn_input"] = usage["input_tokens"]
            row["first_turn_cached"] = usage.get("cached_input_tokens", 0)
            row["first_turn_tool_calls"] = calls
            if began:
                start = datetime.fromisoformat(began.replace("Z", "+00:00"))
                end = datetime.fromisoformat(record["timestamp"].replace("Z", "+00:00"))
                row["first_turn_seconds"] = round((end - start).total_seconds())
            done = True
    return row if row["method"] else None


if __name__ == "__main__":
    out = csv.writer(sys.stdout)
    fields = ["started", "method", "chars", "model", "first_request_input", "first_turn_input",
              "first_turn_cached", "first_turn_tool_calls", "first_turn_seconds"]
    out.writerow(fields)
    for path in sorted(glob.glob(os.path.expanduser("~/.codex/sessions/**/*.jsonl"), recursive=True)):
        row = summarize(path)
        if row:
            out.writerow([row[f] for f in fields])
