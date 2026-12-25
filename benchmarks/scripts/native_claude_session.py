import json,os,sys,uuid,subprocess,glob,time
name,cmd,extra,ask=sys.argv[1],sys.argv[2],sys.argv[3].split(),sys.argv[4]
src=os.path.abspath(glob.glob('native/clean/*.jsonl')[0]); fork=str(uuid.uuid4()); t=time.time()
env={k:v for k,v in os.environ.items() if not k.startswith('CLAUDE')}
p=subprocess.run(['claude','-p','--output-format','json','--resume',src,'--fork-session','--session-id',fork]+extra+[cmd],input='',capture_output=True,text=True,cwd='A/repo',env=env,timeout=60)
o=json.loads(p.stdout) if p.stdout.startswith('{') else {}
s=[name,'secs %.1f'%(time.time()-t),'exit',p.returncode,p.stderr[:200],'cost',o.get('total_cost_usd'),repr(o.get('result'))[:150]]
fs=glob.glob(os.path.expanduser(f'~/.claude/projects/*/{fork}.jsonl')); s+=['stored',bool(fs),fork]
if fs:
    R=[json.loads(l) for l in open(fs[0])]
    s+=['\n  derived',[x for x in R if x['type']=='derived-from'],'titles',{x.get('customTitle') for x in R if x['type']=='custom-title'},'\n  tail',[(x['type'],str((x.get('message') or {}).get('content') or x.get('content'))[:110]) for x in R if x['type'] in('user','assistant','system')][-3:]]
    h=subprocess.run(['./hand','full','claude',os.path.expanduser('~/.claude'),fs[0],str(uuid.uuid4()),f'native/{name}.txt'],capture_output=True,text=True); s+=['\n  Contextcrew reads it:',h.stdout.strip() or h.stderr[:150]]
    if ask=='1':
        t=time.time(); q=json.loads(subprocess.run(['claude','-p','--model','sonnet','--output-format','json','--permission-mode','acceptEdits','--resume',fork],input='What should we do next? Answer in one sentence.',capture_output=True,text=True,cwd='A/repo',env=env,timeout=100).stdout)
        u=q['usage']; s+=['\n  CONTINUE secs %.1f'%(time.time()-t),'turns',q['num_turns'],'write',u['cache_creation_input_tokens'],'read',u['cache_read_input_tokens'],'$',q['total_cost_usd'],q['result'][:400]]
print(*s)
