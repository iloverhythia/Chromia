# Holo Dream: the words on the wall. The space came with LEXUS / SKILL / SPACE /
# SOUND, each letter its own shape; this rewrites space.json + space.rgeo so
# they say BRECKEN / SAVVY / CHRO / MIA in the same letters. The letters the
# space doesn't have (B R V Y H M) are put together from pieces of the ones it
# has (see make()). Run it on the files as they were before (commit 965f571):
#   python3 holo_words.py <folder to write space.json and space.rgeo into>
# Needs numpy.
# Holo Dream letters in an upright frame (u right, v up, w toward the camera), at the size they have in "SPACE"
import sys, numpy as np
import rgeo
L={0:'C',1:'A',2:'E',3:'P',4:'S',5:'D',6:'N',7:'O',8:'U',9:'K',10:'L',11:'I',12:'u',13:'X'}
def load():
    s=rgeo.Space('holo_dream'); D=s.D
    inst=[]   # dict(letter, geom, mat, xf(4x3))
    for g in D['root']['mm']:
        xf,cols=s.mm(int(g[2]))
        for i,x in enumerate(xf):
            inst.append(dict(geom=int(g[0]),mat=int(g[1]),xf=np.array(x,dtype=float),letter=L.get(int(g[0])),col=np.array(cols[i]) if cols is not None and len(cols)>i else None))
    letters=[i for i in inst if i['letter']]
    S=[i for i in letters if i['letter']=='S']
    for i in letters:
        best=min([q for q in S if q['mat']==i['mat']], key=lambda q: np.linalg.norm(q['xf'][3]-i['xf'][3]))
        i['S']=best
    return s,D,inst,letters,S
def frame(Sinst):
    x=Sinst['xf']; sc=np.linalg.norm(x[:3],axis=1)
    right=-x[0]/sc[0]; up=x[1]/sc[1]; n=-x[2]/sc[2]
    return np.array([right,up,n]), sc[1]/29.0
def canon(s,D,i):
    me=s.mesh(int(D['geoms'][i['geom']]))
    x=i['xf']; F,f=frame(i['S'])
    world=np.asarray(me['pos'],dtype=float)@x[:3]            # relative to the instance's place
    c=(world@F.T)/f
    nr=np.asarray(me['nrm'],dtype=float)@(x[:3]/np.linalg.norm(x[:3],axis=1)[:,None]); nr=nr@F.T
    nr/=np.maximum(np.linalg.norm(nr,axis=1),1e-9)[:,None]
    idx=np.asarray(me['idx']).reshape(-1,3).copy()
    if np.linalg.det(x[:3])<0: idx=idx[:,::-1]
    return dict(pos=c,nrm=nr,idx=idx)
def library():
    s,D,inst,letters,S=load()
    lib={}
    for i in letters:
        if i['letter'] not in lib: lib[i['letter']]=canon(s,D,i)
    return lib
# the letters Holo Dream doesn't have, put together from pieces of the ones it has
def clip(g, a, b, c):
    """keep the part where a*u + b*v >= c"""
    P=g['pos']; N=g['nrm']; pos=[]; nrm=[]; idx=[]
    d=P[:,0]*a+P[:,1]*b-c
    for t in g['idx']:
        dd=d[t]
        if (dd>=0).all():
            k=len(pos); pos+=[P[t[0]],P[t[1]],P[t[2]]]; nrm+=[N[t[0]],N[t[1]],N[t[2]]]; idx.append([k,k+1,k+2]); continue
        if (dd<0).all(): continue
        poly=[]
        for i in range(3):
            j=(i+1)%3; pi,pj=t[i],t[j]
            if dd[i]>=0: poly.append((P[pi],N[pi]))
            if (dd[i]>=0)!=(dd[j]>=0):
                s=dd[i]/(dd[i]-dd[j]); poly.append((P[pi]+(P[pj]-P[pi])*s, N[pi]+(N[pj]-N[pi])*s))
        k=len(pos)
        for p,n in poly: pos.append(p); nrm.append(n)
        for i in range(1,len(poly)-1): idx.append([k,k+i,k+i+1])
    return dict(pos=np.array(pos).reshape(-1,3),nrm=np.array(nrm).reshape(-1,3),idx=np.array(idx,dtype=int).reshape(-1,3))
def box(g, u0=None, u1=None, v0=None, v1=None):
    if u0 is not None: g=clip(g,1,0,u0)
    if u1 is not None: g=clip(g,-1,0,-u1)
    if v0 is not None: g=clip(g,0,1,v0)
    if v1 is not None: g=clip(g,0,-1,-v1)
    return g
