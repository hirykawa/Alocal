import { Agent } from '@earendil-works/pi-agent-core'
import { streamSimple } from '@earendil-works/pi-ai/api/openai-completions'
import { createTool } from './node_modules/@earendil-works/pi-coding-agent/dist/core/tools/index.js'
import { createInterface } from 'node:readline'
import { Readable } from 'node:stream'
import { request } from 'node:http'
import { spawn } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { setTimeout as wait } from 'node:timers/promises'

const dir=fs.mkdtempSync('/tmp/alocal-')
const socketPath=dir+'/m.sock'
const send=(type,text='')=>process.stdout.write(JSON.stringify({type,text})+'\n')
const model={id:'LFM3-1.7B',name:'LFM3-1.7B',api:'openai-completions',provider:'local',
 baseUrl:'http://localhost/v1',reasoning:false,input:['text'],contextWindow:8192,maxTokens:2048,
 cost:{input:0,output:0,cacheRead:0,cacheWrite:0},
 compat:{supportsStore:false,supportsDeveloperRole:false,supportsReasoningEffort:false,maxTokensField:'max_tokens'}}
const server=spawn(process.argv[2],['-m',process.argv[3],'-ngl','99','--alias',model.id,'--no-ui','--host',socketPath,'-c','8192','-np','1','--cache-ram','0','--jinja','--reasoning','on','--temp','0.1','--top-k','50','--repeat-penalty','1.1'],{stdio:['ignore','ignore','inherit']})
let closing=false,agent,approve
function shutdown(){
 if(closing)return
 closing=true
 agent?.abort()
 server.kill()
 setTimeout(()=>{server.kill('SIGKILL');process.exit()},2000).unref()
}
process.on('exit',()=>{server.kill();fs.rmSync(dir,{force:true,recursive:true})})
for(const signal of ['SIGTERM','SIGINT'])process.on(signal,shutdown)
server.on('exit',()=>{if(!closing)send('fatal','モデルの起動または実行に失敗しました。');process.exit(closing?0:1)})
function localFetch(url,opts={}){
 return new Promise((ok,fail)=>{
  const r=request({socketPath,path:new URL(url).pathname,method:opts.method,headers:{'Content-Type':'application/json'},signal:opts.signal},res=>{
   ok(new Response(Readable.toWeb(res),{status:res.statusCode,headers:res.headers}))
  })
  r.on('error',fail)
  r.end(opts.body)
 })
}
function create(folder){
 const tools=folder?['ls','read','write','edit'].map(name=>createTool(name,folder)):[]
 const a=new Agent({initialState:{model,systemPrompt:'',tools},toolExecution:'sequential',
  streamFn:(m,c,o)=>streamSimple(m,c,{...o,apiKey:'local',fetch:localFetch,maxTokens:2048}),
  beforeToolCall:async({toolCall,args})=>{
   const raw=args.path||'.'
   if(/[^\S \t]|[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/u.test(raw))return {block:true,terminate:true,reason:'Invalid path'}
   const target=path.resolve(folder,raw)
   const rel=path.relative(folder,target)
   if(rel==='..'||rel.startsWith('../')||path.isAbsolute(rel)||args.path?.startsWith('~')||args.path?.startsWith('@')||args.path?.includes('\\')||
      rel.split('/').some((_,i)=>fs.lstatSync(path.join(folder,...rel.split('/').slice(0,i+1)),{throwIfNoEntry:false})?.isSymbolicLink()))
       return {block:true,terminate:true,reason:'Folder boundary'}
   const stat=fs.lstatSync(target,{throwIfNoEntry:false})
   if((!stat && toolCall.name!=='write') || (stat && !(stat.isFile()||stat.isDirectory())) ||
      (stat?.isFile() && (stat.nlink>1 || stat.size>1048576)))return {block:true,terminate:true,reason:'Unsupported path or size'}
   const allowed=await new Promise(resolve=>{approve=resolve;send('confirm',toolCall.name+'\n'+target+'\n'+JSON.stringify(args,null,2))})
   if(!allowed){send('tool','操作を取り消しました');return {block:true,terminate:true,reason:'Cancelled'}}
  }})
 a.subscribe(e=>{
  if(e.type==='message_update'&&e.assistantMessageEvent.type==='text_delta')send('text',e.assistantMessageEvent.delta)
  if(e.type==='tool_execution_end')send('tool',e.toolName+(e.isError?' 失敗':' 完了'))
 })
 return a
}
for(let i=0;i<1800;i++){
 if(await localFetch('http://localhost/health').then(async r=>{await r.text();return r.ok}).catch(()=>false))break
 if(i===1799){send('fatal','起動がタイムアウトしました。');shutdown()}
 await wait(100)
}
send('ready')
let busy=false
const input=createInterface({input:process.stdin})
input.on('close',shutdown)
input.on('line',async line=>{
 const d=JSON.parse(line)
 if(d.action==='approve'){approve?.(d.ok);approve=null;return}
 if(d.action==='stop'){approve?.(false);agent?.abort();return}
 if(busy)return
 if(d.action==='reset'){agent=null;return}
 busy=true
 try{
  agent??=create(d.folder)
  await agent.prompt(d.text)
  const last=agent.state.messages.at(-1)
  if(last?.stopReason==='error')throw Error(last.errorMessage)
  if(last?.stopReason==='length')send('tool','出力の上限に達しました。')
 }catch(e){send('error',e.message);agent=null}
 finally{busy=false;send('done')}
})
