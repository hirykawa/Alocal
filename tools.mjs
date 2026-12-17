import {automaticCommand} from './commands.mjs'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js'
import path from 'node:path'

export function endpoint(value) {
  const u = new URL(value)
  if (u.username || u.password || u.hash ||
      !(u.protocol === 'https:' || (u.protocol === 'http:' && ['127.0.0.1','localhost','[::1]'].includes(u.hostname))))
    throw Error('HTTPS または localhost の URL を指定してください。')
  return u
}
function headers(c) {
  if (!c.secret) return {}
  if (c.auth === 'key') return {'X-API-Key':c.secret}
  return {Authorization:'Bearer '+c.secret}
}
function timed(signal) {
  return AbortSignal.any([AbortSignal.timeout(30000), ...(signal ? [signal] : [])])
}
function transportFor(c, signal) {
  if (c.kind === 'stdio') {
    if (!path.isAbsolute(c.url)) throw Error('実行ファイルの絶対パスが必要です。')
    return new StdioClientTransport({command:c.url,args:c.args?c.args.split('\n'):[],stderr:'ignore',
      env:{PATH:'/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin',...(c.secret ? {[c.envName || 'API_KEY']:c.secret} : {})}})
  }
  const url=endpoint(c.url)
  return new StreamableHTTPClientTransport(url,{
    requestInit:{headers:headers(c),redirect:'error'},
    fetch:(input,init)=>{
      if (new URL(input.url ?? input).origin!==url.origin)throw Error('別のホストへの接続は許可されていません。')
      return fetch(input,{...init,redirect:'error',signal:init?.signal ? AbortSignal.any([signal,init.signal]) : signal})
    }
  })
}
async function withClient(c,signal,fn) {
  const timeout=timed(signal)
  const client=new Client({name:'Alocal',version:'0.11.0'})
  const transport=transportFor(c,timeout)
  const opts={signal:timeout,timeout:30000}
  try {
    await client.connect(transport,opts)
    return await fn(client,opts)
  } finally {
    if(transport.sessionId && !timeout.aborted) await transport.terminateSession().catch(()=>{})
    await client.close().catch(()=>{})
  }
}
export function discover(c) {
  return withClient(c,undefined,async (client,opts)=>{
    const found=[]
    let cursor
    do {
      const r=await client.listTools(cursor?{cursor}:undefined,opts)
      for(const t of r.tools) {
        const schema=JSON.stringify(t.inputSchema)
        if(schema.length>16000)continue
        found.push({name:t.name,description:(t.description||t.name).slice(0,600),schema})
      }
      cursor=r.nextCursor
    }while(cursor && found.length<200)
    return found
  })
}
export function dateText(now=new Date(),zone=Intl.DateTimeFormat().resolvedOptions().timeZone){
  const f=new Intl.DateTimeFormat('ja-JP',{timeZone:zone,year:'numeric',month:'long',day:'numeric',weekday:'long',
    hourCycle:'h23',hour:'2-digit',minute:'2-digit',second:'2-digit',timeZoneName:'shortOffset'})
  return f.format(now)+' ('+zone+')'
}
const result=text=>({content:[{type:'text',text}],details:{}})
export const clockTool={
  name:'current_datetime',label:'現在日時',
  description:'Read the actual current date, weekday, time and time zone from the local computer. 今日の日付・曜日・今の時刻を取得。毎回最新の値を使う。',
  parameters:{type:'object',properties:{},additionalProperties:false},
  execute:async()=>{
    if(process.platform==='win32')return result(dateText())
    const seconds=execFileSync('/bin/date',['+%s'],{encoding:'utf8',timeout:2000})
    return result(dateText(new Date(Number(seconds.trim())*1000)))
  }
}
export function apiRequest(c,args){
  const url=endpoint(c.url)
  if(c.method==='GET') for(const [k,v] of Object.entries(args))url.searchParams.set(k,String(v))
  const body=c.method==='POST'?JSON.stringify(args):undefined
  return {url,body}
}
async function api(c,args,signal){
  const {url,body}=apiRequest(c,args)
  const r=await fetch(url,{method:c.method,headers:{...headers(c),...(body?{'Content-Type':'application/json'}:{})},body,
    signal:timed(signal),redirect:'error'})
  if(!r.ok)throw Error('HTTP '+r.status)
  const decoder=new TextDecoder()
  let text=''
  if(r.body)for await(const chunk of r.body){
    text+=decoder.decode(chunk,{stream:true})
    if(text.length>5000)break
  }
  return text+decoder.decode() || 'HTTP '+r.status
}
export function makeTool(c){
  const json=JSON.parse(c.schema)
  if(json.type!=='object')throw Error('入力スキーマは object を指定してください。')
  if(!/^[a-zA-Z][a-zA-Z0-9_]{0,47}$/.test(c.name)) throw Error('ツール名を確認してください。')
  return {
    name:c.name,label:c.name,description:c.description||c.name,parameters:json,
    async execute(id,args,signal){
      try {
        let text
        if(c.kind==='api')text=await api(c,args,signal)
        else text=await withClient(c,signal,async (client,opts)=>{
          const r=await client.callTool({name:c.remote,arguments:args},undefined,opts)
          if(r.isError)throw Error('MCP tool error')
          return r.structuredContent?JSON.stringify(r.structuredContent):
            r.content.filter(x=>x.type==='text').map(x=>x.text).join('\n')||'No text result'
        })
        if(c.secret)text=text.replaceAll(c.secret,'[redacted]')
        return result(text.length>5000?text.slice(0,5000)+'… (truncated)':text)
      } catch(e) {
        throw Error(/^HTTP \d{3}$/.test(e.message)?e.message:'ツールの実行に失敗しました。接続先・認証・引数をご確認ください。')
      }
    }
  }
}
export function preview(c,args){
  if(c.kind==='api'){
    const {url,body}=apiRequest(c,args)
    return [c.name,c.method+' '+url.href,body].filter(Boolean).join('\n')
  }
  return [c.name,'MCP · '+c.remote,c.url,c.kind==='stdio'?c.args:'',JSON.stringify(args,null,2)].filter(Boolean).join('\n')
}

