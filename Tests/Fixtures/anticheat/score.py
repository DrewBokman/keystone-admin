# Where the numbers of Features/AntiCheat/Server/AntiCheat/Score.luau come from: how high cheaters and honest players get.
#   python3 Tests/Fixtures/anticheat/score.py
import random
# add = weight*strength*max(0.2, 0.6^n) ; n halves per 60 s; points halve per half-life; family cap
def run(streams, secs, cap=60, half=180, seed=0):
    r=random.Random(seed); ev=[]
    for name,(w,first,gap,poisson) in streams.items():
        t=first
        while t<secs:
            ev.append((t,name,w)); t+= r.expovariate(1/gap) if poisson else gap
    ev.sort(); P=0;last=0;n={};nt={};peak=0;t30=None;cnt=0;ints=0
    for t,name,w in ev:
        P*=.5**((t-last)/half); last=t
        k=n.get(name,0)*.5**((t-nt.get(name,t))/60)
        P=min(cap,P+w*max(0.2,.6**k)); n[name]=k+1; nt[name]=t; cnt+=1
        peak=max(peak,P)
        if P>=30 and cnt>=3 and t30 is None: t30=t
    return peak,t30,P
print("cheats, 5 min: peak, seconds to notice, level at end")
for name,s in {
 "speed x1.25":{"Speed":(10,10,12,0)},"speed x1.5":{"Speed":(10,3.4,5.3,0)},"speed x2":{"Speed":(10,1.5,3.5,0)},
 "fly":{"Rise":(12,.5,5,0),"Hover":(12,2,5,0)},"air jump":{"Rise":(12,.5,3.7,0)},
 "hop every 10 s":{"Speed":(10,5,10,0)},"floors":{"Step":(10,.1,15,0)},
 "tp + speed":{"Speed":(10,1.5,3.5,0),"Teleport":(15,5,20,0)}}.items():
    p,t,e=run(s,300); print(f"{name:16s} {p:5.1f} {str(t and round(t,1)):>6} {e:5.1f}")
print("honest, one hour, 4000 runs: median and 99.9% peak, share that reach 30")
for name,s in {"knockback 120, 9.3/h":{"Speed":(10,1e-9,3600/9.3,1)},"knockback 80, 5.3/h":{"Speed":(10,1e-9,3600/5.3,1)},"bad network 1.1/h":{"Speed":(10,1e-9,3600/1.1,1)}}.items():
    q=[]; over=0
    for i in range(4000):
        st={k:(w,random.Random(i).expovariate(1/g),g,x) for k,(w,_,g,x) in s.items()}
        p,t,_=run(st,3600,seed=i); q.append(p); over+=t is not None
    q.sort(); print(f"{name:22s} {q[2000]:5.1f} {q[3995]:5.1f}  {over/40:.2f}%")
