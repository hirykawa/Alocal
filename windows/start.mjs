import {agents} from './library.mjs'
import {createServer} from 'node:http'
import {randomBytes,createHash} from 'node:crypto'
import {createReadStream,createWriteStream,readFileSync,writeFileSync,mkdirSync,existsSync,renameSync,rmSync} from 'node:fs'
import {pipeline} from 'node:stream/promises'
import {spawn} from 'node:child_process'
import {createInterface} from 'node:readline'
import {fileURLToPath} from 'node:url'
import path from 'node:path'

const root=fileURLToPath(new URL('.',import.meta.url))
const storage=path.join(process.env.LOCALAPPDATA,'Alocal')
const filename='LFM3-1.7B-QAD-Q4_0.gguf'
const model=path.join(storage,filename)
const preference=path.join(storage,'prefer-pups')
const pupsPath=path.join(storage,'Pack-of-Pups-0fd0bfd5-Q4-v1.gguf')
let activeModel='LFM3-1.7B',changing=false
const source='https://huggingface.co/LiquidAI/LFM3-1.7B-GGUF/resolve/cd0c74c575b5c416f3011b5b4c298077f26ca8c2/'+filename
async function verify(file){
 const hash=createHash('sha256')
 for await(const chunk of createReadStream(file))hash.update(chunk)
 if(hash.digest('hex')!=='43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452')throw Error('モデルを検証できません。破損したファイルを移動して再起動してください。'+file)
}
async function prepare(){
 mkdirSync(storage,{recursive:true})
 if(existsSync(model))return verify(model)
 console.log('LiquidAI LFM3-1.7B をダウンロードしています…')
 const temp=model+'.'+process.pid+'.part'
 try{
   const r=await fetch(source)
   if(!r.ok)throw Error('モデルをダウンロードできません。HTTP '+r.status)
   await pipeline(r.body,createWriteStream(temp,{flags:'wx'}))
   await verify(temp)
   renameSync(temp,model)
 }finally{rmSync(temp,{force:true})}
}
const token=randomBytes(32).toString('hex')
let origin,child,ready=false,busy=false,approval=false,client,loading
function send(event){client?.write('data: '+JSON.stringify(event)+'\n\n')}
function write(d){child.stdin.write(JSON.stringify(d)+'\n')}
function start(){
 if(child)return
 child=spawn(process.execPath,[path.join(root,'agent.mjs'),path.join(root,'llama-server.exe'),model,'--loopback',...(existsSync(preference)&&existsSync(pupsPath)?['--pups']:[])],{cwd:root,stdio:['pipe','pipe',process.argv.includes('--headless')?'inherit':'ignore'],windowsHide:true})
 createInterface({input:child.stdout}).on('line',line=>{
   const e=JSON.parse(line)
   if(e.type==='model'){
     activeModel=e.text
     try{
       if(activeModel==='Pack-of-Pups')writeFileSync(preference,'1')
       else rmSync(preference,{force:true})
     }catch{send({type:'notice',text:'モデルの選択を保存できませんでした。'})}
   }
   if(e.type==='ready'){ready=true;changing=false}
   if(e.type==='done'){busy=false;approval=false}
   if(e.type==='confirm')approval=true
   send(e)
 })
 child.on('exit',()=>{ready=false;busy=false;send({type:'fatal',text:'推論が停止しました。Alocal.cmd を開き直してください。'})})
}
const server=createServer(async(req,res)=>{
 res.setHeader('Cache-Control','no-store')
 res.setHeader('Content-Security-Policy',"default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
 res.setHeader('Referrer-Policy','no-referrer')
 res.setHeader('X-Content-Type-Options','nosniff')
 const fail=()=>{res.writeHead(403);res.end()}
 if('http://'+req.headers.host!==origin||req.headers.origin&&req.headers.origin!==origin)return fail()
 if(req.method==='GET' && req.url==='/licenses'){
   res.setHeader('Content-Security-Policy',"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
   res.setHeader('Content-Type','text/html; charset=utf-8')
   try{return res.end(readFileSync(path.join(root,'licenses.html')))}
   catch{res.statusCode=500;return res.end('ライセンスページを読み込めません。')}
 }
 if(req.method==='GET' && ['/','/app.js','/style.css'].includes(req.url)){
   const [file,type]=req.url==='/'?['index.html','text/html']:req.url==='/app.js'?['app.js','text/javascript']:['style.css','text/css']
   res.setHeader('Content-Type',type+'; charset=utf-8')
   return res.end(readFileSync(path.join(root,file)))
 }
 if(req.method==='GET' && req.url==='/events/'+token){
   client?.end()
   client=res
   res.writeHead(200,{'Content-Type':'text/event-stream'})
   res.on('close',()=>{if(client===res){client=null;if(busy)write({action:'stop'})}})
   send({type:'model',text:activeModel})
   send({type:ready?'ready':'stage',text:'モデルを確認中'})
   if(!child && !loading)loading=prepare().then(start).catch(e=>{loading=null;send({type:'fatal',text:e.message})})
   return
 }
 if(req.method!=='POST'||req.url!=='/action'||req.headers.authorization!=='Bearer '+token||req.headers.origin!==origin)return fail()
 try{
   let raw=''
   req.setEncoding('utf8')
   for await(const chunk of req){raw+=chunk;if(raw.length>100000)return fail()}
   const d=JSON.parse(raw)
   if(d.action==='exit'){res.end();shutdown();return}
   if(['listAgents','saveAgent','deleteAgent'].includes(d.action)){
     const items=agents(storage,d)
     res.setHeader('Content-Type','application/json')
     res.end(JSON.stringify(items))
     return
   }
   if(d.action==='modelInfo'){
     res.setHeader('Content-Type','application/json')
     return res.end(JSON.stringify({activeModel,installed:existsSync(pupsPath)}))
   }
   if(changing && d.action==='stop'){write({action:'stop'});return res.end()}
   if(!ready)return fail()
   if(d.action==='model' && !busy && ['Pack-of-Pups','LFM3-1.7B'].includes(d.model)){
     changing=true;ready=false
     write({action:'model',model:d.model})
     return res.end()
   }
   if(d.action==='approve' && approval){approval=false;write({action:'approve',ok:d.ok===true})}
   else if(d.action==='stop' && busy)write({action:'stop'})
   else if(d.action==='prompt' && !busy && typeof d.text==='string' && d.text.trim() && /^[a-f0-9-]{36}$/.test(d.session)){
     busy=true
     write({action:'prompt',session:d.session,text:d.text,mode:d.web?'web':'',settings:{terminal:d.terminal===true},
       profile:{transform:typeof d.transform==='string'?d.transform:undefined,enabled:d.enabled===true,prompt:String(d.prompt||'').slice(0,3000),steps:String(d.steps||'').slice(0,1000)}})
   }else return fail()
   res.end()
 }catch{fail()}
})
function shutdown(){
 child?.stdin.end()
 client?.end()
 server.close()
 setTimeout(()=>process.exit(),3000).unref()
}
process.on('SIGINT',shutdown)
server.listen(0,'127.0.0.1',()=>{
 origin='http://127.0.0.1:'+server.address().port
 const url=origin+'/#'+token
 console.log('Alocal · 終了するには画面の「終了」または Ctrl+C を押してください。\n'+url)
 if(process.platform==='win32' && !process.argv.includes('--headless'))spawn(path.join(process.env.SystemRoot,'explorer.exe'),[url],{windowsHide:true})
})
