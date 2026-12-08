# Makes the lighter versions of each Roblox space's detailed shapes, which
# rbx_space.gd shows on far-away copies: assets/worlds/roblox/<slug>/lod.rgeo
# (the shapes, same layout as space.rgeo) and lod.json (per shape number: where
# each version starts, how far its surface strays from the real shape in the
# shape's own units, and how many indices it has).
#   python3 mklod.py slug...           what it would save (1 px and 2 px budgets)
#   python3 mklod.py --write slug...   also writes the two files
# A space whose copies would lose under ~8% of their triangles is not worth
# its file: delete lod.rgeo and lod.json there. Needs numpy.
import sys, json, struct, zlib, time, collections, numpy as np, rgeo, simplify
CAM=np.array([7.5,3.0,0.0])
PX=2*np.tan(np.radians(35))/1080.0
MIN_TRIS=60          # shapes lighter than this are left alone
MIN_TOTAL=6000       # ...and so are shapes whose copies add up to less than this
def x12(a):
    a=np.array(a,dtype=float); M=np.eye(4); M[:3,0]=a[0:3]; M[:3,1]=a[3:6]; M[:3,2]=a[6:9]; M[:3,3]=a[9:12]; return M
def uses(s):
    """geom index -> list of (px per mesh unit, material index) for every copy, from where the player stands"""
    D=s.D; out=collections.defaultdict(list)
    def walk(n, M, hidden):
        if 'x' in n: M=M@x12(n['x'])
        hidden = hidden or n.get('n')=='Assets'
        for e in n.get('mm',[]):
            gi,mi,off=e
            xf,cols=s.mm(off)
            for t in xf:
                I=np.eye(4); I[:3,0]=t[0]; I[:3,1]=t[1]; I[:3,2]=t[2]; I[:3,3]=t[3]
                W=M@I
                sc=max(np.linalg.norm(W[:3,0]),np.linalg.norm(W[:3,1]),np.linalg.norm(W[:3,2]))
                d=max(0.5,np.linalg.norm(W[:3,3]-CAM)-0.87*sc)
                out[gi].append((sc/(d*PX), mi, hidden))
        for k in n.get('k',[]): walk(k,M,hidden)
    walk(D['root'], np.eye(4), False)
    return out
def var_bytes(arr, t):
    if arr is None:
        b=struct.pack('<I',0)
    else:
        a=np.ascontiguousarray(arr)
        n=len(a)
        b=struct.pack('<II',t,n)+(a.astype('<i4') if t==21 else a.astype('<f4')).tobytes()
    return struct.pack('<I',len(b))+b
def mesh_bytes(m, tri):
    used,inv=np.unique(tri.reshape(-1),return_inverse=True)
    def sub(a): return a[used] if a is not None and len(a)==len(m['pos']) else a
    out=var_bytes(sub(m['pos']),25)+var_bytes(sub(m['nrm']),25)
    uv=sub(m['uv']); col=sub(m['col'])
    out+=var_bytes(uv,24) if uv is not None else var_bytes(None,0)
    out+=var_bytes(col,26) if col is not None else var_bytes(None,0)
    out+=var_bytes(inv.astype(np.int32),21)
    return out
def gcpf(data, bs=4096):
    blocks=[zlib.compress(data[i:i+bs],9) for i in range(0,len(data),bs)]
    return b'GCPF'+struct.pack('<III',1,bs,len(data))+b''.join(struct.pack('<I',len(b)) for b in blocks)+b''.join(blocks)+b'GCPF'
write='--write' in sys.argv
tot_before=tot_a=tot_b=0
for slug in [a for a in sys.argv[1:] if not a.startswith('--')]:
    s=rgeo.Space(slug); D=s.D
    U=uses(s)
    blob=b''; index={}
    wb=wa=wc=0
    rng=np.random.default_rng(1)
    for gi,lst in sorted(U.items()):
        m=s.mesh(int(D['geoms'][gi]))
        if m['pos'] is None or m['idx'] is None: continue
        tri=m['idx'].reshape(-1,3); nt=len(tri)
        wb+=nt*len(lst)
        if nt<MIN_TRIS or nt*len(lst)<MIN_TOTAL:
            wa+=nt*len(lst); wc+=nt*len(lst); continue
        textured=any(D['mats'][mi].get('tex','')!='' for _,mi,_ in lst)
        lv=simplify.simplify(m['pos'], tri, m['nrm'], m['col'], m['uv'], lock_uv_seams=textured, ratios=(0.5,0.25,0.12,0.05))
        pos=m['pos']
        samp=pos if len(pos)<=3000 else pos[rng.choice(len(pos),3000,replace=False)]
        levels=[]
        last=nt
        for t in lv:
            if len(t)>last*0.75: continue
            err=float(simplify.closest_dist(samp,pos[t]).max())*1.15+1e-4
            if textured and m['uv'] is not None and len(m['uv'])==len(pos):
                err*=2.0   # (the picture on it may slide a little too)
            levels.append((t,err)); last=len(t)
        def pick(pxs, budget):
            n=nt
            for t,err in levels:
                if err*pxs<=budget: n=len(t)
            return n
        a=sum(pick(pxs,1.0) for pxs,_,_ in lst); b=sum(pick(pxs,2.0) for pxs,_,_ in lst)
        wa+=a; wc+=b
        if a<nt*len(lst)*0.97 or b<nt*len(lst)*0.9:
            ent=[]
            for t,err in levels:
                ent.append([len(blob), round(err,5), len(t)*3])
                blob+=mesh_bytes(m,t)
            index[str(gi)]=ent
    print('%-16s copies %5dk tris -> %5dk at 1 px (%d%%), %5dk at 2 px (%d%%); shapes with lighter versions: %d, file %dk'%(slug,wb/1000,wa/1000,100*wa/max(1,wb),wc/1000,100*wc/max(1,wb),len(index),len(gcpf(blob))/1000 if blob else 0))
    tot_before+=wb; tot_a+=wa; tot_b+=wc
    if write and index:
        open(rgeo.ROOT+slug+'/lod.rgeo','wb').write(gcpf(blob))
        json.dump(index, open(rgeo.ROOT+slug+'/lod.json','w'), separators=(',',':'))
print('all: %dk -> %dk / %dk'%(tot_before/1000,tot_a/1000,tot_b/1000))
