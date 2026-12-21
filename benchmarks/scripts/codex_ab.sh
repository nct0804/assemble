#!/bin/sh
# Prompt-size A/B test for Codex: how much does each handoff variant cost, and can the
# receiving agent still answer questions about the earlier conversation?
#
# Usage: sh codex_ab.sh <variants-dir> <questions.txt> [notes.md]
#   <variants-dir>  one file per variant, e.g. p14000.txt, p6000.txt (the handoff text)
#   <questions.txt> questions with known answers, appended to every variant
#   [notes.md]      optional full export, copied into the work folder for pointer variants
#
# Every run is ephemeral and read only (-s read-only, --ephemeral), so nothing is saved
# to ~/.codex and the agent cannot change files. Runs use the default model in
# ~/.codex/config.toml: record it with your results. Grade the answers by hand.
set -eu
variants=$1 questions=$2 notes=${3:-}
out=${OUT:-ab-results}
mkdir -p "$out/work"
[ -n "$notes" ] && cp "$notes" "$out/work/notes.md"
printf 'Reply with OK.\n' > "$out/base.in"
for file in "$variants"/*; do
  name=$(basename "$file" .txt)
  cat "$file" "$questions" > "$out/$name.in"
done
for input in "$out"/*.in; do
  name=$(basename "$input" .in)
  codex exec --ephemeral --skip-git-repo-check -s read-only -C "$out/work" --json - \
    < "$input" > "$out/$name.jsonl" 2> "$out/$name.err" &
done
codex exec --ephemeral --ignore-user-config --skip-git-repo-check -s read-only -C "$out/work" --json - \
  < "$out/base.in" > "$out/base-no-config.jsonl" 2> "$out/base-no-config.err" &
wait
python3 -I "$(dirname "$0")/ab_summary.py" "$out"
