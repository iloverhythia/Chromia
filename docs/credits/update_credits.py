# Refreshes the Credits page's built-in list: assets/credits/credits.json (who
# is in which role, the same data the website's credits page uses), everyone's
# picture (assets/credits/avatars/<player number>.png) and each role's badge
# (assets/credits/badges/<role>.png). The game shows these straight away, with
# no waiting on the website; it still checks the website quietly for changes.
#   python3 -I update_credits.py [path to the game folder]
# Needs Pillow and the curl command.
import sys, os, json, subprocess, io
from PIL import Image, ImageDraw, ImageChops
import hashlib
SITE='https://chromia.lol'
GAME=sys.argv[1] if len(sys.argv)>1 else os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..')
OUT=os.path.join(GAME,'assets','credits')
# (scripts/ui/menu/CreditsWeb.gd ROLES: badge -> tags)
ROLES=[('developer',['developer','dev','lead developer','lead dev','website developer','website dev','web dev']),
 ('admin',['admin','administrator']),('moderator',['moderator','mod']),('ranked team',['ranked team','rst','ranked savvy team']),
 ('supporter',[]),('contributor',['contributor']),('lead tester',['lead tester']),('tester',['tester']),('dj',['dj','dj role'])]
TITLES={'ranked team':'ranked team','developer':'developers','moderator':'moderators','tester':'testers','contributor':'contributors','supporter':'supporters'}
def get(url):
    return subprocess.run(['curl','-s','-f','-m','30',url],capture_output=True,check=True).stdout
def pic(url, size):
    if url.startswith('/'): url=SITE+url
    if 'discordapp' in url:
        url=url.split('?')[0].rsplit('.',1)[0]+'.png?size=128'
    im=Image.open(io.BytesIO(get(url)))
    im.seek(0); im=im.convert('RGBA')
    w,h=im.size; s=min(w,h); im=im.crop(((w-s)//2,(h-s)//2,(w-s)//2+s,(h-s)//2+s)).resize((size,size),Image.LANCZOS)
    # cut round (the page shows it as it is)
    m=Image.new('L',(size*4,size*4),0); ImageDraw.Draw(m).ellipse((0,0,size*4-1,size*4-1),fill=255)
    a=im.getchannel('A'); im.putalpha(ImageChops.multiply(a,m.resize((size,size),Image.LANCZOS)))
    return im
d=json.loads(get(SITE+'/savia-public/api/tagged'))
lists={r:[] for r,_ in ROLES}
people={}
def know(e):
    n=str(e.get('number') or '')
    if n: people.setdefault(n,{}).update({k:e[k] for k in ('name','avatar_url') if e.get(k)})
    return n
keep_players=[]
for p in d.get('players',[]):
    n=know(p); tag=str((p.get('tag') or {}).get('text') or '').strip().lower()
    for r,tags in ROLES:
        if tag in tags:
            keep_players.append(p); lists[r].append(n); break
for h in d.get('role_badges',[]):
    n=know(h)
    for x in h.get('roles',[]):
        k=str(x).lower()
        for r,_ in ROLES:
            if r!='supporter' and (r==k or TITLES.get(r)==k): lists[r].append(n)
for s in d.get('supporters',[]): lists['supporter'].append(know(s))
shown={n for r,l in lists.items() if r!='dj' for n in l}
os.makedirs(OUT+'/avatars',exist_ok=True); os.makedirs(OUT+'/badges',exist_ok=True)
data={'players':keep_players,'role_badges':d.get('role_badges',[]),'supporters':d.get('supporters',[])}
json.dump(data,open(OUT+'/credits.json','w'),indent=1)
for n in sorted(shown,key=int):
    u=people.get(n,{}).get('avatar_url')
    if not u: continue
    try: pic(u,96).save(OUT+'/avatars/%s.png'%n,optimize=True)
    except Exception as e: print('no picture for',n,e)
for r,l in lists.items():
    if r=='dj' or not l: continue
    try:
        info=json.loads(get(SITE+'/savia-public/api/player/'+l[0]))
        for b in info.get('badge_list',[]):
            bn=str(b.get('name','')).lower()
            if bn==r or bn.startswith(r+' #'):
                Image.open(io.BytesIO(get(SITE+b['icon']))).convert('RGBA').save(OUT+'/badges/%s.png'%r.replace(' ','_'),optimize=True); break
    except Exception as e: print('no badge for',r,e)
# (the import settings the game's other pictures have, so the build takes them as they are)
IMPORT='''[remap]

importer="texture"
type="StreamTexture"
path="res://.import/%(f)s-%(h)s.stex"
metadata={
"vram_texture": false
}

[deps]

source_file="%(r)s"
dest_files=[ "res://.import/%(f)s-%(h)s.stex" ]

[params]

compress/mode=0
compress/lossy_quality=0.7
compress/hdr_mode=0
compress/bptc_ldr=0
compress/normal_map=0
flags/repeat=0
flags/filter=true
flags/mipmaps=true
flags/anisotropic=false
flags/srgb=2
process/fix_alpha_border=true
process/premult_alpha=false
process/HDR_as_SRGB=false
process/invert_color=false
process/normal_map_invert_y=false
stream=false
size_limit=0
detect_3d=true
svg/scale=1.0
'''
for sub in ('avatars','badges'):
    for f in os.listdir(OUT+'/'+sub):
        if not f.endswith('.png'): continue
        r='res://assets/credits/%s/%s'%(sub,f)
        open(OUT+'/%s/%s.import'%(sub,f),'w').write(IMPORT%dict(f=f,h=hashlib.md5(r.encode()).hexdigest(),r=r))
print(len(shown),'people,',len([f for f in os.listdir(OUT+'/avatars') if f.endswith('.png')]),'pictures,',len([f for f in os.listdir(OUT+'/badges') if f.endswith('.png')]),'badges')
