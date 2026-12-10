import gzip,json,sys,collections,pathlib,re
def load(p): return [json.loads(l) for l in (gzip.open(p,'rt') if str(p).endswith('.gz') else open(p)) if l.strip()]
def key(r): return (min(r['meals'],16),r['tiers'],r['done'],r['reclaim'],r['air_unlock'])
def gaps(rows):
    post=[r for r in rows if r['sealed'] and not r['ended']]
    if not post: return [],post
    last=post[0]; best=key(last); out=[]
    for r in post[1:]:
        k=key(r)
        if any(a>b for a,b in zip(k,best)):
            out.append((last,r)); last=r
        best=tuple(max(a,b) for a,b in zip(k,best))
    out.append((last,post[-1]))
    return out,post
def dur(rows,a,b,f):
    d=collections.defaultdict(float)
    for r,nr in zip(rows,rows[1:]):
        if r['t']>=a-1e-6 and nr['t']<=b+1e-6: d[f(r)]+=nr['t']-r['t']
    return sorted(d.items(),key=lambda kv:-kv[1])
verbose='-v' in sys.argv
summary=[]
for p in sorted(pathlib.Path(sys.argv[1]).glob('*follow.log.jsonl*')):
    rows=load(p); gs,post=gaps(rows)
    if not post: print(p.name,'never sealed'); continue
    stock=next((r['t'] for r in post if r['air_unlock']),None)
    end=[l for l in open(str(p).replace('.gz','')[:-6]) if ' END ' in l]
    pre=[(a,b) for a,b in gs if b['t']-a['t']>=10-1e-7 and not a['air_unlock']]
    postS=[(a,b) for a,b in gs if b['t']-a['t']>=10-1e-7 and a['air_unlock']]
    lp=max([b['t']-a['t'] for a,b in pre],default=0)
    airdone=next((r['t'] for r in post if any(x['kind']==6 and x['complete'] and x['powered'] and not x['core'] for x in r['buildings'])),None) if False else None
    m=re.search(r'(\w+)_(\d+)_follow',p.name)
    print(f"\nRUN {p.name} seal={post[0]['t']:.1f} stock={stock} pre>=10: n={len(pre)} total={sum(b['t']-a['t'] for a,b in pre):.1f} longest={lp:.1f} post>=10 n={len(postS)} longest={max([b['t']-a['t'] for a,b in postS],default=0):.1f} final_salv={post[-1]['salvage']} bunks_end={post[-1].get('bunks')}")
    print(' END',end[-1].split('|')[1].strip() if end else '?')
    nx=dur(rows,post[0]['t'],post[-1]['t'],lambda r:re.sub(r'\d+:\d\d','MM:SS',r['next']))
    print(' post-seal Next top:',[(k,round(v,1)) for k,v in nx[:6]])
    for a,b in pre+postS:
        cut=[r for r in rows if a['t']-1e-6<=r['t']<b['t']-1e-6]
        print(f"  GAP {a['t']:.1f}->{b['t']:.1f} ({b['t']-a['t']:.1f}) {'POST' if a['air_unlock'] else 'pre'} salv {min(r['salvage'] for r in cut)}-{max(r['salvage'] for r in cut)} meals {a['meals']}->{b['meals']} o2 {a['oxygen']:.0f}->{b['oxygen']:.0f} key {key(a)}->{key(b)} bunks {a.get('bunks')} pw {a['power_supply']}/{a['power_demand']}")
        for k,v in dur(rows,a['t'],b['t'],lambda r:re.sub(r'\d+:\d\d','MM:SS',r['next']))[:4]: print('    N',round(v,1),k)
        for k,v in dur(rows,a['t'],b['t'],lambda r:r['also'])[:2]: print('    A',round(v,1),k)
        if verbose:
            fits=dur(rows,a['t'],b['t'],lambda r:tuple(f['name'] for f in r['fits']))
            print('    fits',[(k,round(v,1)) for k,v in fits[:3]])
            print('    bld',[(v['name'],v['complete'],v['powered'],v['tier']) for v in a['buildings']])
            print('    res',[(v['name'],v['state'],round(v['rest']),round(v['mood'])) for v in a['residents']])
