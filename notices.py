"""Collect actual bundled package notices, failing on a missing upstream license."""
import json
from pathlib import Path
root=Path('.build/llama')
parts=[]
def add(label,text):
    parts.append(label+'\n'+'-'*60+'\n'+text.strip()+'\n')
def file(fn):
    f=root/fn
    add('llama.cpp / '+fn,f.read_text())
for fn in ['LICENSE','licenses/LICENSE-jsonhpp','vendor/cpp-httplib/LICENSE','vendor/hash/rotate-bits/LICENSE.md','vendor/hash/xxhash/LICENSE','vendor/hash/sha256/LICENSE']:
    file(fn)
for fn,start,end in [('vendor/stb/stb_image.h',7774,7815),('vendor/miniaudio/miniaudio.h',96931,97000),('vendor/hash/sha1/sha1.c',1,4),('vendor/sheredom/subprocess.h',1,30),('ggml/src/ggml-cpu/llamafile/sgemm.cpp',1,21)]:
    add(fn,'\n'.join((root/fn).read_text().splitlines()[start-1:end]))
packages=set()
for name in json.loads(Path('.build/modules.json').read_text())['outputs']['.build/agent.mjs']['inputs']:
    if 'node_modules/' not in name:continue
    prefix,tail=name.rsplit('node_modules/',1)
    packages.add(Path(prefix+'node_modules/'+'/'.join(tail.split('/')[:2 if tail.startswith('@') else 1])))
for folder in sorted(packages):
    m=json.loads((folder/'package.json').read_text())
    name=m['name']+' '+m['version']+' ('+str(m.get('license'))+')'
    papers=[f for f in folder.iterdir() if f.is_file() and f.name.lower().startswith(('licen','notice','copying'))]
    if m['name'].startswith('@earendil-works/pi-'):papers=[Path('licenses/Pi.txt')]
    if not papers:raise ValueError(name)
    add(name,'\n'.join(f.read_text() for f in sorted(papers)))
Path('.build/ThirdParty.txt').write_text('Alocal · Third-party software\nNode.js notices: Node.txt. Separately downloaded model terms: LFM.txt.\nPi and JS libraries are bundled using esbuild.\n\n'+'\n'.join(parts))
print('License files collected for',len(packages),'JS packages')