// This is a user-authorized shell, not a sandbox. Do not inherit any API tokens.
export function terminalTool(folder,approved) {
  return {
    name:'terminal',label:'ターミナル',
    description:process.platform==='win32'?'Run a Windows PowerShell command with confirmation.':'Run one macOS zsh command under the user’s approval rules. Returns stdout, stderr and exit code. Inspect this Mac (sw_vers, df -h /, pwd) or retrieve public live data with curl over HTTPS (e.g. weather via wttr.in). Non-interactive only.',
    parameters:{type:'object',properties:{command:{type:'string',minLength:1,maxLength:4096}},required:['command'],additionalProperties:false},
    execute:async(id,{command},signal)=>{
      const output=await runCommand(command,folder,signal,30000,approved)
      const status=JSON.parse(output)
      return {...result(output),details:{failed:status.exitCode!==0||!!status.reason}}
    }
  }
}
import {spawn,execFileSync} from 'node:child_process'
import os from 'node:os'
export function terminalDir(folder){return folder||os.homedir()}
export function checkCommand(s){
 if(typeof s!=='string'||!s.trim()||s.length>4096||/[\x00-\x09\x0b-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/u.test(s))throw Error('表示できないコマンドです。')
 return s
}
export function runCommand(command,folder,signal,timeout=30000,approved=[]) {
  checkCommand(command)
  signal?.throwIfAborted()
  return new Promise((ok,fail)=>{
    const win=process.platform==='win32'
    const root=process.env.SystemRoot||'C:\\Windows'
    const system=path.join(root,'System32')
    const [file,...argv]=win?[path.join(system,'WindowsPowerShell','v1.0','powershell.exe'),'-NoProfile','-NonInteractive','-Command','[Console]::OutputEncoding=[Text.Encoding]::UTF8; '+command]:automaticCommand(command,approved) ?? ['/bin/zsh','-f','-c',command]
    const child=spawn(file,argv,{
      cwd:terminalDir(folder),detached:!win,windowsHide:true,stdio:['ignore','pipe','pipe'],
      env:win?{SystemRoot:root,PATH:system,USERPROFILE:os.homedir(),TEMP:os.tmpdir(),TMP:os.tmpdir()}:{PATH:'/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin',LANG:'en_US.UTF-8',HOME:os.homedir(),USER:os.userInfo().username}
    })
    let stdout='',stderr='',reason=''
    function stop(why){
      if(reason || !child.pid)return
      reason=why
      try{
        if(win && child.pid)execFileSync(path.join(system,'taskkill.exe'),['/PID',String(child.pid),'/T','/F'],{windowsHide:true,timeout:3000})
        else process.kill(-child.pid,'SIGKILL')
      }catch{child.kill()}
    }
    const abort=()=>stop('中止')
    const timer=setTimeout(()=>stop('タイムアウト'),timeout)
    signal?.addEventListener('abort',abort,{once:true})
    child.stdout.setEncoding('utf8').on('data',chunk=>{stdout=(stdout+chunk).slice(0,5001);if(stdout.length>5000)stop('出力上限')})
    child.stderr.setEncoding('utf8').on('data',chunk=>{stderr=(stderr+chunk).slice(0,2001);if(stderr.length>2000)stop('出力上限')})
    child.on('error',fail)
    child.on('close',(code,sig)=>{
      clearTimeout(timer)
      signal?.removeEventListener('abort',abort)
      ok(JSON.stringify({exitCode:code,signal:sig,stdout:stdout.slice(0,5000),stderr:stderr.slice(0,2000),reason}))
    })
  })
}
