# Ping-pong handoff chains (E16). Usage: python3 pingpong_run.py <A|B|C> <full|resume|import>
# Expects next to it: `hand` built from Contextcrew's sources plus PingpongHand.swift (with @main removed from
# Contextcrew.swift and transcriptMessages made internal), and `codexhome/`, a separate CODEX_HOME whose auth.json
# links to the real one. Claude children run with every CLAUDE* variable removed so they are not marked as subprocesses.
import json, os, subprocess, sys, time, glob, uuid
P = os.path.dirname(os.path.abspath(__file__))
CLI = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
CH = P + "/codexhome"
REQ = {
 1: "Create stats.py with mean(values) and median(values) using only the standard library. We decided against numpy because the target machine has no pip. Add type hints. Keep it short.",
 2: "Add mode(values) to stats.py. Lan from the review team wants empty input to raise ValueError with exactly the message 'empty input' in every function. Apply that.",
 3: "Add test_stats.py using unittest, not pytest, because the CI image has no pytest. Cover mean, median, mode and the empty-input error. Run the tests.",
 4: "Add variance(values). We first tried population variance but switched to sample variance (divide by n-1) because the finance team's spreadsheet uses STDEV.S. Add a test for it and run the tests. Also set __version__ = '0.3.0' in stats.py with the code name 'Heron' in a comment next to it.",
 5: "Without running tools or opening files, answer from this conversation only, in 6 numbered short lines; write 'unknown' if you do not know: 1. Why do we not use numpy? 2. Who asked for the empty-input rule, and what is the exact message? 3. Which test framework do we use, and why? 4. Which variance do we use, and why? 5. What version and code name are set? 6. Which function was added in the same step as the empty-input rule?",
}
def claude(prompt, cwd, resume=None):
    cmd = ["claude", "-p", "--model", "sonnet", "--output-format", "json", "--permission-mode", "acceptEdits",
           "--allowedTools", "Bash(python3:*)", "Bash(python3 *)"] + (["--resume", resume] if resume else [])
    t = time.time(); env = {k: v for k, v in os.environ.items() if not k.startswith("CLAUDE")}
    r = subprocess.run(cmd, input=prompt, capture_output=True, text=True, cwd=cwd, env=env); wall = time.time() - t
    o = json.loads(r.stdout); u = o.get("usage", {})
    f = glob.glob(os.path.expanduser(f"~/.claude/projects/*/{o['session_id']}.jsonl"))[0]
    return dict(agent="claude", session=o["session_id"], file=f, wall=round(wall,1), api_ms=o.get("duration_api_ms"), turns=o.get("num_turns"),
                input=u.get("input_tokens",0), cache_write=u.get("cache_creation_input_tokens",0), cache_read=u.get("cache_read_input_tokens",0),
                output=u.get("output_tokens",0), cost_usd=o.get("total_cost_usd"), reply=o.get("result",""))
def codex(prompt, cwd, resume=None):
    env = dict(os.environ, CODEX_HOME=CH)
    common = ["--json", "--skip-git-repo-check", "-m", "gpt-6.3-astra", "-c", 'model_reasoning_effort="medium"', "-c", 'sandbox_mode="workspace-write"']
    cmd = [CLI, "exec", "resume", resume] + common + ["-"] if resume else [CLI, "exec"] + common + ["-C", cwd, "-"]
    t = time.time(); r = subprocess.run(cmd, input=prompt, capture_output=True, text=True, cwd=cwd, env=env); wall = time.time() - t
    sid=None; usage={}; tools=0; msgs=[]
    for l in r.stdout.splitlines():
        if not l.startswith("{"): continue
        e = json.loads(l)
        if e.get("type") == "thread.started": sid = e.get("thread_id")
        if e.get("type") == "turn.completed": usage = e.get("usage", {})
        if e.get("type") in ("error", "turn.failed"): print("CODEX ERROR", l[:300], file=sys.stderr)
        it = e.get("item") or {}
        if e.get("type") == "item.completed":
            if it.get("type") in ("command_execution", "mcp_tool_call", "file_change", "web_search"): tools += 1
            if it.get("type") == "agent_message": msgs.append(it.get("text", ""))
    sid = sid or resume
    f = glob.glob(f"{CH}/sessions/**/*{sid}.jsonl", recursive=True)[0]
    return dict(agent="codex", session=sid, file=f, wall=round(wall,1), tools=tools, input=usage.get("input_tokens",0),
                cached=usage.get("cached_input_tokens",0), output=usage.get("output_tokens",0), reasoning=usage.get("reasoning_output_tokens",0), reply=msgs[-1] if msgs else "")
def hand(mode, prev, task, out):
    store = CH if prev["agent"] == "codex" else os.path.expanduser("~/.claude")
    t = time.time(); r = subprocess.run([P + "/hand", mode, prev["agent"], store, prev["file"], task, out], capture_output=True, text=True);
    if r.returncode: raise SystemExit(r.stderr)
    return r.stdout.strip(), round(time.time() - t, 3)

def chain(name, style):
    d = f"{P}/{name}"; repo = d + "/repo"; os.makedirs(repo, exist_ok=True)
    subprocess.run(["git", "init", "-q"], cwd=repo)
    task = str(uuid.uuid4()); log = []; sessions = {}
    prev = None
    for hop in range(1, 6):
        agent = "claude" if hop % 2 else "codex"
        run = claude if agent == "claude" else codex
        built, build_s, size = "", 0, 0
        if hop == 1:
            res = run(REQ[1], repo)
        elif style == "resume" and agent in sessions:
            out = f"{d}/hop{hop}-delta.txt"; built, build_s = hand("delta", prev, task, out)
            text = open(out).read(); size = len(text.encode("utf-16-le")) // 2
            res = run(text + "\n\nUser request:\n" + REQ[hop], repo, resume=sessions[agent])
        elif style == "import" and agent == "codex":
            out = f"{d}/hop{hop}-import"; built, build_s = hand("import", prev, task, CH)
            thread = built.split()[1]
            res = run(REQ[hop], repo, resume=thread)
        else:
            out = f"{d}/hop{hop}-prompt.txt"; built, build_s = hand("full", prev, task, out)
            text = open(out).read(); size = len(text.encode("utf-16-le")) // 2
            res = run(text + "\n\n" + REQ[hop], repo)
        sessions.setdefault(agent, res["session"])
        res.update(chain=name, hop=hop, handoff=("start" if hop == 1 else built), build_s=build_s, prompt_units=size)
        log.append(res); prev = res
        print(json.dumps({k: v for k, v in res.items() if k not in ("reply", "file")}), flush=True)
        json.dump(log, open(f"{d}/log.json", "w"), indent=1)
    t = subprocess.run(["python3", "-m", "unittest", "-q"], cwd=repo, capture_output=True, text=True)
    print(name, "final tests:", t.stderr.strip().splitlines()[-1:] , flush=True)
    print(name, "QUIZ:", log[-1]["reply"], flush=True)

if __name__ == "__main__":
    chain(sys.argv[1], sys.argv[2])
