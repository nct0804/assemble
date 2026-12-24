"""Finds Codex conversations that were continued under another account.

Reads ~/.codex/sessions and prints counts only. Transcripts do not name the
account, but Codex records when its weekly limit resets, and that time differs
per account. A second reset time that appears while the first window is still
open means another account answered in the same conversation.
"""
import datetime, glob, json, os

WEEK, TOLERANCE = 10080, 1800  # minutes, seconds

def read(path):
    """Returns (is a main conversation, reset times in order)."""
    main, metas, windows = True, 0, []
    for line in open(path, errors="ignore"):
        if '"session_meta"' not in line and '"rate_limits"' not in line:
            continue
        try:
            record = json.loads(line)
        except ValueError:
            continue
        payload = record.get("payload") or {}
        if record.get("type") == "session_meta":
            metas += 1
            main = main and isinstance(payload.get("source"), str) and payload["source"] != "exec" \
                and not payload.get("forked_from_id")
            continue
        limits = payload.get("rate_limits") or {}
        for window in (limits.get("primary"), limits.get("secondary")):
            if window and window.get("window_minutes") == WEEK and window.get("resets_at"):
                time = datetime.datetime.fromisoformat(record["timestamp"].replace("Z", "+00:00")).timestamp()
                if not windows or abs(windows[-1][1] - window["resets_at"]) > TOLERANCE:
                    windows.append((time, window["resets_at"]))
    return main and metas == 1, windows

checked = switched = returned = changes = 0
for path in glob.glob(os.path.expanduser("~/.codex/sessions/**/*.jsonl"), recursive=True):
    main, windows = read(path)
    if not main or not windows:
        continue
    checked += 1
    # A plain weekly reset starts a new window only after the old one ended.
    count = sum(old[1] - new[0] > 3600 for old, new in zip(windows, windows[1:]))
    changes += count
    switched += count > 0
    resets = [reset for _, reset in windows]
    returned += any(abs(resets[i] - resets[j]) <= TOLERANCE for i in range(2, len(resets)) for j in range(i - 1))
print(f"{checked} main conversations with limits recorded")
print(f"{switched} continued under another account, {changes} account changes")
print(f"{returned} returned to an earlier account (A, B, A)")
