import csv, math, random, statistics
from pathlib import Path

p=Path(__file__).resolve().parents[2]/"results"/"kv260_ps_cotenant_raw.csv"
rows=[(int(r["victim_mode"]),int(r["arch"]),int(r["ps_ticks"]))
      for r in csv.DictReader(p.open())]

def evaluate(data, labels, seed):
    data=list(data); random.Random(seed).shuffle(data)
    cut=len(data)//2; train,test=data[:cut],data[cut:]
    cent={k:statistics.median(t for m,a,t in train if m==k) for k in labels}
    pred=[min(labels,key=lambda k:abs(t-cent[k])) for m,a,t in test]
    ok=sum(got==row[0] for got,row in zip(pred,test)); n=len(test); acc=ok/n
    z=1.96; den=1+z*z/n; mid=(acc+z*z/(2*n))/den
    rad=z*math.sqrt(acc*(1-acc)/n+z*z/(4*n*n))/den
    pos={k:i for i,k in enumerate(labels)}
    conf=[[0]*len(labels) for _ in labels]
    for got,row in zip(pred,test): conf[pos[row[0]]][pos[got]]+=1
    return cent,acc,mid-rad,mid+rad,conf,len(train),len(test)

lines=[f"samples={len(rows)}"]
for arch,name in ((0,"VAR"),(1,"HOLD")):
    ar=[r for r in rows if r[1]==arch]
    for labels,kind in (((0,2),"AES-128-vs-256"),((0,1,2),"three-class")):
        cent,acc,lo,hi,conf,ntr,nte=evaluate(
            (r for r in ar if r[0] in labels),labels,260+arch)
        line=(f"{name} {kind}: train={ntr} test={nte} centroids={cent} "
              f"accuracy={acc:.6f} wilson95=[{lo:.6f},{hi:.6f}] confusion={conf}")
        print(line); lines.append(line)
    for mode in range(3):
        xs=[t for m,a,t in ar if m==mode]
        line=(f"{name} mode={mode}: n={len(xs)} min={min(xs)} "
              f"median={statistics.median(xs)} max={max(xs)}")
        print(line); lines.append(line)
Path(p.parent/"kv260_ps_cotenant_summary.txt").write_text("\n".join(lines)+"\n")