def xf(g, su=1.0, sv=1.0, rot=0.0, du=0.0, dv=0.0, shear=0.0):
    """scale, lean (shear: u += shear*v), turn (degrees), then move"""
    P=g['pos'].copy(); N=g['nrm'].copy()
    M=np.array([[su,shear*sv],[0,sv]])
    r=np.radians(rot); R=np.array([[np.cos(r),-np.sin(r)],[np.sin(r),np.cos(r)]])
    M=R@M
    P[:,:2]=P[:,:2]@M.T+np.array([du,dv])
    Ni=np.linalg.inv(M).T
    N[:,:2]=N[:,:2]@Ni.T
    N/=np.maximum(np.linalg.norm(N,axis=1),1e-9)[:,None]
    idx=g['idx'][:,::-1].copy() if np.linalg.det(M)<0 else g['idx'].copy()
    return dict(pos=P,nrm=N,idx=idx)
def join(*gs):
    pos=[];nrm=[];idx=[];k=0
    for g in gs:
        pos.append(g['pos']); nrm.append(g['nrm']); idx.append(g['idx']+k); k+=len(g['pos'])
    return dict(pos=np.concatenate(pos),nrm=np.concatenate(nrm),idx=np.concatenate(idx))
def center(g):
    P=g['pos'].copy(); P[:,0]-=(P[:,0].min()+P[:,0].max())/2
    return dict(pos=P,nrm=g['nrm'],idx=g['idx'])
def weld(g):
    key=np.round(np.concatenate([g['pos'],g['nrm']],1),4)
    u,inv=np.unique(key,axis=0,return_inverse=True)
    first=np.zeros(len(u),dtype=int); first[inv]=np.arange(len(inv))
    idx=inv[g['idx']]
    ok=(idx[:,0]!=idx[:,1])&(idx[:,1]!=idx[:,2])&(idx[:,0]!=idx[:,2])
    return dict(pos=g['pos'][first],nrm=g['nrm'][first],idx=idx[ok])
def make(lib):
    new={}
    vee=box(lib['X'],v0=2.3)                                   # the top of the X is a V
    tip=box(lib['I'],v1=-8.0)                                  # a letter's pointed foot
    # V: the X's top, pulled down to a letter's height, on a pointed foot
    V=xf(vee,su=0.95,sv=1.9,dv=-2.3*1.9-8.5)
    new['V']=center(join(V, xf(tip,su=1.0,sv=0.75,du=-0.2,dv=-3.0)))
    # Y: the X's top on the lower part of an I
    stem=box(lib['I'],v1=4.0)
    new['Y']=center(join(xf(vee,su=0.95,sv=1.15,dv=-2.3*1.15+1.0), xf(stem,dv=-0.5,du=-0.2)))
    # H: two uprights (the I, and the I the other way up) and a bar (a short I lying down)
    bar=xf(lib['I'],su=0.75,sv=0.40,rot=90)
    new['H']=center(join(xf(lib['I'],du=-5.2), xf(lib['I'],su=-1,sv=-1,du=5.2,dv=0.3), xf(bar,dv=0.5)))
    # M: two uprights with the X's top between them
    new['M']=center(join(xf(lib['I'],du=-8.2), xf(lib['I'],su=-1,sv=-1,du=8.2,dv=0.3), xf(vee,su=0.80,sv=1.25,dv=-2.3*1.25-2.5)))
    # R: the P with the K's leg
    leg=box(lib['K'],u0=-1.2,v1=0.3)
    new['R']=center(join(lib['P'], xf(leg,su=1.0,sv=1.25,du=-0.3,dv=5.3)))
    # B: the P with its own bowl again underneath, upside down and a bit bigger
    bowl=box(lib['P'],u0=-2.2,v0=4.6)
    new['B']=center(join(lib['P'], xf(bowl,su=1.18,sv=-1.35,du=0.3,dv=4.6*1.35+4.9)))
    return {k:weld(v) for k,v in new.items()}
# Holo Dream: the words on the wall say BRECKEN / SAVVY / CHRO / MIA instead of LEXUS / SKILL / SPACE / SOUND
import json, struct, zlib
def var_bytes(arr, t):
    if arr is None:
        b=struct.pack('<I',0)
    else:
        a=np.ascontiguousarray(arr); n=len(a)
        b=struct.pack('<II',t,n)+(a.astype('<i4') if t==21 else a.astype('<f4')).tobytes()
    return struct.pack('<I',len(b))+b
