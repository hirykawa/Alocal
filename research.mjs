// Browser arguments are indices into a fixed list. No model-provided URLs or scripts.
export function readingList(results,read,signal,limit=3){
 const pages=[],seen=new Set(),tried=new Set()
 async function visit(index){
   signal.throwIfAborted()
   if(!Number.isInteger(index)||!results[index]||tried.has(index)||pages.length>=limit||tried.size>=8)return false
   tried.add(index)
   const page=await read(index,tried.size)
   signal.throwIfAborted()
   if(!page?.body||!page.url||seen.has(page.url)||pages.some(p=>p.body===page.body))return false
   seen.add(page.url)
   pages.push(page)
   return true
 }
 const tool={
   name:'browser_read',label:'ブラウザで本文を確認',description:'Open a numbered search result and read it. Choose the most relevant official source.',
   parameters:{type:'object',properties:{number:{type:'integer',minimum:1,maximum:results.length}},required:['number'],additionalProperties:false},
   async execute(id,{number}){
     const ok=await visit(number-1)
     return {content:[{type:'text',text:ok?pages.at(-1).body:'Unavailable'}],details:{}}
   }
 }
 async function finish(){
   for(let i=0;i<results.length && pages.length<limit && tried.size<8;i++)await visit(i)
   return pages
 }
 return {tool,finish}
}

const norm=s=>s.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]/gu,'')
export function grounded(text,pages,topic){
 const bodies=pages.map(p=>norm(p.body))
 const matches=(line,body)=>{
   const key=norm(line)
   if(key.length<6)return false
   if((line.match(/[0-9０-９]{2,}|[A-Za-z]{3,}/g)||[]).some(w=>!body.includes(norm(w))))return false
   let overlap=0
   for(let i=0;i<=key.length-3;i++)if(body.includes(key.slice(i,i+3)))overlap++
   return overlap/(key.length-2)>=0.46
 }
 const lines=text.replace(/。((?:\s*\[\d+\])+)/g,'$1。').split(/(?<=。)|\n+/).map(s=>s.trim()).filter(Boolean)
 const verified=[]
 for(const line of lines){
   const claim=line.replace(/\[\d+\]/g,'').replace(/。$/,'').trim()
   const ids=[...line.matchAll(/\[(\d+)\]/g)].map(m=>Number(m[1])-1)
   const index=ids.find(i=>bodies[i] && matches(claim,bodies[i])) ?? bodies.findIndex(b=>matches(claim,b))
   if(index>=0 && !/https?:\/\//i.test(claim))verified.push(claim+' ['+(index+1)+']。')
 }
 if(verified.length)return verified.slice(0,5).join('\n\n').replace(/^(さらに|また|なお)、/,'')
 const excerpts=pages.flatMap((p,i)=>{
   const candidates=p.body.split(/\n|(?<=。)/).map(s=>s.trim()).filter(s=>s.length>=28 && s.length<=230 && !/https?:|cookie|javascript|ログイン|>|›/i.test(s))
   const term=norm(topic).slice(0,30)
   const best=candidates.find(s=>norm(s).includes(term)&&s.endsWith('。'))||candidates.find(s=>norm(s).includes(term))||candidates.find(s=>s.endsWith('。'))
   return best?['「'+best.slice(0,110)+(best.length>110?'…':'')+'」 ['+(i+1)+']']:[]
 })
 return excerpts.length?'本文で確認できた記述です。\n\n'+excerpts.join('\n\n'):'本文から質問に対応する記述を確認できませんでした。'
}
