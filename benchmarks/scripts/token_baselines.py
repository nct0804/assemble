#!/usr/bin/env python3
"""Token baselines from local Claude Code and Codex transcripts. Read only.

Prints aggregate numbers only, never conversation text:
- Claude Code: context of the first request (input + cache write + cache read),
  split into sessions that started from a Contextcrew handoff and plain sessions;
  context rewritten when a session is resumed after a pause of more than 3 hours.
- Codex: input tokens of the first model request, handoff vs plain sessions.

Usage: python3 -I token_baselines.py [--pause-hours 3] [--json]
"""
import argparse, datetime as dt, glob, json, os, statistics as st

MARKER = "Switchin task reference"  # line Contextcrew appends to every handoff


def when(stamp):
    return dt.datetime.fromisoformat(stamp.replace("Z", "+00:00"))


def pct(values, p):
    values = sorted(values)
    return values[min(len(values) - 1, int(len(values) * p))] if values else None


def describe(values):
    return {"n": len(values), "median": st.median(values) if values else None, "p90": pct(values, 0.9)}


def claude(pause_hours):
    first = {"handoff": [], "plain": []}
    resumed = []
    for path in glob.glob(os.path.expanduser("~/.claude/projects/*/*.jsonl")):
        handoff, previous, seen, opening = None, None, set(), None
        for line in open(path, errors="replace"):
            try:
                record = json.loads(line)
            except ValueError:
                continue
            if record.get("isSidechain"):
                continue
            if record.get("type") == "user" and handoff is None:
                content = record.get("message", {}).get("content")
                text = content if isinstance(content, str) else json.dumps(content)
                if text:
                    handoff = MARKER in text
            if record.get("type") != "assistant":
                continue
            message = record["message"]
            usage = message.get("usage") or {}
            if not usage or message.get("id") in seen:
                continue
            seen.add(message.get("id"))
            write = usage.get("cache_creation_input_tokens", 0)
            read = usage.get("cache_read_input_tokens", 0)
            context = write + read + usage.get("input_tokens", 0)
            if not context:
                continue
            opening = opening or (context, write, read)
            moment = when(record["timestamp"])
            if previous and (moment - previous).total_seconds() > pause_hours * 3600:
                resumed.append((context, write))
            previous = moment
        if opening and handoff is not None:
            first["handoff" if handoff else "plain"].append(opening)
    return {
        "first_context": {k: describe([x[0] for x in v]) for k, v in first.items()},
        "first_cache_write": {k: describe([x[1] for x in v]) for k, v in first.items()},
        "first_cache_read": {k: describe([x[2] for x in v]) for k, v in first.items()},
        "resume_context": describe([x[0] for x in resumed]),
        "resume_rewritten": describe([x[1] for x in resumed]),
    }


def codex():
    first = {"handoff": [], "plain": []}
    for path in glob.glob(os.path.expanduser("~/.codex/sessions/**/*.jsonl"), recursive=True):
        handoff, opening, subagent = False, None, False
        for line in open(path, errors="replace"):
            if MARKER in line and '"user' in line:
                handoff = True
            if '"token_count"' not in line:
                if '"subagent"' in line[:3000]:
                    subagent = True
                continue
            try:
                info = json.loads(line)["payload"].get("info")
            except (ValueError, KeyError, AttributeError):
                continue
            if info and opening is None:
                opening = info["last_token_usage"]["input_tokens"]
        if opening and not subagent:
            first["handoff" if handoff else "plain"].append(opening)
    return {"first_request_input": {k: describe(v) for k, v in first.items()}}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--pause-hours", type=float, default=3)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    result = {"measured_on": dt.date.today().isoformat(), "claude": claude(args.pause_hours), "codex": codex()}
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        for client in ("claude", "codex"):
            for metric, groups in result[client].items():
                if "n" in groups:
                    print(client, metric, groups)
                else:
                    for group, values in groups.items():
                        print(client, metric, group, values)
