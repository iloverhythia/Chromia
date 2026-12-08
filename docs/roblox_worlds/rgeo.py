# reads a Roblox space's space.json + space.rgeo (Godot compressed file with store_var values)
import json, struct, zlib, sys
import numpy as np
import os
ROOT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..','assets','worlds','roblox')+os.sep
class Space:
    def __init__(self, slug):
        self.slug=slug
        self.D=json.load(open(ROOT+slug+'/space.json'))
        raw=open(ROOT+slug+'/space.rgeo','rb').read()
        assert raw[:4]==b'GCPF', raw[:4]
        mode,bs,total=struct.unpack('<III',raw[4:16])
        nb=(total+bs-1)//bs if total else 0
        sizes=struct.unpack('<%dI'%nb,raw[16:16+4*nb])
        o=16+4*nb; out=[]
        for s in sizes:
            blk=raw[o:o+s]; o+=s
            try: out.append(zlib.decompress(blk))
            except zlib.error: out.append(zlib.decompress(blk,-15))
        self.buf=b''.join(out)[:total]
    def var(self, off):
        b=self.buf
        ln=struct.unpack_from('<I',b,off)[0]; off+=4
        t=struct.unpack_from('<I',b,off)[0]&0xffff; p=off+4
        if t in (24,25,26):
            n=struct.unpack_from('<I',b,p)[0]; p+=4
            w={24:2,25:3,26:4}[t]
            arr=np.frombuffer(b,dtype='<f4',count=n*w,offset=p).reshape(n,w)
        elif t==21:
            n=struct.unpack_from('<I',b,p)[0]; p+=4
            arr=np.frombuffer(b,dtype='<i4',count=n,offset=p)
        elif t==0:
            arr=None
        else:
            raise Exception('var type %d at %d'%(t,off))
        return arr, off+ln
    def mesh(self, off):
        pos,o=self.var(off); nrm,o=self.var(o); uv,o=self.var(o); col,o=self.var(o); idx,o=self.var(o)
        return dict(pos=pos,nrm=nrm,uv=uv,col=col,idx=idx)
    def mm(self, off):
        xf,o=self.var(off); cols,o=self.var(o)
        return xf.reshape(-1,4,3), cols
    def walk(self, n=None, depth=0, path=''):
        if n is None: n=self.D['root']
        yield n, depth, path+'/'+str(n.get('n',''))
        for k in n.get('k',[]):
            yield from self.walk(k, depth+1, path+'/'+str(n.get('n','')))
def bbox(a): return np.round(a.min(0),2).tolist(), np.round(a.max(0),2).tolist()
if __name__=='__main__':
    s=Space(sys.argv[1]); D=s.D
    print('lighting',D.get('lighting')); print('atmosphere',D.get('atmosphere'),'cc',D.get('cc'),'sky',D.get('sky'),'water',D.get('water'))
    for i,m in enumerate(D['mats']): print(' mat',i,m)
    print('groups',D['groups'])
    lim=int(sys.argv[2]) if len(sys.argv)>2 else 80
    c=0
    for n,depth,path in s.walk():
        c+=1
        if c>lim: break
        p=n.get('p',{})
        line='  '*depth+'%s [%s]'%(n.get('n'),n.get('c'))
        if 'x' in n: line+=' pos=%s'%np.round(n['x'][9:],1).tolist()
        for k in ('size','color','tr','mat','hidden'):
            if k in p: line+=' %s=%s'%(k,p[k])
        extra={k:v for k,v in p.items() if k not in('size','color','tr','mat','hidden','tint')}
        if extra: line+=' '+json.dumps(extra)[:160]
        if 'm' in n:
            g=s.mesh(int(D['geoms'][int(n['m'][0])])); line+=' m(mat%d,%dv)'%(n['m'][1],len(g['pos']))
        for g in n.get('g',[]):
            me=s.mesh(int(g[1])); line+=' g(mat%d,%dv,bb=%s)'%(g[0],len(me['pos']),bbox(me['pos']))
        for g in n.get('mm',[]):
            xf,cols=s.mm(int(g[2])); me=s.mesh(int(D['geoms'][int(g[0])]))
            line+=' mm(geo%d,mat%d,%dinst,%dv,origin bb=%s)'%(g[0],g[1],len(xf),len(me['pos']),bbox(xf[:,3,:]))
        print(line[:420])
