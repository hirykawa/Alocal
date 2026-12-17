import {existsSync,readFileSync,writeFileSync,renameSync,rmSync,mkdirSync} from 'node:fs'
import {randomUUID} from 'node:crypto'
import path from 'node:path'

// Only persist definitions. Each chat receives its own copy without credentials or messages.
export function agents(storage,request){
 const file=path.join(storage,'agents.json')
 const entries=existsSync(file)?JSON.parse(readFileSync(file,'utf8')):[]
 if(!Array.isArray(entries))throw Error('Invalid data')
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
   if(index<0)entries.push(entry)
   else entries[index]=entry
 }else throw Error('Invalid action')
 mkdirSync(storage,{recursive:true})
 const tmp=file+'.'+randomUUID()
 try{
   writeFileSync(tmp,JSON.stringify(entries),{mode:0o600,flag:'wx'})
   renameSync(tmp,file)
 }finally{rmSync(tmp,{force:true})}
 return entries
}
