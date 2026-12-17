import {existsSync,readFileSync,writeFileSync,renameSync,rmSync,mkdirSync} from 'node:fs'
import {randomUUID} from 'node:crypto'
import path from 'node:path'

const presets=JSON.parse(readFileSync(new URL('./presets.json',import.meta.url),'utf8'))

// Only persist definitions. Each chat receives its own copy without credentials or messages.
export function agents(storage,request){
 const file=path.join(storage,'agents.json')
 const entries=existsSync(file)?JSON.parse(readFileSync(file,'utf8')):[]
 if(!Array.isArray(entries))throw Error('Invalid data')
 const marker=path.join(storage,'installed-presets-v1')
 const revision=path.join(storage,'updated-prompts-v2')
 if(!existsSync(revision) && existsSync(marker)){
   let changed=false
   for(const preset of presets){
     const saved=entries.find(a=>a.id===preset.id)
     if(saved && saved.transform===preset.profile.transform && saved.prompt===preset.previousPrompt){
       saved.prompt=preset.profile.prompt
       changed=true
     }
   }
   if(changed)persist(storage,file,entries)
   writeFileSync(revision,'1')
 }else if(!existsSync(marker)){
   for(const preset of presets){
     if(entries.some(a=>a.id===preset.id))continue
     let name=preset.name,n=1
     while(entries.some(a=>a.name.toLowerCase()===name.toLowerCase()))name=preset.name+'（標準 '+(n++)+'）'
     entries.push({id:preset.id,name,...preset.profile})
   }
   persist(storage,file,entries)
   writeFileSync(marker,'1')
   writeFileSync(revision,'1')
 }
 if(request.action==='listAgents')return entries
 const index=entries.findIndex(item=>item.id===request.id)
 if(request.action==='deleteAgent'){
   if(index<0)throw Error('Missing agent')
   entries.splice(index,1)
 }else if(request.action==='saveAgent'){
   const {prompt,steps,enabled}=request
   const name=String(request.name||'').trim()
   if(!name||name.length>40||typeof prompt!=='string'||prompt.length>3000||
      typeof steps!=='string'||steps.length>1000||steps.split('\n').filter(s=>s.trim()).length>5||
      typeof enabled!=='boolean'||(request.id && index<0))throw Error('Invalid agent')
   if(entries.some((a,i)=>i!==index && a.name.toLowerCase()===name.toLowerCase()))throw Error('Duplicate name')
   const entry={id:request.id||randomUUID(),name,prompt,steps,enabled}
   const transform=entries[index]?.transform||request.transform
   if(presets.some(a=>a.profile.transform===transform))Object.assign(entry,{transform,enabled:false,steps:''})
   if(index<0)entries.push(entry)
   else entries[index]=entry
 }else throw Error('Invalid action')
 persist(storage,file,entries)
 return entries
}

function persist(storage,file,entries){
 mkdirSync(storage,{recursive:true})
 const tmp=file+'.'+randomUUID()
 try{
   writeFileSync(tmp,JSON.stringify(entries),{mode:0o600,flag:'wx'})
   renameSync(tmp,file)
 }finally{rmSync(tmp,{force:true})}
}
