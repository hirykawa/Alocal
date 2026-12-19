import {spawn} from 'node:child_process'
import {createInterface} from 'node:readline'
import {Readable} from 'node:stream'
import assert from 'node:assert/strict'
import path from 'node:path'

const root=path.resolve(process.argv[2])
const app=spawn(process.execPath,[path.join(root,'start.mjs'),'--headless'],{stdio:['ignore','pipe','inherit']})
const timeout=setTimeout(()=>{app.kill();process.exit(1)},480000)
let post
try{
 const output=createInterface({input:app.stdout})
 let address
 for await(const line of output)if(line.startsWith('http://127.0.0.1:')){address=new URL(line);break}
 const {origin,hash}=address
 for(const asset of ['/','/style.css','/app.js'])assert.equal((await fetch(origin+asset)).status,200)
 const page=await fetch(origin+'/licenses')
 assert.equal(page.status,200)
 assert.match(page.headers.get('content-type'),/^text\/html/)
 const html=await page.text()
 for(const key of ['Alocal','LFM','Loyal','Pi','Node','ThirdParty']){
   assert.ok(html.includes('href="#'+key+'"') && html.includes('id="'+key+'"'))
 }
 assert.ok(html.includes('LFM Open License v1.0') && html.includes('Copyright Node.js contributors'))
 assert.equal((await fetch(origin+'/Licenses/LFM.txt')).status,403)
 console.log('Offline license page passed')
 assert.equal((await fetch(origin+'/action',{method:'POST'})).status,403)
 post=async body=>{
   const r=await fetch(origin+'/action',{method:'POST',headers:{Origin:origin,Authorization:'Bearer '+hash.slice(1)},body:JSON.stringify(body)})
   assert.equal(r.status,200)
   if(r.headers.get('Content-Type')==='application/json')return r.json()
 }
 const info=await post({action:'modelInfo'})
 assert.equal(typeof info.installed,'boolean')
 const initial=await post({action:'listAgents'})
 if(process.env.GITHUB_ACTIONS)assert.deepEqual(initial.map(a=>a.transform),['mail','mask','summary','slack'])
 const name=crypto.randomUUID()
 const saved=await post({action:'saveAgent',name,prompt:'Answer briefly.',enabled:true,steps:''})
 const record=saved.find(item=>item.name===name)
 assert.ok(record)
 assert.deepEqual((await post({action:'listAgents'})).find(a=>a.id===record.id),record)
 assert.ok(!(await post({action:'deleteAgent',id:record.id})).some(a=>a.id===record.id))
 console.log('Agent creation, retrieval and deletion passed')
 const stream=await fetch(origin+'/events/'+hash.slice(1))
 const lines=createInterface({input:Readable.fromWeb(stream.body)})
 let answer='',done=false,reloaded=false
 for await(const line of lines){
   if(!line.startsWith('data: '))continue
   const {type,text}=JSON.parse(line.slice(6))
   if(type==='fatal'||type==='error')throw Error(text)
   if(type==='ready'&&!reloaded){
     reloaded=true
     await post({action:'model',model:'LFM3-1.7B'})
     continue
   }
   if(type==='ready')await post({action:'prompt',session:crypto.randomUUID(),text:'1+1=? Answer with a number.',enabled:true,prompt:'Answer briefly.'})
   if(type==='text')answer+=text
   if(type==='done'){done=true;break}
 }
 assert.ok(done && answer.trim())
 console.log('Local UI, authorization and model response passed:',answer.slice(0,80))
}finally{
 clearTimeout(timeout)
 if(post)await post({action:'exit'}).catch(()=>app.kill())
 else app.kill()
}
