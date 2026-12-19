// Invoked by the bundled Node runtime. Download data only, never execute upstream code.
import fs from 'node:fs'
import path from 'node:path'
import {createHash} from 'node:crypto'
import {pipeline} from 'node:stream/promises'
import {setTimeout as delay} from 'node:timers/promises'
import {convert,total} from './convert.mjs'
const source='https://huggingface.co/LoyalAI/Pack-of-Pups/resolve/0fd0bfd5114e9bb85a1423a2908c6eac22ccdc66/'
const out=process.argv[2],root=out+'.parts',tmp=out+'.tmp'
const files=fs.readFileSync(new URL('sha256.txt',import.meta.url),'utf8').trim().split('\n').map(line=>line.trim().split(/ +/))
let done=0,last=0
const report=(stage,p)=>{
 if(Date.now()-last<300 && p<1)return
 last=Date.now()
 console.log(stage+' '+Math.min(100,Math.floor(p*100))+'%')
}
async function hash(file,show=false){
 const h=createHash('sha256')
 let bytes=0
 for await(const data of fs.createReadStream(file,{highWaterMark:4194304})){
   h.update(data)
   if(show)report('検証中',(bytes+=data.length)/total)
 }
 return h.digest('hex')
}
async function get([digest,name]){
 const file=path.join(root,name)
 if(fs.existsSync(file) && await hash(file)===digest){
   done+=fs.statSync(file).size
   report('ダウンロード中',done/16050000000)
   return
 }
 for(let i=0;i<4;i++){
   let received=0
   try{
     const r=await fetch(source+name,{signal:AbortSignal.timeout(1800000)})
     if(!r.ok)throw Error('HTTP '+r.status)
     const h=createHash('sha256')
     await pipeline(r.body,async function*(chunks){
       for await(const chunk of chunks){
         h.update(chunk);received+=chunk.length;done+=chunk.length
         report('ダウンロード中',done/16050000000)
         yield chunk
       }
     },fs.createWriteStream(file+'.part'))
     if(h.digest('hex')!==digest)throw Error('SHA-256')
     fs.renameSync(file+'.part',file)
     return
   }catch(e){
     done-=received
     if(i===3)throw e
     await delay(1000*(i+1))
   }
 }
}
// Avoid overlapping conversions if the app is running in multiple windows.
function acquire(){
 const lock=out+'.lock'
 if(fs.existsSync(lock)){
   const pid=Number(fs.readFileSync(lock,'utf8'))
   if(Number.isSafeInteger(pid)&&pid>0){
     try{process.kill(pid,0);throw Error('モデルを別のウインドウで準備しています。')}
     catch(e){if(e.code!=='ESRCH')throw e}
   }
   fs.rmSync(lock,{force:true})
 }
 fs.writeFileSync(lock,String(process.pid),{flag:'wx'})
 process.on('exit',()=>fs.rmSync(lock,{force:true}))
}
async function install(){
 if(fs.existsSync(out)){
   if(fs.statSync(out).size===total && await hash(out,true)===fs.readFileSync(out+'.sha256','utf8').trim())return
   throw Error('モデルの検証に失敗しました。')
 }
 acquire()
 fs.mkdirSync(path.join(root,'lookup'),{recursive:true})
 const disk=fs.statfsSync(root)
 const cached=files.reduce((n,[,name])=>{
   fs.rmSync(path.join(root,name+'.part'),{force:true})
   return n+(fs.statSync(path.join(root,name),{throwIfNoEntry:false})?.size||0)
 },0)
 fs.rmSync(tmp,{force:true})
 process.on('exit',()=>fs.rmSync(tmp,{force:true}))
 process.once('SIGTERM',()=>process.exit(1))
 if(fs.statfsSync(root).bavail*disk.bsize+cached<51000000000)throw Error('初回の変換には約51 GBの空き容量が必要です。')
 console.log('ダウンロード中 0%')
 const queue=files.slice()
 await Promise.all(Array.from({length:4},async()=>{while(queue.length)await get(queue.shift())}))
 console.log('変換中 0%')
 await convert(root,tmp,p=>report('変換中',p))
 if(fs.statSync(tmp).size!==total)throw Error('モデルの変換に失敗しました。')
 fs.writeFileSync(out+'.sha256',await hash(tmp,true))
 fs.renameSync(tmp,out)
 for(const [,name] of files)fs.rmSync(path.join(root,name),{force:true})
}
try{await install()}
catch(e){
 console.log('!'+(e.code==='ENOSPC'?'ディスク容量が不足しています。':/^[初モ]/.test(e.message)?e.message:'モデルの準備に失敗しました。接続と空き容量を確認してください。'))
 console.error(e)
 process.exit(1)
}
