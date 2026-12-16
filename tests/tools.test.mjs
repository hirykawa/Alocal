import test from 'node:test'
import assert from 'node:assert/strict'
import {createServer} from 'node:http'
import {once} from 'node:events'
import {resolve} from 'node:path'
import {respond} from './mcp-server.mjs'
import {dateText,discover,endpoint,makeTool,preview} from '../tools.mjs'

const schema='{"type":"object","properties":{}}'
test('clock uses requested zone, including a date rollover',()=>{
 const t=new Date('2026-01-31T16:11:00Z')
 assert.match(dateText(t,'Asia/Tokyo'),/2026年2月1日日曜日 01時11分/)
 assert.match(dateText(t,'UTC'),/2026年1月31日土曜日 16時11分/)
})
test('reject plaintext remote and inline credentials',()=>{
 for(const url of ['http://example.com','https://user:pass@example.com','file:///tmp/test'])assert.throws(()=>endpoint(url))
})
async function fixture(t){
 const server=createServer(async(req,res)=>{
  let data=''
  for await(const chunk of req)data+=chunk
  if(req.url==='/mcp'){
   if(req.method!=='POST'){res.writeHead(405).end();return}
   const answer=respond(JSON.parse(data))
   if(!answer){res.writeHead(202).end();return}
   res.setHeader('content-type','application/json')
   res.end(JSON.stringify(answer))
  }else if(req.url.split('?')[0]==='/redirect'){res.writeHead(302,{Location:'/other'}).end()}
  else res.end(JSON.stringify({url:req.url,body:data,auth:req.headers.authorization,key:req.headers['x-api-key']}))
 })
 server.listen(0,'127.0.0.1')
 await once(server,'listening')
 t.after(()=>{server.close();server.closeAllConnections()})
 return 'http://127.0.0.1:'+server.address().port
}
test('API parameter encoding, authentication, redaction and no redirects',async t=>{
 const url=await fixture(t),args={city:'東京 & 大阪'}
 for(const method of ['GET','POST']){
  const c={schema,url,kind:'api',method,name:'weather',secret:'TEST_SECRET',auth:method==='GET'?'bearer':'key'}
  assert.ok(!preview(c,args).includes(c.secret))
  const res=await makeTool(c).execute('id',args)
  const x=JSON.parse(res.content[0].text)
  if(method==='GET'){
   assert.equal(x.auth,'Bearer [redacted]')
   assert.equal(new URL(x.url,url).searchParams.get('city'),args.city)
  }else{
   assert.equal(x.key,'[redacted]')
   assert.deepEqual(JSON.parse(x.body),args)
  }
  await assert.rejects(makeTool({...c,url:url+'/redirect'}).execute('id',args))
 }
})
for(const kind of ['stdio','http'])test('MCP discovery and call via '+kind,async t=>{
 const c=kind==='stdio'?{kind,url:process.execPath,args:resolve('tests/mcp-server.mjs')+'\n--stdio'}:{kind,url:await fixture(t)+'/mcp'}
 const [tool]=await discover(c)
 assert.equal(tool.name,'inventory')
 const result=await makeTool({...c,...tool,remote:tool.name}).execute('id',{})
 assert.equal(result.content[0].text,'LOCAL-529')
})

import {runCommand,clockTool} from '../tools.mjs'
test('fixed date command returns the system year',async()=>{
 assert.match((await clockTool.execute()).content[0].text,new RegExp(new Date().getFullYear()+'年'))
})
test('shell captures both streams and exit status',async()=>{
 const r=JSON.parse(await runCommand('printf OK; printf warning >&2; exit 3',process.cwd()))
 assert.equal(r.exitCode,3)
 assert.equal(r.stdout,'OK')
 assert.equal(r.stderr,'warning')
})
test('timeout, output limit and hidden characters',async()=>{
 assert.equal(JSON.parse(await runCommand('sleep 2','',undefined,60)).reason,'タイムアウト')
 assert.equal(JSON.parse(await runCommand('yes','')).reason,'出力上限')
 assert.throws(()=>runCommand('echo \u202e'))
})