def gcpf(data, bs=4096):
    blocks=[zlib.compress(data[i:i+bs],9) for i in range(0,len(data),bs)]
    return b'GCPF'+struct.pack('<III',1,bs,len(data))+b''.join(struct.pack('<I',len(b)) for b in blocks)+b''.join(blocks)+b'GCPF'
WORDS={'LEXUS':'BRECKEN','SKILL':'SAVVY','SPACE':'CHRO','SOUND':'MIA'}
EXT={'BRECKEN':1.2,'SAVVY':1.3}
KEEP_END={'BRECKEN','SAVVY'}   # these grow to the left only: what is to their right stays clear
s,D,inst,letters,S=load()
lib={}
for i in letters:
    if i['letter'] not in lib:
        g=canon(s,D,i); F,f=frame(i['S']); g['ref']=(i['xf'][:3].copy(),F,f,i['geom']); lib[i['letter']]=g
new=make(lib)
def width(ch): 
    g=new.get(ch) or lib[ch]; return np.ptp(g['pos'][:,0])
def vmid(ch):
    g=new[ch]; return (g['pos'][:,1].max()+g['pos'][:,1].min())/2
out=[]   # (geom key, mat, 4x3 transform, colour)
for Si in S:
    grp=[i for i in letters if i['S'] is Si]
    F,f=frame(Si); right,up,n=F
    rel=np.array([(i['xf'][3]-Si['xf'][3])@F.T for i in grp])
    order=np.argsort(rel[:,0]); grp=[grp[k] for k in order]; rel=rel[order]
    old=''.join(i['letter'] for i in grp).replace('u','U')
    word=WORDS[old]
    w_old=np.array([width(i['letter'])*f for i in grp])
    u0=(rel[:,0]-w_old/2).min(); u1=(rel[:,0]+w_old/2).max(); span=u1-u0
    gap=(span-w_old.sum())/(len(grp)-1)
    a,b=np.polyfit(rel[:,0],rel[:,1],1)
    w_new=np.array([width(c)*f for c in word])
    nat=w_new.sum()+gap*(len(word)-1)
    sc=min(1.15,span*EXT.get(word,1.0)/nat)
    total=nat*sc; u=(u1-total) if word in KEEP_END else (u0+u1)/2-total/2
    print('%s -> %s: mat %d, old span %.1f, gap %.1f, size x%.2f, new span %.1f'%(old,word,Si['mat'],span,gap,sc,total))
    for c,w in zip(word,w_new):
        uc=u+w*sc/2; u+=(w+gap)*sc; vc=a*uc+b
        origin=Si['xf'][3]+right*uc+up*vc+n*rel[:,2].mean()
        if c in new:
            B=F*(f*sc); B[2]=n*f; origin=origin-up*vmid(c)*f*sc; key=c
        else:
            x3,Fr,fr,gi=lib[c]['ref']; B=(x3@Fr.T@F)*(f*sc/fr); key=gi
        out.append((key,Si['mat'],np.vstack([B,origin]),Si['col']))
# write: the old file's data, then the new letters and the new copies
buf=bytearray(s.buf)
def add(b):
    off=len(buf); buf.extend(b); return off
geoms=list(D['geoms']); gid={}
for c,g in new.items():
    blob=var_bytes(g['pos'],25)+var_bytes(g['nrm'],25)+var_bytes(None,0)+var_bytes(None,0)+var_bytes(g['idx'].reshape(-1).astype(np.int32),21)
    gid[c]=len(geoms); geoms.append(add(blob))
mm=[e for e in D['root']['mm'] if int(e[0]) not in L]
groups={}
for key,mat,X,col in out:
    groups.setdefault((gid.get(key,key),mat),[]).append((X,col))
for (gi,mat),items in sorted(groups.items()):
    xf=np.concatenate([x for x,_ in items]).astype('<f4'); cols=np.array([c for _,c in items]).astype('<f4')
    mm.append([int(gi),int(mat),add(var_bytes(xf,25)+var_bytes(cols,26))])
D['root']['mm']=mm; D['geoms']=geoms
dst=sys.argv[1]
open(dst+'/space.rgeo','wb').write(gcpf(bytes(buf)))
json.dump(D,open(dst+'/space.json','w'),separators=(',',':'))
print('geoms',len(geoms),'mm',len(mm),'bytes',len(buf))
