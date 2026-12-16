import subprocess as sp,sys,json,os
node,js,server,model=sys.argv[1:]
p=sp.Popen([node,js,server,model],stdin=sp.PIPE,stdout=sp.PIPE,text=True)
try:
 for q in ('日本の首都は？短く答えて。','その地名を英語で書いて。'):
  if q.startswith('日本'): assert json.loads(p.stdout.readline())['type']=='ready'
  print(json.dumps({'text':q}),file=p.stdin,flush=True)
  out=''
  for line in p.stdout:
   m=json.loads(line)
   if m['type']=='done':break
   if m['type']!='text':print(m)
   if m['type']=='text':out+=m['text']
  print(out)
  assert out.strip()
finally:
 p.stdin.close()
 p.wait(timeout=8)
